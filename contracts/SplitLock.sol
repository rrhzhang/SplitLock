// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/*
 ╔══════════════════════════════════════════════════════════════════════════╗
 ║  SplitLock: Splitwise for group trips, with settlement that can't be     ║
 ║  skipped                                                                 ║
 ║  MGT 4074 Final Project (Fall 2026). Testnet only, not audited.          ║
 ║  Team: Ronald Zhang · Cole Parker · Heather Partridge · Michael Bell     ║
 ╚══════════════════════════════════════════════════════════════════════════╝

 THE PROBLEM
   Splitwise tracks who owes whom, but nothing makes anyone pay. At the end of a
   trip, the people who fronted money have to chase everyone else.

 THE IDEA
   1. SETUP: The organizer creates a trip, lists the members, and gives an
      estimated shared budget. The contract sets the minimum deposit to
      budget ÷ members + a 20% buffer. Each member joins by putting at least
      that much into the contract (escrow). Unused money comes back at the end.
   2. LEDGER: Whoever pays for something logs it. They are credited, and each
      person sharing the cost is charged a share. The split is equal or custom.
   3. GUARANTEE: Nobody can be charged more than they have deposited. If a
      charge would go over, that person has to top up first. Every debt is
      therefore covered before it exists.
   3b. TOP-UP VOTE: If the trip is costing more than planned, a majority can
      vote to raise the minimum deposit. Anyone below the new minimum is
      FROZEN: they can't be charged for anything new until they top up. A
      refusal never becomes a debt; they still withdraw what they're owed.
   4. DISPUTES: If most of the people charged for an expense say it's fake or
      wrong, the expense is cancelled automatically.
   5. SETTLEMENT: A majority vote closes the trip. If the vote never passes,
      anyone can close it after the deadline plus the dispute window.
   6. PAYOUT: Each member withdraws  deposit + what they paid - their share.
      These payouts always add up to exactly the money in escrow.

 UNITS: every amount is in wei (1 ETH = 1,000,000,000,000,000,000 wei).
   0.001 ETH = 1000000000000000 wei

 WHO OWNS WHAT (from our HW4 division of labor)
   Heather: trip setup + settlement   (createTrip, joinTrip, topUp, voteRaiseMinDeposit, voteToSettle, forceSettle, withdraw)
   Ronald : ledger + balance math     (addExpense, addExpenseCustom, removeExpense, disputeExpense, getBalance)
   Michael: deployment, testing, demo (view functions used in the demo, tests/TEST_PLAN.md)
   Cole   : slides, research          (docs/RESEARCH.md)
*/

contract SplitLock {
    // ═══════════════════════════════════════════════════════════════════════
    //                               DATA TYPES
    // ═══════════════════════════════════════════════════════════════════════

    enum Status { Open, Settled }

    /// One trip/event. Fields are ordered so small values share storage slots (cheaper gas).
    struct Trip {
        string  name;            // e.g. "Spring Break Savannah"
        address organizer;       // whoever called createTrip
        uint64  endTime;         // unix time after which no NEW expenses can be logged
        uint8   joinedCount;     // members who have deposited
        Status  status;          // Open -> Settled (one way)
        uint32  expenseCount;    // expense ids run 1..expenseCount
        uint32  ledgerVersion;   // goes up by 1 whenever an expense is added or removed
        uint32  votesVersion;    // which ledgerVersion the current settle votes are for
        uint8   settleVotes;     // votes cast for the current ledgerVersion
        uint96  minDeposit;      // minimum deposit (wei). Set from the budget at creation; can only go UP, by majority vote.
                                 // Packed with the expense counters above, which addExpense touches anyway, so the
                                 // frozen check in _charge reads a slot that's already loaded.
        address[] members;       // everyone invited, in seat order (seat number = array index)
    }

    /// One member's position inside one trip: 2 storage slots.
    /// Everything _charge needs (joined, seat, deposit, share) sits in ONE slot, so charging a member reads
    /// and writes a single slot. That slot is already non-zero from joining, so a member's first charge is a
    /// cheap update (~2,900 gas) instead of creating a new slot (20,000 gas).
    /// uint96 holds up to ~79 billion ETH, far more than exists; overflow reverts instead of wrapping.
    struct Member {
        uint96  deposit;         // 12 bytes ┐ slot 0: ETH this member has put into escrow
        uint96  share;           // 12 bytes │         total of this member's shares of group costs (debits)
        uint32  votedVersion;    //  4 bytes │         ledgerVersion this member last voted to settle on (0 = never)
        uint8   seat;            //  1 byte  │         position in trip.members, also this member's bit in the bitmasks
        bool    invited;         //  1 byte  │
        bool    joined;          //  1 byte  │
        bool    withdrawn;       //  1 byte  ┘
        uint96  paid;            // 12 bytes ┐ slot 1: total this member paid FOR the group (credits)
        uint96  minDepositVote;  // 12 bytes ┘         highest minDeposit this member has agreed to (0 = none)
    }

    /// One logged expense. Packed into 2 storage slots, whatever the group size.
    /// "Who shares this cost" is a 64-bit bitmask: bit k = 1 means seat k is charged.
    struct Expense {
        address payer;           // 20 bytes ┐ slot 0
        uint96  amount;          // 12 bytes ┘ total charged (wei)
        uint64  participants;    //  8 bytes ┐ slot 1: bitmask of seats sharing the cost
        uint64  disputedBy;      //  8 bytes │         bitmask of seats that disputed it
        uint8   participantCount;//  1 byte  │
        uint8   disputeCount;    //  1 byte  │
        bool    isCustom;        //  1 byte  │ false = equal split, true = custom amounts
        bool    active;          //  1 byte  ┘ false once removed or voided
    }

    // ═══════════════════════════════════════════════════════════════════════
    //                                STORAGE
    // ═══════════════════════════════════════════════════════════════════════

    uint8  public constant MAX_MEMBERS = 64;            // the bitmasks are 64 bits wide
    uint64 public constant MAX_TRIP_LENGTH = 365 days;  // stops a trip from locking funds forever
    uint256 public constant BUFFER_PERCENT = 20;        // minDeposit = budget ÷ members × (100 + 20)%

    /// Extra time after a trip's endTime during which expenses can still be disputed
    /// before anyone may force settlement. Set once at deployment
    /// (e.g. 120 seconds for the class demo, 2 days = 172800 for real use).
    uint64 public immutable DISPUTE_WINDOW;

    uint256 public tripCount;                                              // trip ids run 1..tripCount
    mapping(uint256 => Trip) private _trips;                               // tripId => Trip
    mapping(uint256 => mapping(address => Member)) private _members;      // tripId => member => Member
    mapping(uint256 => mapping(uint256 => Expense)) private _expenses;    // tripId => expenseId => Expense
    mapping(uint256 => mapping(uint256 => mapping(uint256 => uint256))) private _customShares;
    //      tripId  =>          expenseId =>        seat    => share   (only written for custom splits)

    // ═══════════════════════════════════════════════════════════════════════
    //                                 EVENTS
    // Events are the trip's permanent, public receipt history (shown in Remix
    // logs and on Etherscan). Text such as memos lives here, not in storage,
    // because logs cost far less gas than storage.
    // ═══════════════════════════════════════════════════════════════════════

    event TripCreated(uint256 indexed tripId, address indexed organizer, string name, uint256 estimatedBudget, uint256 minDeposit, uint64 expensesCloseAt, address[] members);
    event MemberJoined(uint256 indexed tripId, address indexed member, uint256 deposit);
    event DepositAdded(uint256 indexed tripId, address indexed member, uint256 amount, uint256 newDeposit);
    event MinDepositVoteCast(uint256 indexed tripId, address indexed member, uint256 newMinDeposit, uint256 supporters, uint256 supportersNeeded);
    event MinDepositRaised(uint256 indexed tripId, uint256 oldMinDeposit, uint256 newMinDeposit);
    event ExpenseAdded(uint256 indexed tripId, uint256 indexed expenseId, address indexed payer, uint256 amount, address[] participants, uint256[] shares, string memo);
    event ExpenseRemoved(uint256 indexed tripId, uint256 indexed expenseId, bool byDispute);
    event ExpenseDisputed(uint256 indexed tripId, uint256 indexed expenseId, address indexed member, uint256 disputes, uint256 disputesNeeded);
    event SettleVoteCast(uint256 indexed tripId, address indexed member, uint256 votes, uint256 votesNeeded);
    event TripSettled(uint256 indexed tripId, bool byDeadline);
    event Withdrawn(uint256 indexed tripId, address indexed member, uint256 amount);

    // ═══════════════════════════════════════════════════════════════════════
    //                                 ERRORS
    // Custom errors are cheaper than require("long text") and still show up
    // by name in Remix when a transaction fails.
    // ═══════════════════════════════════════════════════════════════════════

    error TripNotFound();
    error TripNotOpen();                                   // trip already settled
    error TripNotSettled();                                // can't withdraw yet
    error InvalidDuration();                               // 0 or longer than MAX_TRIP_LENGTH
    error TooManyMembers();                                // more than MAX_MEMBERS
    error ZeroAddress();
    error AlreadyInvited(address who);                     // same address listed twice
    error NotInvited();
    error AlreadyJoined();
    error NotAMember(address who);                         // not invited, or invited but hasn't deposited
    error DepositTooLow(uint256 sent, uint256 required);
    error ZeroAmount();
    error ExpensesClosed();                                // past the trip's endTime
    error NoParticipants();
    error LengthMismatch();                                // participants[] and shares[] differ in length
    error ZeroShare();
    error AmountTooSmall();                                // equal split would give everyone 0 wei
    error AmountTooLarge();
    error DuplicateParticipant(address who);
    error InsufficientDeposit(address who, uint256 topUpNeeded);   // THE settlement guarantee
    error MemberFrozen(address who, uint256 topUpNeeded);          // deposit is below the (raised) minDeposit
    error MinDepositNotHigher(uint256 currentMinDeposit);          // a vote must propose a higher minimum
    error ExpenseNotActive();                              // doesn't exist, or already removed/voided
    error NotPayer();
    error NotAParticipant();
    error PayerCannotDispute();
    error AlreadyDisputed();
    error AlreadyVoted();
    error TooEarly(uint256 allowedAt);
    error AlreadyWithdrawn();
    error NothingToWithdraw();
    error TransferFailed();

    // ═══════════════════════════════════════════════════════════════════════
    //                               CONSTRUCTOR
    // ═══════════════════════════════════════════════════════════════════════

    /// @param disputeWindowSeconds  grace period after a trip ends before anyone can force settlement
    constructor(uint64 disputeWindowSeconds) {
        DISPUTE_WINDOW = disputeWindowSeconds;
    }

    // ═══════════════════════════════════════════════════════════════════════
    //                     1) TRIP SETUP  (owner: Heather)
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Start a trip. The caller becomes the organizer and joins right away with msg.value as their deposit.
    ///         The contract sets the minimum deposit from the budget, so every trip gets the same 20% buffer:
    ///             minDeposit = estimatedBudget ÷ (invitees + 1) × 1.2   (rounded up to the next wei)
    ///         Example: 0.01 ETH budget, 4 people → 0.0025 × 1.2 = 0.003 ETH each.
    /// @param name             trip name, e.g. "Spring Break Savannah"
    /// @param invitees         the other members' wallet addresses (the organizer is added automatically)
    /// @param estimatedBudget  expected total of SHARED costs for the whole group (wei)
    /// @param durationSeconds  how long expenses can be logged, e.g. 86400 = 1 day
    /// @return tripId          the new trip's id (1, 2, 3, ...)
    function createTrip(
        string calldata name,
        address[] calldata invitees,
        uint256 estimatedBudget,
        uint64 durationSeconds
    ) external payable returns (uint256 tripId) {
        if (durationSeconds == 0 || durationSeconds > MAX_TRIP_LENGTH) revert InvalidDuration();
        if (invitees.length >= MAX_MEMBERS) revert TooManyMembers();          // +1 for the organizer
        if (estimatedBudget == 0) revert ZeroAmount();
        uint256 minDeposit = minDepositFor(estimatedBudget, invitees.length + 1);

        tripId = ++tripCount;
        Trip storage t = _trips[tripId];
        t.name = name;
        t.organizer = msg.sender;
        t.endTime = uint64(block.timestamp) + durationSeconds;
        t.minDeposit = _toUint96(minDeposit);
        t.ledgerVersion = 1;

        // Seats: organizer = seat 0, invitees = seats 1, 2, 3, ...
        _addSeat(t, tripId, msg.sender);
        for (uint256 i; i < invitees.length; ++i) {
            _addSeat(t, tripId, invitees[i]);
        }

        // The organizer joins immediately with their deposit (checked after the seats, so a bad
        // invitee list is reported first).
        if (msg.value < minDeposit) revert DepositTooLow(msg.value, minDeposit);
        Member storage org = _members[tripId][msg.sender];
        org.joined = true;
        org.deposit = _toUint96(msg.value);
        t.joinedCount = 1;

        emit TripCreated(tripId, msg.sender, name, estimatedBudget, minDeposit, t.endTime, t.members);
        emit MemberJoined(tripId, msg.sender, msg.value);
    }

    /// @notice The deposit rule, public so anyone can check it before creating a trip:
    ///         budget ÷ people × (100 + BUFFER_PERCENT) / 100, rounded UP so the buffer is never short.
    function minDepositFor(uint256 estimatedBudget, uint256 people) public pure returns (uint256) {
        if (people == 0) revert NoParticipants();
        uint256 denominator = people * 100;
        return (estimatedBudget * (100 + BUFFER_PERCENT) + denominator - 1) / denominator;
    }

    /// @notice Join a trip you were invited to by sending at least the minimum deposit (put the amount in Remix's VALUE box).
    function joinTrip(uint256 tripId) external payable {
        Trip storage t = _openTrip(tripId);
        Member storage m = _members[tripId][msg.sender];
        if (!m.invited) revert NotInvited();
        if (m.joined) revert AlreadyJoined();
        if (msg.value < t.minDeposit) revert DepositTooLow(msg.value, t.minDeposit);

        m.joined = true;
        m.deposit = _toUint96(msg.value);
        t.joinedCount += 1;
        emit MemberJoined(tripId, msg.sender, msg.value);
    }

    /// @notice Add more ETH to your deposit, so that more costs can be charged to you.
    ///         If you were frozen by a raised minimum, topping up to it unfreezes you immediately.
    function topUp(uint256 tripId) external payable {
        _openTrip(tripId);
        Member storage m = _joinedMember(tripId, msg.sender);
        if (msg.value == 0) revert ZeroAmount();

        m.deposit = _toUint96(uint256(m.deposit) + msg.value);
        emit DepositAdded(tripId, msg.sender, msg.value, m.deposit);
    }

    /// @notice Vote to raise everyone's minimum deposit (the trip is costing more than planned).
    ///         Your vote means "I agree to a minimum of up to `newMinDeposit`" (so it also counts as
    ///         agreeing to any smaller raise). The new minimum becomes the HIGHEST amount that more than
    ///         half of the joined members have agreed to, as soon as one exists.
    ///         Anyone whose deposit is below it is FROZEN: no new expense can include them until they
    ///         top up. Nothing already charged changes, and frozen members still vote, dispute and withdraw.
    /// @dev    The minimum can only go up, and only while expenses can still be logged. Voting again replaces
    ///         your earlier vote. A member who refuses can't block the vote; they can only fail to reach it.
    function voteRaiseMinDeposit(uint256 tripId, uint256 newMinDeposit) external {
        Trip storage t = _openTrip(tripId);
        if (block.timestamp >= t.endTime) revert ExpensesClosed();
        Member storage m = _joinedMember(tripId, msg.sender);
        uint256 oldMin = t.minDeposit;
        if (newMinDeposit <= oldMin) revert MinDepositNotHigher(oldMin);
        if (newMinDeposit > type(uint96).max) revert AmountTooLarge();

        m.minDepositVote = uint96(newMinDeposit);
        uint256 needed = uint256(t.joinedCount) / 2 + 1;
        (uint256 supporters, uint256 agreed) = _minDepositTally(t, tripId, oldMin, newMinDeposit, needed);
        emit MinDepositVoteCast(tripId, msg.sender, newMinDeposit, supporters, needed);

        if (agreed > oldMin) {
            t.minDeposit = uint96(agreed);            // safe: every vote was checked to fit in uint96
            emit MinDepositRaised(tripId, oldMin, agreed);
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    //                  2) EXPENSE LEDGER  (owner: Ronald)
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Log something YOU paid for, split EQUALLY among `participants` (include yourself if you share it).
    /// @dev    If `amount` doesn't divide evenly, the leftover (fewer wei than there are participants,
    ///         a tiny fraction of a cent) is not charged. The amount recorded is share × count.
    /// @param amount        total cost in wei
    /// @param participants  members who share the cost (must have joined)
    /// @param memo          description, e.g. "Airbnb 2 nights" (stored in the event log only)
    function addExpense(
        uint256 tripId,
        uint256 amount,
        address[] calldata participants,
        string calldata memo
    ) external returns (uint256 expenseId) {
        uint256 charged;
        uint256[] memory shares;
        (expenseId, charged, shares) = _addEqualExpense(tripId, amount, participants);
        emit ExpenseAdded(tripId, expenseId, msg.sender, charged, participants, shares, memo);
    }

    /// @notice Log something YOU paid for, with a CUSTOM amount for each participant.
    ///         Example: participants = [A, B], shares = [40e15, 15e15]  (A had the steak, B had a salad).
    ///         The expense total is the sum of the shares.
    function addExpenseCustom(
        uint256 tripId,
        address[] calldata participants,
        uint256[] calldata shares,
        string calldata memo
    ) external returns (uint256 expenseId) {
        uint256 total;
        (expenseId, total) = _addCustomExpense(tripId, participants, shares);
        emit ExpenseAdded(tripId, expenseId, msg.sender, total, participants, shares, memo);
    }

    /// @notice The payer takes back their own expense (typo, duplicate, refund) and every charge is reversed.
    ///         Allowed any time before settlement.
    function removeExpense(uint256 tripId, uint256 expenseId) external {
        Trip storage t = _openTrip(tripId);
        Expense storage e = _activeExpense(tripId, expenseId);
        if (e.payer != msg.sender) revert NotPayer();

        _reverseExpense(t, tripId, expenseId, e);
        emit ExpenseRemoved(tripId, expenseId, false);
    }

    /// @notice Object to an expense you were charged for. Once a strict majority of the people charged
    ///         (not counting the payer) object, the expense is voided and every charge is reversed.
    ///         This stops anyone from logging a fake expense to drain the group's deposits.
    function disputeExpense(uint256 tripId, uint256 expenseId) external {
        Trip storage t = _openTrip(tripId);
        Expense storage e = _activeExpense(tripId, expenseId);
        Member storage m = _joinedMember(tripId, msg.sender);

        uint64 bit = uint64(1) << m.seat;
        if (e.participants & bit == 0) revert NotAParticipant();
        if (msg.sender == e.payer) revert PayerCannotDispute();
        if (e.disputedBy & bit != 0) revert AlreadyDisputed();

        e.disputedBy |= bit;
        e.disputeCount += 1;
        uint256 needed = _disputesNeeded(tripId, e);
        emit ExpenseDisputed(tripId, expenseId, msg.sender, e.disputeCount, needed);

        if (e.disputeCount >= needed) {
            _reverseExpense(t, tripId, expenseId, e);
            emit ExpenseRemoved(tripId, expenseId, true);
        }
    }

    /// @notice Splitwise-style balance: what `member` paid for the group minus their share of the costs.
    ///         Positive = the group owes them. Negative = they owe the group (already covered by their deposit).
    function getBalance(uint256 tripId, address member) external view returns (int256) {
        _trip(tripId);
        Member storage m = _members[tripId][member];
        return int256(uint256(m.paid)) - int256(uint256(m.share));
    }

    // ═══════════════════════════════════════════════════════════════════════
    //                    3) SETTLEMENT  (owner: Heather)
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Vote to close the trip. When more than half of the joined members have voted, it settles.
    /// @dev    Votes are tied to the current version of the ledger. If anyone adds or removes an expense,
    ///         earlier votes stop counting and a new round starts, so nobody can slip in an expense
    ///         right before the deciding vote.
    function voteToSettle(uint256 tripId) external {
        Trip storage t = _openTrip(tripId);
        Member storage m = _joinedMember(tripId, msg.sender);

        if (t.votesVersion != t.ledgerVersion) {      // the ledger changed since the last votes, so start over
            t.votesVersion = t.ledgerVersion;
            t.settleVotes = 0;
        }
        if (m.votedVersion == t.ledgerVersion) revert AlreadyVoted();

        m.votedVersion = t.ledgerVersion;
        t.settleVotes += 1;
        uint256 needed = uint256(t.joinedCount) / 2 + 1;
        emit SettleVoteCast(tripId, msg.sender, t.settleVotes, needed);

        if (t.settleVotes >= needed) _settle(t, tripId, false);
    }

    /// @notice Fallback if the vote never passes: after endTime + DISPUTE_WINDOW, any member can close the trip.
    ///         This means one stubborn debtor can't keep everyone's money locked up.
    function forceSettle(uint256 tripId) external {
        Trip storage t = _openTrip(tripId);
        _joinedMember(tripId, msg.sender);
        uint256 allowedAt = uint256(t.endTime) + DISPUTE_WINDOW;
        if (block.timestamp < allowedAt) revert TooEarly(allowedAt);

        _settle(t, tripId, true);
    }

    /// @notice After settlement, collect your payout:  deposit + paid - share.
    /// @dev    Pull payments: each member withdraws their own money. No loop sends ETH to everyone,
    ///         so one bad recipient can't block the others. The state is updated BEFORE the ETH
    ///         is sent (checks-effects-interactions), which blocks re-entrancy.
    function withdraw(uint256 tripId) external {
        Trip storage t = _trip(tripId);
        if (t.status != Status.Settled) revert TripNotSettled();
        Member storage m = _joinedMember(tripId, msg.sender);
        if (m.withdrawn) revert AlreadyWithdrawn();

        uint256 payout = uint256(m.deposit) + m.paid - m.share;   // never negative: share <= deposit is always enforced
        if (payout == 0) revert NothingToWithdraw();

        m.withdrawn = true;                               // effects first...
        (bool ok, ) = payable(msg.sender).call{value: payout}("");   // ...then the interaction
        if (!ok) revert TransferFailed();
        emit Withdrawn(tripId, msg.sender, payout);
    }

    // ═══════════════════════════════════════════════════════════════════════
    //            4) READ-ONLY VIEWS (free to call; used for the demo)
    // ═══════════════════════════════════════════════════════════════════════

    /// @notice Trip overview. `pot` = ETH still held in escrow for this trip.
    function getTrip(uint256 tripId) external view returns (
        string memory name,
        address organizer,
        uint256 minDeposit,
        uint256 memberCount,
        uint256 joinedCount,
        uint256 expenseCount,
        uint256 pot,
        bool settled
    ) {
        Trip storage t = _trip(tripId);
        name = t.name;
        organizer = t.organizer;
        minDeposit = t.minDeposit;
        memberCount = t.members.length;
        joinedCount = t.joinedCount;
        expenseCount = t.expenseCount;
        pot = _potOf(t, tripId);
        settled = t.status == Status.Settled;
    }

    /// @notice Where the trip stands on closing: votes in the current round and the key times.
    function getSettlementInfo(uint256 tripId) external view returns (
        bool settled,
        uint256 votes,
        uint256 votesNeeded,
        uint256 expensesCloseAt,
        uint256 forceSettleAllowedAt
    ) {
        Trip storage t = _trip(tripId);
        settled = t.status == Status.Settled;
        votes = (t.votesVersion == t.ledgerVersion) ? t.settleVotes : 0;
        votesNeeded = uint256(t.joinedCount) / 2 + 1;
        expensesCloseAt = t.endTime;
        forceSettleAllowedAt = uint256(t.endTime) + DISPUTE_WINDOW;
    }

    /// @notice Everyone invited to the trip, in seat order (seat 0 = organizer).
    function getMembers(uint256 tripId) external view returns (address[] memory) {
        return _trip(tripId).members;
    }

    /// @notice One member's full picture.
    /// @return joined         has deposited
    /// @return deposit        ETH in escrow from this member
    /// @return paid           what they paid for the group
    /// @return share          their share of group costs
    /// @return balance        paid - share (positive = owed money, negative = owes money)
    /// @return payout         what withdraw() will send them (0 once withdrawn)
    /// @return spendingRoom   how much more can be charged to them before they must top up
    /// @return votedThisRound has voted to settle on the current ledger
    /// @return withdrawn      has already withdrawn
    /// @return frozen         deposit is below the trip's current minDeposit, so no new expense can include them
    ///                        until they top up by (minDeposit - deposit)
    function getMemberInfo(uint256 tripId, address member) external view returns (
        bool joined,
        uint256 deposit,
        uint256 paid,
        uint256 share,
        int256 balance,
        uint256 payout,
        uint256 spendingRoom,
        bool votedThisRound,
        bool withdrawn,
        bool frozen
    ) {
        Trip storage t = _trip(tripId);
        Member storage m = _members[tripId][member];
        joined = m.joined;
        deposit = m.deposit;
        paid = m.paid;
        share = m.share;
        balance = int256(uint256(m.paid)) - int256(uint256(m.share));
        withdrawn = m.withdrawn;
        payout = (m.joined && !m.withdrawn) ? uint256(m.deposit) + m.paid - m.share : 0;
        spendingRoom = m.deposit - m.share;
        votedThisRound = m.joined && m.votedVersion == t.ledgerVersion;
        frozen = m.joined && m.deposit < t.minDeposit;
    }

    /// @notice Details of one expense, including who was charged how much.
    function getExpense(uint256 tripId, uint256 expenseId) external view returns (
        address payer,
        uint256 amount,
        bool active,
        bool isCustom,
        uint256 disputes,
        uint256 disputesNeeded,
        address[] memory participants,
        uint256[] memory shares
    ) {
        _trip(tripId);
        Expense storage e = _expenses[tripId][expenseId];
        if (e.payer == address(0)) revert ExpenseNotActive();
        payer = e.payer;
        amount = e.amount;
        active = e.active;
        isCustom = e.isCustom;
        disputes = e.disputeCount;
        disputesNeeded = _disputesNeeded(tripId, e);
        (participants, shares) = _listParticipants(tripId, expenseId, e);
    }

    // ═══════════════════════════════════════════════════════════════════════
    //                         INTERNAL HELPERS
    // ═══════════════════════════════════════════════════════════════════════

    /// Adds `who` to the next free seat.
    function _addSeat(Trip storage t, uint256 tripId, address who) private {
        if (who == address(0)) revert ZeroAddress();
        Member storage m = _members[tripId][who];
        if (m.invited) revert AlreadyInvited(who);
        m.invited = true;
        m.seat = uint8(t.members.length);
        t.members.push(who);
    }

    /// Checks shared by both addExpense functions: trip is open, still before endTime, and the caller has joined.
    function _beginExpense(uint256 tripId) private view returns (Trip storage t, Member storage payer) {
        t = _openTrip(tripId);
        if (block.timestamp >= t.endTime) revert ExpensesClosed();
        payer = _joinedMember(tripId, msg.sender);
    }

    /// Body of addExpense (kept separate so Solidity doesn't hit "stack too deep").
    function _addEqualExpense(uint256 tripId, uint256 amount, address[] calldata participants)
        private
        returns (uint256 expenseId, uint256 charged, uint256[] memory shares)
    {
        (Trip storage t, Member storage payer) = _beginExpense(tripId);
        uint256 count = participants.length;
        if (count == 0) revert NoParticipants();
        uint256 share = amount / count;
        if (share == 0) revert AmountTooSmall();

        uint64 mask;
        shares = new uint256[](count);
        for (uint256 i; i < count; ++i) {
            (mask, ) = _charge(tripId, mask, participants[i], share);
            shares[i] = share;
        }
        charged = share * count;                 // any indivisible leftover (< count wei) is not charged
        expenseId = _recordExpense(t, tripId, payer, charged, mask, count, false);
    }

    /// Body of addExpenseCustom.
    function _addCustomExpense(uint256 tripId, address[] calldata participants, uint256[] calldata shares)
        private
        returns (uint256 expenseId, uint256 total)
    {
        (Trip storage t, Member storage payer) = _beginExpense(tripId);
        if (participants.length == 0) revert NoParticipants();
        if (shares.length != participants.length) revert LengthMismatch();

        expenseId = t.expenseCount + 1;          // the id _recordExpense is about to assign
        uint64 mask;
        (mask, total) = _chargeCustom(tripId, expenseId, participants, shares);
        _recordExpense(t, tripId, payer, total, mask, participants.length, true);
    }

    /// Charges each participant their own share, saves the shares so the expense can be reversed later,
    /// and adds up the total in the same pass.
    function _chargeCustom(uint256 tripId, uint256 expenseId, address[] calldata participants, uint256[] calldata shares)
        private
        returns (uint64 mask, uint256 total)
    {
        for (uint256 i; i < participants.length; ++i) {
            uint256 s = shares[i];
            if (s == 0) revert ZeroShare();
            uint8 seat;
            (mask, seat) = _charge(tripId, mask, participants[i], s);
            _customShares[tripId][expenseId][seat] = s;
            total += s;
        }
    }

    /// THE CORE RULE: adds `amount` to `who`'s share, but only if they aren't frozen and their deposit
    /// still covers their total share. This is what makes settlement guaranteed: no one can owe more
    /// than they have locked in.
    function _charge(uint256 tripId, uint64 mask, address who, uint256 amount)
        private
        returns (uint64 newMask, uint8 seat)
    {
        Member storage m = _members[tripId][who];
        if (!m.joined) revert NotAMember(who);
        seat = m.seat;
        uint64 bit = uint64(1) << seat;
        if (mask & bit != 0) revert DuplicateParticipant(who);

        uint256 deposit = m.deposit;
        uint256 newShare = uint256(m.share) + amount;

        // Frozen: the group voted the minimum above this member's deposit and they haven't topped up.
        // The top-up reported is enough to unfreeze them AND cover this charge, so one top-up is enough.
        uint256 minDeposit = _trips[tripId].minDeposit;
        if (deposit < minDeposit) {
            uint256 required = newShare > minDeposit ? newShare : minDeposit;
            revert MemberFrozen(who, required - deposit);
        }
        if (newShare > deposit) revert InsufficientDeposit(who, newShare - deposit);
        m.share = uint96(newShare);                // safe: newShare <= deposit, which is a uint96
        newMask = mask | bit;
    }

    /// Credits the payer and stores the expense (2 storage slots).
    function _recordExpense(
        Trip storage t,
        uint256 tripId,
        Member storage payer,
        uint256 amount,
        uint64 mask,
        uint256 count,
        bool isCustom
    ) private returns (uint256 expenseId) {
        if (amount > type(uint96).max) revert AmountTooLarge();
        payer.paid += uint96(amount);        // amount was just checked to fit; the += itself reverts on overflow
        expenseId = ++t.expenseCount;
        _expenses[tripId][expenseId] = Expense({
            payer: msg.sender,
            amount: uint96(amount),
            participants: mask,
            disputedBy: 0,
            participantCount: uint8(count),   // count <= 64, guaranteed by the duplicate check in _charge
            disputeCount: 0,
            isCustom: isCustom,
            active: true
        });
        t.ledgerVersion += 1;                // the ledger changed, so earlier settle votes stop counting
    }

    /// Undoes every charge and the payer's credit. Used by removeExpense and by a successful dispute.
    function _reverseExpense(Trip storage t, uint256 tripId, uint256 expenseId, Expense storage e) private {
        e.active = false;
        bool custom = e.isCustom;
        uint256 equalShare = custom ? 0 : uint256(e.amount) / e.participantCount;
        uint64 mask = e.participants;

        // Walk the bitmask: seat 0, 1, 2, ... and stop when no bits are left.
        for (uint256 seat; mask != 0; ++seat) {
            if (mask & 1 == 1) {
                uint256 s = custom ? _customShares[tripId][expenseId][seat] : equalShare;
                _members[tripId][t.members[seat]].share -= uint96(s);   // s was charged earlier, so s <= share
            }
            mask >>= 1;
        }
        _members[tripId][e.payer].paid -= e.amount;
        t.ledgerVersion += 1;                // the ledger changed, so earlier settle votes stop counting
    }

    /// Reads every joined member's raise vote once. Returns how many agreed to at least `amount` (for the
    /// event), and `agreed`: the highest vote that at least `needed` members agreed to (0 if none is above
    /// `currentMin`). That is simply the `needed`-th largest vote. Groups are small (≤ 64), so a plain
    /// count over the votes in memory is cheaper and easier to check than sorting.
    function _minDepositTally(Trip storage t, uint256 tripId, uint256 currentMin, uint256 amount, uint256 needed)
        private
        view
        returns (uint256 supporters, uint256 agreed)
    {
        address[] storage seats = t.members;
        uint256[] memory votes = new uint256[](seats.length);
        uint256 n;
        for (uint256 i; i < seats.length; ++i) {
            // Only joined members can vote, so a non-zero vote already implies "joined"; skipping that
            // check means one storage read per member instead of two.
            uint256 v = _members[tripId][seats[i]].minDepositVote;
            if (v > currentMin) {                      // votes at or below the current minimum are used up
                votes[n++] = v;
                if (v >= amount) ++supporters;
            }
        }
        if (n < needed) return (supporters, 0);        // not enough live votes for any raise
        for (uint256 i; i < n; ++i) {
            uint256 candidate = votes[i];
            if (candidate <= agreed) continue;
            uint256 count;
            for (uint256 j; j < n; ++j) if (votes[j] >= candidate) ++count;
            if (count >= needed) agreed = candidate;
        }
    }

    /// Strict majority of the people charged, NOT counting the payer.
    function _disputesNeeded(uint256 tripId, Expense storage e) private view returns (uint256) {
        uint256 others = e.participantCount;
        uint64 payerBit = uint64(1) << _members[tripId][e.payer].seat;
        if (e.participants & payerBit != 0) others -= 1;
        return others / 2 + 1;
    }

    function _settle(Trip storage t, uint256 tripId, bool byDeadline) private {
        t.status = Status.Settled;
        emit TripSettled(tripId, byDeadline);
    }

    /// Escrow still held for a trip: the sum of payouts not yet withdrawn.
    function _potOf(Trip storage t, uint256 tripId) private view returns (uint256 pot) {
        for (uint256 i; i < t.members.length; ++i) {
            Member storage m = _members[tripId][t.members[i]];
            if (m.joined && !m.withdrawn) pot += uint256(m.deposit) + m.paid - m.share;
        }
    }

    /// Turns an expense's bitmask back into addresses and amounts (for getExpense).
    function _listParticipants(uint256 tripId, uint256 expenseId, Expense storage e)
        private
        view
        returns (address[] memory participants, uint256[] memory shares)
    {
        participants = new address[](e.participantCount);
        shares = new uint256[](e.participantCount);
        address[] storage seats = _trips[tripId].members;
        uint64 mask = e.participants;
        uint256 k;
        for (uint256 seat; mask != 0; ++seat) {
            if (mask & 1 == 1) {
                participants[k] = seats[seat];
                shares[k] = e.isCustom ? _customShares[tripId][expenseId][seat] : uint256(e.amount) / e.participantCount;
                ++k;
            }
            mask >>= 1;
        }
    }

    /// Narrows an ETH amount to the uint96 used in storage, reverting instead of silently cutting it off.
    function _toUint96(uint256 x) private pure returns (uint96) {
        if (x > type(uint96).max) revert AmountTooLarge();
        return uint96(x);
    }

    function _trip(uint256 tripId) private view returns (Trip storage t) {
        t = _trips[tripId];
        if (t.organizer == address(0)) revert TripNotFound();
    }

    function _openTrip(uint256 tripId) private view returns (Trip storage t) {
        t = _trip(tripId);
        if (t.status != Status.Open) revert TripNotOpen();
    }

    function _joinedMember(uint256 tripId, address who) private view returns (Member storage m) {
        m = _members[tripId][who];
        if (!m.joined) revert NotAMember(who);
    }

    function _activeExpense(uint256 tripId, uint256 expenseId) private view returns (Expense storage e) {
        e = _expenses[tripId][expenseId];
        if (!e.active) revert ExpenseNotActive();
    }
}
