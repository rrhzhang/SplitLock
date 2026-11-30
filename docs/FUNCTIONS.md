# SplitLock: Function Reference

This document covers every public function in `contracts/SplitLock.sol`: what it does, who can call it and when, the inputs it takes, what can make it fail, and how much gas it uses.

> **Units:** every amount is in **wei**. 1 ETH = 10¹⁸ wei.
> 0.001 ETH = `1000000000000000` · 0.004 ETH = `4000000000000000`.
> In Remix's **VALUE** box you can type `4` and pick **Finney** (1 Finney = 0.001 ETH) instead of typing all the zeros.

**Rubric check:** the assignment asks for at least 2N = **8 interoperable functions** for our 4-person group. SplitLock has **10 functions that change state** and **6 read-only views**, plus the constructor. They run in a chain: `createTrip → joinTrip → addExpense… → voteToSettle → withdraw`, and the views report on every step.

---

## Quick map

| # | Function | Type | Who can call | When | Owner |
|---|---|---|---|---|---|
| 1 | [`createTrip`](#1-createtrip) | write, payable | anyone | anytime | Heather |
| 2 | [`joinTrip`](#2-jointrip) | write, payable | invited addresses | trip Open | Heather |
| 3 | [`topUp`](#3-topup) | write, payable | joined members | trip Open | Heather |
| 4 | [`addExpense`](#4-addexpense-equal-split) | write | joined members | trip Open **and** before `endTime` | Ronald |
| 5 | [`addExpenseCustom`](#5-addexpensecustom-custom-split) | write | joined members | trip Open **and** before `endTime` | Ronald |
| 6 | [`removeExpense`](#6-removeexpense) | write | the expense's payer | trip Open | Ronald |
| 7 | [`disputeExpense`](#7-disputeexpense) | write | people charged by that expense (not the payer) | trip Open | Ronald |
| 8 | [`voteToSettle`](#8-votetosettle) | write | joined members | trip Open | Heather |
| 9 | [`forceSettle`](#9-forcesettle) | write | joined members | after `endTime + DISPUTE_WINDOW` | Heather |
| 10 | [`withdraw`](#10-withdraw) | write | joined members | trip Settled | Heather |
| 11 | `constructor` | deploy | deployer | once | Michael |
| 12 | [`getBalance`](#12-getbalance) | view (free) | anyone | anytime | Ronald |
| 13 | [`getTrip`](#13-gettrip) | view (free) | anyone | anytime | Michael |
| 14 | [`getSettlementInfo`](#14-getsettlementinfo) | view (free) | anyone | anytime | Michael |
| 15 | [`getMembers`](#15-getmembers) | view (free) | anyone | anytime | Michael |
| 16 | [`getMemberInfo`](#16-getmemberinfo) | view (free) | anyone | anytime | Michael |
| 17 | [`getExpense`](#17-getexpense) | view (free) | anyone | anytime | Michael |

Rows 1–10 change state, row 11 is the one-time constructor, and rows 12–17 are free views. Auto-generated getters for public variables (`tripCount`, `DISPUTE_WINDOW`, `MAX_MEMBERS`, `MAX_TRIP_LENGTH`) also show up as blue buttons in Remix.

In Remix, **orange/red buttons** cost gas and **blue buttons** are free. HW2 showed the same thing.

---

## The life of a trip

```
 createTrip ──► joinTrip (each friend) ──► addExpense / addExpenseCustom (during the trip)
                    ▲                            │          ▲
                    │ topUp if a charge          │          │ removeExpense (payer)
                    │ would exceed your deposit  ▼          │ disputeExpense (majority voids)
                    └─────────────── InsufficientDeposit ───┘
                                                 │
            endTime ──► no new expenses ──► dispute window
                                                 │
            voteToSettle (majority)  ── or ──  forceSettle (after endTime + DISPUTE_WINDOW)
                                                 │
                                          trip Settled
                                                 │
                                 withdraw (each member pulls deposit + paid − share)
```

### The three numbers stored per member

| Field | Meaning | Changed by |
|---|---|---|
| `deposit` | ETH this member has locked in escrow | `createTrip`, `joinTrip`, `topUp` |
| `paid` | what they paid for the group (credits) | `+amount` when *they* log an expense, `−amount` if it's removed or voided |
| `share` | their share of all costs (debits) | `+share` when they're charged, `−share` if that expense is removed or voided |

Everything else follows from these:
- **balance** = `paid − share`. Positive means the group owes you; negative means you owe the group (Splitwise's number).
- **payout** = `deposit + paid − share`. This is what `withdraw()` sends you.
- **spendingRoom** = `deposit − share`. This is how much more can be charged to you before you must `topUp`.

**The one rule that makes it work:** `share ≤ deposit` for every member, always. `_charge` enforces it on every expense. Because of it, no payout can be negative, and the payouts add up to exactly the money in escrow (see `DESIGN_DECISIONS.md`, section 2).

---

## 1) Trip setup *(Heather)*

### 1. `createTrip`
```solidity
function createTrip(string name, address[] invitees, uint256 minDeposit, uint64 durationSeconds)
    external payable returns (uint256 tripId)
```
**What it does**
1. Checks that `durationSeconds` is between 1 second and 365 days, that the group fits in 64 members, and that `msg.value ≥ minDeposit`.
2. Creates trip number `tripCount + 1`.
3. Gives out seats: the organizer is seat 0 and the invitees are seats 1, 2, 3, … in the order given. Seat numbers matter because each one is a bit in the expense bitmasks.
4. The organizer **joins immediately**, and the ETH sent with the call becomes their deposit.
5. Sets `endTime = now + durationSeconds`. No new expenses can be logged after that.

**Inputs (Remix example)**
| Param | Example | Notes |
|---|---|---|
| `name` | `Spring Break Savannah` | stored on-chain so `getTrip` can show it |
| `invitees` | `["0xAb84…35cb2","0x4B20…C02db","0x7873…cabaB"]` | do **not** include yourself |
| `minDeposit` | `4000000000000000` | 0.004 ETH |
| `durationSeconds` | `86400` | 1 day. Use `60` to test the deadline path |
| VALUE | `4 Finney` | your own deposit, must be ≥ minDeposit |

**Returns:** the new `tripId`. The first trip is `1`.
**Emits:** `TripCreated(tripId, organizer, name, minDeposit, expensesCloseAt, members)`, then `MemberJoined(tripId, organizer, deposit)`.
**Fails with:** `InvalidDuration` · `TooManyMembers` · `DepositTooLow(sent, required)` · `ZeroAddress` · `AlreadyInvited(who)` (an address is listed twice, or the organizer listed themselves).
**Gas:** ≈ 375k for a 4-person trip.

> **Design note:** the member list is fixed when the trip is created. When you join, you can see exactly who is in the trip. Nobody can add a sock-puppet account later to swing a dispute or a vote. `DESIGN_DECISIONS.md` (section 3) explains why.

### 2. `joinTrip`
```solidity
function joinTrip(uint256 tripId) external payable
```
**What it does:** an invited address deposits at least `minDeposit` and becomes a **joined member**. Only joined members can log expenses, be charged, vote, or withdraw.
**Who/when:** invited addresses only, while the trip is Open.
**Emits:** `MemberJoined(tripId, member, deposit)`.
**Fails with:** `TripNotFound` · `TripNotOpen` · `NotInvited` · `AlreadyJoined` · `DepositTooLow(sent, required)`.
**Gas:** ≈ 60k.

### 3. `topUp`
```solidity
function topUp(uint256 tripId) external payable
```
**What it does:** adds `msg.value` to your deposit. You need this when an expense fails with `InsufficientDeposit(you, topUpNeeded)`. That error tells you exactly how much to add.
**Who/when:** joined members, while the trip is Open.
**Emits:** `DepositAdded(tripId, member, amount, newDeposit)`.
**Fails with:** `TripNotFound` · `TripNotOpen` · `NotAMember(you)` · `ZeroAmount`.
**Gas:** ≈ 34k.

---

## 2) Expense ledger *(Ronald)*

### 4. `addExpense` (equal split)
```solidity
function addExpense(uint256 tripId, uint256 amount, address[] participants, string memo)
    external returns (uint256 expenseId)
```
**What it does:** you paid `amount` for the group, and it is split **equally** among `participants`.
1. Checks that the trip is Open, that it's before `endTime`, and that you (the caller, `msg.sender`) have joined. **The payer is always the caller**, so you can only claim credit for money *you* spent.
2. `share = amount / participants.length`.
3. For each participant, `_charge` checks that they have joined, that they aren't listed twice, and that **their new total share stays ≤ their deposit**. Otherwise it reverts with `InsufficientDeposit(who, topUpNeeded)`.
4. Credits you `paid += share × count`.
5. Stores the expense in **2 storage slots**. The list of who shares the cost is kept as a 64-bit bitmask, not as an address array.
6. Bumps `ledgerVersion`, so any settle votes already cast stop counting.

Include yourself in `participants` if you're also sharing the cost, which is the usual case.

**Leftover rule:** if `amount` doesn't divide evenly, the remainder (always fewer wei than there are participants, a tiny fraction of a cent) is **not charged**. The recorded amount is `share × count`. Example: 10 wei split 3 ways records 9 wei, 3 each.

**Inputs (Remix example)**
| Param | Example |
|---|---|
| `tripId` | `1` |
| `amount` | `4000000000000000` (0.004 ETH) |
| `participants` | `["0x5B38…eddC4","0xAb84…35cb2","0x4B20…C02db","0x7873…cabaB"]` |
| `memo` | `Airbnb 2 nights` |

**Returns:** `expenseId`, numbered 1, 2, 3, … within each trip.
**Emits:** `ExpenseAdded(tripId, expenseId, payer, amount, participants, shares, memo)`. This is the public receipt, and the memo is only stored here.
**Fails with:** `TripNotOpen` · `ExpensesClosed` · `NotAMember(who)` · `NoParticipants` · `AmountTooSmall` · `DuplicateParticipant(who)` · **`InsufficientDeposit(who, topUpNeeded)`** · `AmountTooLarge` (only for amounts above about 79 billion ETH, so never in practice).
**Gas:** ≈ 140k for 4 people. The first expense in a trip costs ≈ 225k, because every member's running total goes from 0 to non-zero for the first time.

### 5. `addExpenseCustom` (custom split)
```solidity
function addExpenseCustom(uint256 tripId, address[] participants, uint256[] shares, string memo)
    external returns (uint256 expenseId)
```
**What it does:** the same as `addExpense`, except that each participant is charged **their own amount** (`shares[i]` for `participants[i]`). The expense total is the sum of the shares. Splitwise calls this "split by exact amounts" (for example, "I had the steak, you had a salad").
The shares are also saved in storage, so the expense can be reversed exactly later. That costs one extra storage slot per participant, which is why equal splits are cheaper.

**Inputs (Remix example)**
| Param | Example |
|---|---|
| `participants` | `["0xAb84…35cb2","0x4B20…C02db","0x7873…cabaB"]` |
| `shares` | `["1500000000000000","500000000000000","1000000000000000"]` (0.0015 / 0.0005 / 0.001 ETH) |
| `memo` | `Dinner at The Grey` |

Put quotes around big numbers inside arrays, so the browser doesn't round them.

**Fails with:** everything `addExpense` can fail with (except `AmountTooSmall`), plus `LengthMismatch` and `ZeroShare`.
**Gas:** ≈ 210k for 3 people.

### 6. `removeExpense`
```solidity
function removeExpense(uint256 tripId, uint256 expenseId) external
```
**What it does:** the **payer** takes back their own expense, for example a typo, a duplicate, or a refund from the store. Every participant's `share` drops by what they were charged, and the payer's `paid` drops by the amount. It also bumps `ledgerVersion`, which resets settle votes.
**Who/when:** only the payer, any time before settlement (including after `endTime`).
**Emits:** `ExpenseRemoved(tripId, expenseId, false)`.
**Fails with:** `TripNotOpen` · `ExpenseNotActive` (doesn't exist, or already removed/voided) · `NotPayer`.
**Gas:** ≈ 65k for a 2-person expense. The cost grows a little with each participant.

### 7. `disputeExpense`
```solidity
function disputeExpense(uint256 tripId, uint256 expenseId) external
```
**What it does:** someone who was **charged** by an expense objects to it. This is our answer to "what if someone logs a fake expense?"
- Each charged person can dispute once. The payer can't dispute their own expense.
- Once disputes reach a **strict majority of the people charged, not counting the payer**, the expense is **voided automatically**, and every charge and credit is reversed, the same way `removeExpense` reverses them.

| People charged (excluding payer) | Disputes needed |
|---|---|
| 1 | 1 |
| 2 | 2 |
| 3 | 2 |
| 4 | 3 |

**Who/when:** people charged by that expense, any time before settlement. This includes the dispute window after `endTime`.
**Emits:** `ExpenseDisputed(tripId, expenseId, member, disputes, disputesNeeded)`, and `ExpenseRemoved(tripId, expenseId, true)` when the expense is voided.
**Fails with:** `TripNotOpen` · `ExpenseNotActive` · `NotAMember` · `NotAParticipant` · `PayerCannotDispute` · `AlreadyDisputed`.
**Gas:** ≈ 43k for a dispute that doesn't void, ≈ 79k for the one that voids a 3-person expense.

### 12. `getBalance`
```solidity
function getBalance(uint256 tripId, address member) external view returns (int256)
```
**What it does:** returns `paid − share`, the Splitwise-style balance. **Positive** means the group owes them; **negative** means they owe the group. Their deposit already covers what they owe. The balances of all members always add up to **0**.
**Example:** after the Airbnb expense, Heather shows `3000000000000000` (+0.003) and Ronald shows `-1000000000000000` (−0.001).
**Fails with:** `TripNotFound`. It returns 0 for addresses that aren't in the trip.

---

## 3) Settlement *(Heather)*

### 8. `voteToSettle`
```solidity
function voteToSettle(uint256 tripId) external
```
**What it does:** votes to close the trip. When the votes reach `joinedCount / 2 + 1` (more than half, so 3 of 4), the trip becomes **Settled**: the ledger is frozen and withdrawals open.
**Vote reset (anti-ambush rule):** each vote counts only for the current `ledgerVersion`. If anyone adds, removes, or voids an expense, earlier votes stop counting and a new round starts. Nobody can slip in an expense right before casting the deciding vote. Members can vote again in the new round.
**Who/when:** joined members, while the trip is Open. You don't have to wait for `endTime`.
**Emits:** `SettleVoteCast(tripId, member, votes, votesNeeded)`, and `TripSettled(tripId, false)` on the deciding vote.
**Fails with:** `TripNotOpen` · `NotAMember` · `AlreadyVoted`.
**Gas:** ≈ 40k, or ≈ 44k for the deciding vote.

### 9. `forceSettle`
```solidity
function forceSettle(uint256 tripId) external
```
**What it does:** the fallback if a majority never votes. After `endTime + DISPUTE_WINDOW`, any member can close the trip, so one stubborn debtor can't keep everyone's money locked up. The dispute window gives people time to dispute an expense that was logged at the last minute.
**Who/when:** joined members, after `endTime + DISPUTE_WINDOW`. `getSettlementInfo` shows the exact time.
**Emits:** `TripSettled(tripId, true)`.
**Fails with:** `TripNotOpen` · `NotAMember` · `TooEarly(allowedAt)`. The error reports the unix time when it becomes allowed.
**Gas:** ≈ 32k.

### 10. `withdraw`
```solidity
function withdraw(uint256 tripId) external
```
**What it does:** after settlement, sends you `deposit + paid − share`.
- It uses **pull payments**: each member withdraws their own money. The contract never loops over the group sending ETH, so one broken recipient can't block anyone else.
- It follows **checks-effects-interactions**: `withdrawn = true` is set *before* the ETH is sent, so a malicious contract can't re-enter and withdraw twice.

**Who/when:** joined members, after the trip is Settled, once each.
**Emits:** `Withdrawn(tripId, member, amount)`.
**Fails with:** `TripNotSettled` · `NotAMember` · `AlreadyWithdrawn` · `NothingToWithdraw` (your payout is 0, because your whole deposit covered your share) · `TransferFailed` (your address can't receive ETH; nobody else is affected).
**Gas:** ≈ 46k.

### 11. `constructor`
```solidity
constructor(uint64 disputeWindowSeconds)
```
Sets `DISPUTE_WINDOW` once and permanently (`immutable`). Use **`120`** (2 minutes) for the class demo and `172800` (2 days) for real use. A single deployment serves **every** trip. Nobody deploys a contract per trip, and there is **no owner or admin**: no one, including us, can move anyone's funds.

---

## 4) Read-only views (free; used in the demo)

### 13. `getTrip`
Returns `(name, organizer, minDeposit, memberCount, joinedCount, expenseCount, pot, settled)`.
`pot` is the ETH still in escrow for this trip, meaning the sum of payouts not yet withdrawn.
After A4 in the test plan: `("Spring Break Savannah", 0x5B38…, 4000000000000000, 4, 4, 0, 16000000000000000, false)`.

### 14. `getSettlementInfo`
Returns `(settled, votes, votesNeeded, expensesCloseAt, forceSettleAllowedAt)`. `votes` counts only the current round, so it drops to 0 after any ledger change. The two times are unix timestamps.

### 15. `getMembers`
Returns everyone invited, in seat order (seat 0 = organizer).

### 16. `getMemberInfo`
Returns `(joined, deposit, paid, share, balance, payout, spendingRoom, votedThisRound, withdrawn)` for one member. This is the best single call for the demo.

### 17. `getExpense`
Returns `(payer, amount, active, isCustom, disputes, disputesNeeded, participants[], shares[])`. It rebuilds the participant list from the bitmask, in seat order. Fails with `ExpenseNotActive` if the id was never used. Removed or voided expenses can still be looked up and show `active = false`.

---

## Errors (what each one means, and what to do)

| Error | Meaning | Fix |
|---|---|---|
| `TripNotFound` | no trip with that id | check `tripCount` |
| `TripNotOpen` | trip is already settled | nothing to do; withdraw instead |
| `TripNotSettled` | can't withdraw yet | vote to settle, or wait for `forceSettle` |
| `InvalidDuration` | duration is 0 or more than 365 days | use e.g. `86400` |
| `TooManyMembers` | more than 64 people | split into two trips |
| `ZeroAddress` | `0x000…0` in the invite list | remove it |
| `AlreadyInvited(who)` | address listed twice, or organizer listed themselves | remove the duplicate |
| `NotInvited` | you're not on this trip's list | ask the organizer to make a new trip |
| `AlreadyJoined` | you already deposited | use `topUp` to add more |
| `NotAMember(who)` | `who` hasn't joined (deposited) | they need to `joinTrip` first |
| `DepositTooLow(sent, required)` | VALUE below `minDeposit` | send at least `required` |
| `ZeroAmount` | `topUp` with VALUE 0 | set VALUE |
| `ExpensesClosed` | past the trip's `endTime` | settle the trip |
| `NoParticipants` | empty participants list | add people |
| `LengthMismatch` | `participants` and `shares` have different lengths | match them up |
| `ZeroShare` | a custom share of 0 | leave that person out instead |
| `AmountTooSmall` | equal split would charge everyone 0 wei | larger amount |
| `DuplicateParticipant(who)` | someone listed twice | remove the duplicate |
| **`InsufficientDeposit(who, topUpNeeded)`** | this charge would push `who` past their deposit | **`who` calls `topUp` with ≥ `topUpNeeded`, then retry** |
| `ExpenseNotActive` | wrong id, or already removed/voided | check `getExpense` |
| `NotPayer` | only the payer can remove an expense | dispute it instead |
| `NotAParticipant` | you weren't charged by that expense | only people charged can dispute |
| `PayerCannotDispute` | you can't dispute your own expense | use `removeExpense` |
| `AlreadyDisputed` / `AlreadyVoted` | you already did this | wait for others |
| `TooEarly(allowedAt)` | `forceSettle` before `endTime + DISPUTE_WINDOW` | wait until `allowedAt` |
| `AlreadyWithdrawn` / `NothingToWithdraw` | already paid out, or payout is 0 | nothing to do |
| `TransferFailed` | your address rejected the ETH | withdraw from a normal wallet |

## Events (the public receipt trail)

| Event | When |
|---|---|
| `TripCreated(tripId, organizer, name, minDeposit, expensesCloseAt, members[])` | trip created |
| `MemberJoined(tripId, member, deposit)` | organizer at creation, then each join |
| `DepositAdded(tripId, member, amount, newDeposit)` | `topUp` |
| `ExpenseAdded(tripId, expenseId, payer, amount, participants[], shares[], memo)` | both add functions |
| `ExpenseDisputed(tripId, expenseId, member, disputes, disputesNeeded)` | each dispute |
| `ExpenseRemoved(tripId, expenseId, byDispute)` | payer removed it (`false`) or the majority voided it (`true`) |
| `SettleVoteCast(tripId, member, votes, votesNeeded)` | each vote |
| `TripSettled(tripId, byDeadline)` | vote passed (`false`) or forced after the deadline (`true`) |
| `Withdrawn(tripId, member, amount)` | each payout |

`indexed` fields such as `tripId` can be searched on Etherscan, so anyone can rebuild a trip's full history from the logs.

---

## Internal helpers (not callable from outside; listed so you can explain the code)

| Helper | Job |
|---|---|
| `_charge` | **The core rule.** Adds a share to one member only if `share ≤ deposit` still holds, and returns the updated bitmask |
| `_addEqualExpense` / `_addCustomExpense` | bodies of the two add functions (split out to avoid Solidity's "stack too deep" limit) |
| `_chargeCustom` | charges custom shares and saves them for exact reversal |
| `_recordExpense` | credits the payer, writes the 2-slot expense record, bumps `ledgerVersion` |
| `_reverseExpense` | walks the bitmask and undoes every charge and the payer's credit (used by remove and dispute) |
| `_disputesNeeded` | strict majority of the people charged, excluding the payer |
| `_settle` | flips the trip to Settled and emits `TripSettled` |
| `_potOf` / `_listParticipants` | loops used only by the free view functions |
| `_trip` / `_openTrip` / `_joinedMember` / `_activeExpense` | shared checks that load a storage record or revert with a clear error |
