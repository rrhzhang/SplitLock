// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract SplitLock {
    enum Status { Open, Settled }

    /// A trip and its members. Fields are ordered so small values share storage slots.
    struct Trip {
        string  name;
        address organizer;
        uint64  endTime;         // no new expenses after this time
        uint8   joinedCount;
        Status  status;
        uint32  expenseCount;
        uint32  ledgerVersion;   // incremented on every expense change; settle votes are tied to it
        uint32  votesVersion;    // ledgerVersion the current settle votes belong to
        uint8   settleVotes;
        uint96  minDeposit;
        address[] members;       // index = seat
    }

    /// A member's position in one trip, packed into two storage slots.
    struct Member {
        uint96  deposit;
        uint96  share;           // total charged to this member
        uint32  votedVersion;    // ledgerVersion of their last settle vote
        uint8   seat;            // index in Trip.members and bit position in expense bitmasks
        bool    invited;
        bool    joined;
        bool    withdrawn;
        uint96  paid;            // total this member paid for the group
        uint96  minDepositVote;  // highest minimum deposit they agreed to
    }

    /// A recorded expense, packed into two storage slots.
    struct Expense {
        address payer;
        uint96  amount;
        uint64  participants;    // bitmask: bit k set = seat k is charged
        uint64  disputedBy;      // bitmask of seats that disputed
        uint8   participantCount;
        uint8   disputeCount;
        bool    isCustom;
        bool    active;
    }

    uint8   public constant MAX_MEMBERS = 64;            // width of the participant bitmasks
    uint64  public constant MAX_TRIP_LENGTH = 365 days;
    uint256 public constant BUFFER_PERCENT = 20;

    /// Time after `endTime` during which expenses can still be disputed before {forceSettle} is allowed.
    uint64 public immutable DISPUTE_WINDOW;

    uint256 public tripCount;
    mapping(uint256 => Trip) private _trips;
    mapping(uint256 => mapping(address => Member)) private _members;
    mapping(uint256 => mapping(uint256 => Expense)) private _expenses;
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
    error TripNotOpen();
    error TripNotSettled();
    error InvalidDuration();
    error TooManyMembers();
    error ZeroAddress();
    error AlreadyInvited(address who);
    error NotInvited();
    error AlreadyJoined();
    error NotAMember(address who);
    error DepositTooLow(uint256 sent, uint256 required);
    error ZeroAmount();
    error ExpensesClosed();
    error NoParticipants();
    error LengthMismatch();
    error ZeroShare();
    error AmountTooSmall();
    error AmountTooLarge();
    error DuplicateParticipant(address who);
    error InsufficientDeposit(address who, uint256 topUpNeeded);
    error MemberFrozen(address who, uint256 topUpNeeded);
    error MinDepositNotHigher(uint256 currentMinDeposit);
    error ExpenseNotActive();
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

    /// @notice Creates a trip with a fixed member list. The caller is the organizer and joins with `msg.value`.
    /// @param invitees         other members (the caller is added as seat 0)
    /// @param estimatedBudget  expected shared costs for the whole group, used to set the minimum deposit
    /// @param durationSeconds  how long expenses can be recorded
    function createTrip(
        string calldata name,
        address[] calldata invitees,
        uint256 estimatedBudget,
        uint64 durationSeconds
    ) external payable returns (uint256 tripId) {
        if (durationSeconds == 0 || durationSeconds > MAX_TRIP_LENGTH) revert InvalidDuration();
        if (invitees.length >= MAX_MEMBERS) revert TooManyMembers();          // organizer takes one seat
        if (estimatedBudget == 0) revert ZeroAmount();
        uint256 minDeposit = minDepositFor(estimatedBudget, invitees.length + 1);

        tripId = ++tripCount;
        Trip storage t = _trips[tripId];
        t.name = name;
        t.organizer = msg.sender;
        t.endTime = uint64(block.timestamp) + durationSeconds;
        t.minDeposit = _toUint96(minDeposit);
        t.ledgerVersion = 1;

        _addSeat(t, tripId, msg.sender);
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

    /// @notice Minimum deposit per member: `estimatedBudget ÷ people`, plus BUFFER_PERCENT, rounded up.
    function minDepositFor(uint256 estimatedBudget, uint256 people) public pure returns (uint256) {
        if (people == 0) revert NoParticipants();
        uint256 denominator = people * 100;
        return (estimatedBudget * (100 + BUFFER_PERCENT) + denominator - 1) / denominator;
    }

    /// @notice Joins a trip the caller was invited to, depositing `msg.value` (at least the current minimum).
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
    function topUp(uint256 tripId) external payable {
        _openTrip(tripId);
        Member storage m = _joinedMember(tripId, msg.sender);
        if (msg.value == 0) revert ZeroAmount();

        m.deposit = _toUint96(uint256(m.deposit) + msg.value);
        emit DepositAdded(tripId, msg.sender, msg.value, m.deposit);
    }

    /// @notice Votes to raise the trip's minimum deposit to at most `newMinDeposit`. The minimum becomes the
    ///         highest amount a majority of joined members agreed to. Members below it are frozen until they top up.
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
            t.minDeposit = uint96(agreed);            // votes are checked to fit uint96
            emit MinDepositRaised(tripId, oldMin, agreed);
        }
    }

    /// @notice Records a payment by the caller, split equally among `participants`.
    /// @dev Any remainder that doesn't divide evenly is not charged.
    /// @param memo  description, emitted in {ExpenseAdded} but not stored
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

    /// @notice Records a payment by the caller, charging `shares[i]` to `participants[i]`.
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

    /// @notice Removes an expense the caller recorded and reverses all of its charges.
    function removeExpense(uint256 tripId, uint256 expenseId) external {
        Trip storage t = _openTrip(tripId);
        Expense storage e = _activeExpense(tripId, expenseId);
        if (e.payer != msg.sender) revert NotPayer();

        _reverseExpense(t, tripId, expenseId, e);
        emit ExpenseRemoved(tripId, expenseId, false);
    }

    /// @notice Disputes an expense the caller was charged for. The expense is voided once a strict majority
    ///         of the people charged (excluding the payer) have disputed it.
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

    /// @notice Net position of `member` (`paid − share`). Positive means the group owes them.
    function getBalance(uint256 tripId, address member) external view returns (int256) {
        _trip(tripId);
        Member storage m = _members[tripId][member];
        return int256(uint256(m.paid)) - int256(uint256(m.share));
    }

    /// @notice Votes to settle the trip. It settles once more than half of joined members vote on the same
    ///         ledger; any expense change resets the votes.
    function voteToSettle(uint256 tripId) external {
        Trip storage t = _openTrip(tripId);
        Member storage m = _joinedMember(tripId, msg.sender);

        if (t.votesVersion != t.ledgerVersion) {      // ledger changed since the last vote: new round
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

    /// @notice Settles the trip without a vote once `endTime + DISPUTE_WINDOW` has passed.
    function forceSettle(uint256 tripId) external {
        Trip storage t = _openTrip(tripId);
        _joinedMember(tripId, msg.sender);
        uint256 allowedAt = uint256(t.endTime) + DISPUTE_WINDOW;
        if (block.timestamp < allowedAt) revert TooEarly(allowedAt);

        _settle(t, tripId, true);
    }

    /// @notice Sends the caller their payout (`deposit + paid − share`) after the trip has settled.
    /// @dev State is updated before the transfer to prevent re-entrancy.
    function withdraw(uint256 tripId) external {
        Trip storage t = _trip(tripId);
        if (t.status != Status.Settled) revert TripNotSettled();
        Member storage m = _joinedMember(tripId, msg.sender);
        if (m.withdrawn) revert AlreadyWithdrawn();

        uint256 payout = uint256(m.deposit) + m.paid - m.share;   // share <= deposit, so never negative
        if (payout == 0) revert NothingToWithdraw();

        m.withdrawn = true;
        (bool ok, ) = payable(msg.sender).call{value: payout}("");
        if (!ok) revert TransferFailed();
        emit Withdrawn(tripId, msg.sender, payout);
    }

    /// @notice Summary of a trip; `pot` is the ETH still held for it.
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

    /// @notice Settle-vote progress for the current round and the trip's deadlines.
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

    /// @notice Invited addresses in seat order (seat 0 is the organizer).
    function getMembers(uint256 tripId) external view returns (address[] memory) {
        return _trip(tripId).members;
    }

    /// @notice A member's stored values and derived figures: balance, payout, spending room and frozen status.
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

    /// @notice An expense with its participants and their shares.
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

    /// Assigns `who` the next seat.
    function _addSeat(Trip storage t, uint256 tripId, address who) private {
        if (who == address(0)) revert ZeroAddress();
        Member storage m = _members[tripId][who];
        if (m.invited) revert AlreadyInvited(who);
        m.invited = true;
        m.seat = uint8(t.members.length);
        t.members.push(who);
    }

    /// Checks shared by both expense functions: trip open, before `endTime`, caller has joined.
    function _beginExpense(uint256 tripId) private view returns (Trip storage t, Member storage payer) {
        t = _openTrip(tripId);
        if (block.timestamp >= t.endTime) revert ExpensesClosed();
        payer = _joinedMember(tripId, msg.sender);
    }

    /// Implements {addExpense} (split out to stay within the stack limit).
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
        charged = share * count;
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

        expenseId = t.expenseCount + 1;          // id that _recordExpense will assign
        uint64 mask;
        (mask, total) = _chargeCustom(tripId, expenseId, participants, shares);
        _recordExpense(t, tripId, payer, total, mask, participants.length, true);
    }

    /// Charges and stores each custom share, returning the participant bitmask and total.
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

    /// Adds `amount` to `who`'s share, reverting if they aren't a member, are listed twice, are frozen,
    /// or the new share would exceed their deposit.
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
            uint256 required = newShare > minDeposit ? newShare : minDeposit;   // enough to unfreeze and cover this charge
            revert MemberFrozen(who, required - deposit);
        }
        if (newShare > deposit) revert InsufficientDeposit(who, newShare - deposit);
        m.share = uint96(newShare);                // fits: newShare <= deposit
        newMask = mask | bit;
    }

    /// Credits the payer, stores the expense and bumps `ledgerVersion`.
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
        payer.paid += uint96(amount);
        expenseId = ++t.expenseCount;
        _expenses[tripId][expenseId] = Expense({
            payer: msg.sender,
            amount: uint96(amount),
            participants: mask,
            disputedBy: 0,
            participantCount: uint8(count),       // at most 64 (duplicates are rejected)
            disputeCount: 0,
            isCustom: isCustom,
            active: true
        });
        t.ledgerVersion += 1;
    }

    /// Reverses every charge and the payer's credit, and bumps `ledgerVersion`.
    function _reverseExpense(Trip storage t, uint256 tripId, uint256 expenseId, Expense storage e) private {
        e.active = false;
        bool custom = e.isCustom;
        uint256 equalShare = custom ? 0 : uint256(e.amount) / e.participantCount;
        uint64 mask = e.participants;

        for (uint256 seat; mask != 0; ++seat) {
            if (mask & 1 == 1) {
                uint256 s = custom ? _customShares[tripId][expenseId][seat] : equalShare;
                _members[tripId][t.members[seat]].share -= uint96(s);
            }
            mask >>= 1;
        }
        _members[tripId][e.payer].paid -= e.amount;
        t.ledgerVersion += 1;
    }

    /// Counts raise votes above `currentMin`. Returns how many are at least `amount`, and the highest amount
    /// that at least `needed` votes support (0 if none).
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

    /// Disputes needed to void `e`: a strict majority of those charged, excluding the payer.
    function _disputesNeeded(uint256 tripId, Expense storage e) private view returns (uint256) {
        uint256 others = e.participantCount;
        uint64 payerBit = uint64(1) << _members[tripId][e.payer].seat;
        if (e.participants & payerBit != 0) others -= 1;
        return others / 2 + 1;
    }

    /// Marks the trip settled.
    function _settle(Trip storage t, uint256 tripId, bool byDeadline) private {
        t.status = Status.Settled;
        emit TripSettled(tripId, byDeadline);
    }

    /// ETH still held for a trip: the sum of payouts not yet withdrawn.
    function _potOf(Trip storage t, uint256 tripId) private view returns (uint256 pot) {
        for (uint256 i; i < t.members.length; ++i) {
            Member storage m = _members[tripId][t.members[i]];
            if (m.joined && !m.withdrawn) pot += uint256(m.deposit) + m.paid - m.share;
        }
    }

    /// Expands an expense's bitmask into participant addresses and shares.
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

    /// Converts to uint96, reverting instead of truncating.
    function _toUint96(uint256 x) private pure returns (uint96) {
        if (x > type(uint96).max) revert AmountTooLarge();
        return uint96(x);
    }

    /// Loads a trip, reverting if it doesn't exist.
    function _trip(uint256 tripId) private view returns (Trip storage t) {
        t = _trips[tripId];
        if (t.organizer == address(0)) revert TripNotFound();
    }

    /// Loads a trip that hasn't settled.
    function _openTrip(uint256 tripId) private view returns (Trip storage t) {
        t = _trip(tripId);
        if (t.status != Status.Open) revert TripNotOpen();
    }

    /// Loads a member who has joined.
    function _joinedMember(uint256 tripId, address who) private view returns (Member storage m) {
        m = _members[tripId][who];
        if (!m.joined) revert NotAMember(who);
    }

    /// Loads an expense that hasn't been removed or voided.
    function _activeExpense(uint256 tripId, uint256 expenseId) private view returns (Expense storage e) {
        e = _expenses[tripId][expenseId];
        if (!e.active) revert ExpenseNotActive();
    }
}
