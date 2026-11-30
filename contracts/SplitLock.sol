// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract SplitLock {
    enum Status { Open, Settled }

    /// One trip. Small fields are ordered so they share storage slots.
    struct Trip {
        string  name;            // display name
        address organizer;       // whoever called createTrip
        uint64  endTime;         // no NEW expenses after this unix time
        uint8   joinedCount;     // members who have deposited
        Status  status;          // Open -> Settled (one way)
        uint32  expenseCount;    // expense ids run 1..expenseCount
        uint32  ledgerVersion;   // +1 whenever an expense is added or removed
        uint32  votesVersion;    // which ledgerVersion the current settle votes are for
        uint8   settleVotes;     // votes cast for the current ledgerVersion
        uint96  minDeposit;      // can only go up (by vote); shares a slot with the counters above
        address[] members;       // everyone invited, in seat order (seat = array index)
    }

    /// One member of one trip: 2 storage slots. Everything _charge needs is in slot 0, so a charge
    /// touches one slot, and a member's first charge updates it instead of creating a new one.
    /// uint96 holds ~79 billion ETH; amounts are range-checked before narrowing (_toUint96).
    struct Member {
        uint96  deposit;         // slot 0: ETH in escrow
        uint96  share;           //         total charged to them (debits)
        uint32  votedVersion;    //         ledgerVersion they last voted to settle on (0 = never)
        uint8   seat;            //         index in trip.members = their bit in the bitmasks
        bool    invited;
        bool    joined;
        bool    withdrawn;
        uint96  paid;            // slot 1: total they paid for the group (credits)
        uint96  minDepositVote;  //         highest minDeposit they agreed to (0 = none)
    }

    /// One expense: 2 storage slots whatever the group size. Participants are a 64-bit bitmask
    /// (bit k = seat k is charged) instead of an address array.
    struct Expense {
        address payer;           // slot 0
        uint96  amount;          //         total charged
        uint64  participants;    // slot 1: bitmask of seats charged
        uint64  disputedBy;      //         bitmask of seats that disputed
        uint8   participantCount;
        uint8   disputeCount;
        bool    isCustom;        //         false = equal split
        bool    active;          //         false once removed or voided
    }

    uint8   public constant MAX_MEMBERS = 64;            // bitmask width
    uint64  public constant MAX_TRIP_LENGTH = 365 days;
    uint256 public constant BUFFER_PERCENT = 20;         // added on top of budget ÷ people

    /// Grace period after `endTime` for late disputes before {forceSettle} is allowed.
    /// Set at deployment, e.g. 120 for testing or 172800 (2 days) in production.
    uint64 public immutable DISPUTE_WINDOW;

    uint256 public tripCount;                                              // trip ids run 1..tripCount
    mapping(uint256 => Trip) private _trips;
    mapping(uint256 => mapping(address => Member)) private _members;      // tripId => member
    mapping(uint256 => mapping(uint256 => Expense)) private _expenses;    // tripId => expenseId
    mapping(uint256 => mapping(uint256 => mapping(uint256 => uint256))) private _customShares; // tripId => expenseId => seat => share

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

    error TripNotFound();
    error TripNotOpen();                                   // already settled
    error TripNotSettled();
    error InvalidDuration();                               // 0 or over MAX_TRIP_LENGTH
    error TooManyMembers();
    error ZeroAddress();
    error AlreadyInvited(address who);
    error NotInvited();
    error AlreadyJoined();
    error NotAMember(address who);                         // not invited, or hasn't deposited
    error DepositTooLow(uint256 sent, uint256 required);
    error ZeroAmount();
    error ExpensesClosed();                                // past endTime
    error NoParticipants();
    error LengthMismatch();
    error ZeroShare();
    error AmountTooSmall();                                // equal split would charge 0 wei each
    error AmountTooLarge();                                // above the uint96 storage limit
    error DuplicateParticipant(address who);
    error InsufficientDeposit(address who, uint256 topUpNeeded);   // the settlement guarantee
    error MemberFrozen(address who, uint256 topUpNeeded);          // deposit below a raised minimum
    error MinDepositNotHigher(uint256 currentMinDeposit);
    error ExpenseNotActive();                              // never existed, or removed/voided
    error NotPayer();
    error NotAParticipant();
    error PayerCannotDispute();
    error AlreadyDisputed();
    error AlreadyVoted();
    error TooEarly(uint256 allowedAt);
    error AlreadyWithdrawn();
    error NothingToWithdraw();
    error TransferFailed();

    /// @param disputeWindowSeconds  value for {DISPUTE_WINDOW}
    constructor(uint64 disputeWindowSeconds) {
        DISPUTE_WINDOW = disputeWindowSeconds;
    }

    /// @notice Creates a trip. The caller becomes the organizer and joins with `msg.value` as their deposit.
    /// @dev `minDeposit` is derived via {minDepositFor}, so the buffer cannot be skipped. The member list is
    ///      final: nobody can be added later, which keeps dispute and settle majorities from being diluted.
    /// @param invitees         other members, excluding the caller (who takes seat 0)
    /// @param estimatedBudget  expected total of shared costs for the whole group, in wei
    /// @param durationSeconds  how long expenses can be recorded, up to {MAX_TRIP_LENGTH}
    /// @return tripId          the new trip's id, starting at 1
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

        _addSeat(t, tripId, msg.sender);                                     // organizer = seat 0
        for (uint256 i; i < invitees.length; ++i) {
            _addSeat(t, tripId, invitees[i]);
        }

        if (msg.value < minDeposit) revert DepositTooLow(msg.value, minDeposit);
        Member storage org = _members[tripId][msg.sender];
        org.joined = true;
        org.deposit = _toUint96(msg.value);
        t.joinedCount = 1;

        emit TripCreated(tripId, msg.sender, name, estimatedBudget, minDeposit, t.endTime, t.members);
        emit MemberJoined(tripId, msg.sender, msg.value);
    }

    /// @notice Minimum deposit for a trip: `estimatedBudget ÷ people × (100 + BUFFER_PERCENT)%`, rounded up.
    /// @dev Exposed so callers can preview the value before {createTrip}. Reverts if `people` is 0.
    function minDepositFor(uint256 estimatedBudget, uint256 people) public pure returns (uint256) {
        if (people == 0) revert NoParticipants();
        uint256 denominator = people * 100;
        return (estimatedBudget * (100 + BUFFER_PERCENT) + denominator - 1) / denominator;
    }

    /// @notice Joins an invited caller to the trip, with `msg.value` as their deposit.
    /// @dev Requires at least the current `minDeposit`, which may have been raised since creation.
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

    /// @notice Adds `msg.value` to the caller's deposit.
    /// @dev Reaching the current `minDeposit` unfreezes the caller; no separate step is needed.
    function topUp(uint256 tripId) external payable {
        _openTrip(tripId);
        Member storage m = _joinedMember(tripId, msg.sender);
        if (msg.value == 0) revert ZeroAmount();

        m.deposit = _toUint96(uint256(m.deposit) + msg.value);
        emit DepositAdded(tripId, msg.sender, msg.value, m.deposit);
    }

    /// @notice Records the caller's agreement to raise the trip's minimum deposit to at most `newMinDeposit`.
    /// @dev A vote for X also counts toward any raise below X. The minimum becomes the highest amount agreed
    ///      to by a majority of joined members (see {_minDepositTally}). Members whose deposit is then below it
    ///      are frozen out of new expenses until they top up; existing charges are unaffected. Only allowed
    ///      before `endTime`, and only upward. A new vote replaces the caller's previous one.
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
            t.minDeposit = uint96(agreed);            // every vote was range-checked above
            emit MinDepositRaised(tripId, oldMin, agreed);
        }
    }

    /// @notice Records a payment made by the caller, split equally among `participants`.
    /// @dev The caller is always the payer and must list themselves to share the cost. Any remainder of
    ///      `amount / participants.length` is not charged, so the recorded total is `share × count`.
    ///      Reverts if any participant is frozen or cannot cover their share (see {_charge}).
    /// @param memo  free-text description, emitted in {ExpenseAdded} but not stored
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

    /// @notice Records a payment made by the caller, charging `shares[i]` to `participants[i]`.
    /// @dev The recorded total is the sum of `shares`. Per-participant shares are stored so the expense can be
    ///      reversed exactly, which makes this more expensive than {addExpense}.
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

    /// @notice Retracts an expense recorded by the caller, reversing every charge and the caller's credit.
    /// @dev Allowed until settlement, including after `endTime`. Starts a new settle-vote round.
    function removeExpense(uint256 tripId, uint256 expenseId) external {
        Trip storage t = _openTrip(tripId);
        Expense storage e = _activeExpense(tripId, expenseId);
        if (e.payer != msg.sender) revert NotPayer();

        _reverseExpense(t, tripId, expenseId, e);
        emit ExpenseRemoved(tripId, expenseId, false);
    }

    /// @notice Registers the caller's objection to an expense they were charged for.
    /// @dev The expense is voided once a strict majority of those charged, excluding the payer, have objected.
    ///      The payer cannot dispute. Allowed until settlement, including the window after `endTime`.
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

    /// @notice Net position of `member`: `paid − share`. Positive means the group owes them; negative means
    ///         they owe the group (already covered by their deposit). Returns 0 for non-members.
    function getBalance(uint256 tripId, address member) external view returns (int256) {
        _trip(tripId);
        Member storage m = _members[tripId][member];
        return int256(uint256(m.paid)) - int256(uint256(m.share));
    }

    /// @notice Votes to close the trip, which settles once more than half of joined members have voted.
    /// @dev Votes are bound to the current `ledgerVersion`: any added, removed or voided expense starts a new
    ///      round, so an expense cannot be slipped in before the deciding vote. Does not wait for `endTime`.
    function voteToSettle(uint256 tripId) external {
        Trip storage t = _openTrip(tripId);
        Member storage m = _joinedMember(tripId, msg.sender);

        if (t.votesVersion != t.ledgerVersion) {      // ledger changed since the last votes: start over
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

    /// @notice Closes the trip without a vote once `endTime + DISPUTE_WINDOW` has passed.
    /// @dev Ensures funds cannot be held indefinitely by members who never vote. Callable by any member.
    function forceSettle(uint256 tripId) external {
        Trip storage t = _openTrip(tripId);
        _joinedMember(tripId, msg.sender);
        uint256 allowedAt = uint256(t.endTime) + DISPUTE_WINDOW;
        if (block.timestamp < allowedAt) revert TooEarly(allowedAt);

        _settle(t, tripId, true);
    }

    /// @notice Sends the caller their payout, `deposit + paid − share`, after the trip has settled.
    /// @dev Pull-based, so a recipient that rejects ETH affects only itself. State is updated before the
    ///      transfer (checks-effects-interactions) to prevent re-entrancy.
    function withdraw(uint256 tripId) external {
        Trip storage t = _trip(tripId);
        if (t.status != Status.Settled) revert TripNotSettled();
        Member storage m = _joinedMember(tripId, msg.sender);
        if (m.withdrawn) revert AlreadyWithdrawn();

        uint256 payout = uint256(m.deposit) + m.paid - m.share;   // never negative: share <= deposit always
        if (payout == 0) revert NothingToWithdraw();

        m.withdrawn = true;
        (bool ok, ) = payable(msg.sender).call{value: payout}("");
        if (!ok) revert TransferFailed();
        emit Withdrawn(tripId, msg.sender, payout);
    }

    /// @notice Summary of a trip. `minDeposit` is the current minimum; `pot` is the ETH still held for it.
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

    /// @notice Settle-vote progress and the trip's deadlines (unix seconds).
    /// @dev `votes` counts only the current round, so it resets to 0 after any ledger change.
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

    /// @notice All invited addresses in seat order; seat 0 is the organizer.
    function getMembers(uint256 tripId) external view returns (address[] memory) {
        return _trip(tripId).members;
    }

    /// @notice Full state of one member, plus the values derived from it.
    /// @dev `balance = paid − share`; `payout` is what {withdraw} would send (0 once withdrawn);
    ///      `spendingRoom = deposit − share`; `frozen` means `deposit` is below the current `minDeposit`.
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

    /// @notice One expense with its participants and their shares, in seat order.
    /// @dev Removed or voided expenses remain readable with `active = false`; unused ids revert.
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

    /// Assigns `who` the next seat. Rejects the zero address and duplicates, including the organizer.
    function _addSeat(Trip storage t, uint256 tripId, address who) private {
        if (who == address(0)) revert ZeroAddress();
        Member storage m = _members[tripId][who];
        if (m.invited) revert AlreadyInvited(who);
        m.invited = true;
        m.seat = uint8(t.members.length);
        t.members.push(who);
    }

    /// Preconditions shared by both expense paths: trip open, before `endTime`, caller has joined.
    function _beginExpense(uint256 tripId) private view returns (Trip storage t, Member storage payer) {
        t = _openTrip(tripId);
        if (block.timestamp >= t.endTime) revert ExpensesClosed();
        payer = _joinedMember(tripId, msg.sender);
    }

    /// Implements {addExpense}; a separate function to stay within the EVM stack limit.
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
        charged = share * count;                 // the leftover (< count wei) isn't charged
        expenseId = _recordExpense(t, tripId, payer, charged, mask, count, false);
    }

    /// Implements {addExpenseCustom}.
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

    /// Charges each participant their share, stores it for exact reversal, and returns the total.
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

    /// Adds `amount` to `who`'s share, enforcing the contract's invariant `share <= deposit`.
    /// Also rejects non-members, duplicates within one expense, and frozen members. For a frozen member,
    /// `topUpNeeded` covers both unfreezing and this charge, so a single top-up always suffices.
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

        uint256 minDeposit = _trips[tripId].minDeposit;
        if (deposit < minDeposit) {
            uint256 required = newShare > minDeposit ? newShare : minDeposit;
            revert MemberFrozen(who, required - deposit);
        }
        if (newShare > deposit) revert InsufficientDeposit(who, newShare - deposit);
        m.share = uint96(newShare);                // fits: newShare <= deposit, a uint96
        newMask = mask | bit;
    }

    /// Credits the payer, stores the expense, and increments `ledgerVersion`.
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
        payer.paid += uint96(amount);            // the += itself reverts on overflow
        expenseId = ++t.expenseCount;
        _expenses[tripId][expenseId] = Expense({
            payer: msg.sender,
            amount: uint96(amount),
            participants: mask,
            disputedBy: 0,
            participantCount: uint8(count),       // <= 64, enforced by the duplicate check in _charge
            disputeCount: 0,
            isCustom: isCustom,
            active: true
        });
        t.ledgerVersion += 1;
    }

    /// Reverses every charge and the payer's credit, then increments `ledgerVersion`.
    /// Shared by {removeExpense} and a successful {disputeExpense}.
    function _reverseExpense(Trip storage t, uint256 tripId, uint256 expenseId, Expense storage e) private {
        e.active = false;
        bool custom = e.isCustom;
        uint256 equalShare = custom ? 0 : uint256(e.amount) / e.participantCount;
        uint64 mask = e.participants;

        for (uint256 seat; mask != 0; ++seat) {
            if (mask & 1 == 1) {
                uint256 s = custom ? _customShares[tripId][expenseId][seat] : equalShare;
                _members[tripId][t.members[seat]].share -= uint96(s);   // s was charged earlier, so s <= share
            }
            mask >>= 1;
        }
        _members[tripId][e.payer].paid -= e.amount;
        t.ledgerVersion += 1;
    }

    /// Counts raise votes. Returns `supporters`, the votes of at least `amount`, and `agreed`, the highest
    /// amount at least `needed` members support (the needed-th largest vote), or 0 if there is none.
    /// Votes at or below `currentMin` are ignored. Only joined members can vote, so the joined flag is not read.
    function _minDepositTally(Trip storage t, uint256 tripId, uint256 currentMin, uint256 amount, uint256 needed)
        private
        view
        returns (uint256 supporters, uint256 agreed)
    {
        address[] storage seats = t.members;
        uint256[] memory votes = new uint256[](seats.length);
        uint256 n;
        for (uint256 i; i < seats.length; ++i) {
            uint256 v = _members[tripId][seats[i]].minDepositVote;
            if (v > currentMin) {
                votes[n++] = v;
                if (v >= amount) ++supporters;
            }
        }
        if (n < needed) return (supporters, 0);
        for (uint256 i; i < n; ++i) {
            uint256 candidate = votes[i];
            if (candidate <= agreed) continue;
            uint256 count;
            for (uint256 j; j < n; ++j) if (votes[j] >= candidate) ++count;
            if (count >= needed) agreed = candidate;
        }
    }

    /// Number of disputes that voids `e`: a strict majority of those charged, excluding the payer.
    function _disputesNeeded(uint256 tripId, Expense storage e) private view returns (uint256) {
        uint256 others = e.participantCount;
        uint64 payerBit = uint64(1) << _members[tripId][e.payer].seat;
        if (e.participants & payerBit != 0) others -= 1;
        return others / 2 + 1;
    }

    /// Marks the trip settled, which is final and enables {withdraw}.
    function _settle(Trip storage t, uint256 tripId, bool byDeadline) private {
        t.status = Status.Settled;
        emit TripSettled(tripId, byDeadline);
    }

    /// ETH still held for a trip: the sum of payouts not yet withdrawn. Iterates all members; views only.
    function _potOf(Trip storage t, uint256 tripId) private view returns (uint256 pot) {
        for (uint256 i; i < t.members.length; ++i) {
            Member storage m = _members[tripId][t.members[i]];
            if (m.joined && !m.withdrawn) pot += uint256(m.deposit) + m.paid - m.share;
        }
    }

    /// Expands an expense's participant bitmask into addresses and shares, for {getExpense}.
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

    /// Narrows an amount to the uint96 storage type, reverting instead of truncating.
    function _toUint96(uint256 x) private pure returns (uint96) {
        if (x > type(uint96).max) revert AmountTooLarge();
        return uint96(x);
    }

    /// Loads a trip, reverting if it does not exist.
    function _trip(uint256 tripId) private view returns (Trip storage t) {
        t = _trips[tripId];
        if (t.organizer == address(0)) revert TripNotFound();
    }

    /// Loads a trip that has not settled.
    function _openTrip(uint256 tripId) private view returns (Trip storage t) {
        t = _trip(tripId);
        if (t.status != Status.Open) revert TripNotOpen();
    }

    /// Loads a member who has joined (deposited).
    function _joinedMember(uint256 tripId, address who) private view returns (Member storage m) {
        m = _members[tripId][who];
        if (!m.joined) revert NotAMember(who);
    }

    /// Loads an expense that has not been removed or voided.
    function _activeExpense(uint256 tripId, uint256 expenseId) private view returns (Expense storage e) {
        e = _expenses[tripId][expenseId];
        if (!e.active) revert ExpenseNotActive();
    }
}
