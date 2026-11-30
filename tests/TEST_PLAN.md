# SplitLock: Remix Test Plan

*Owner: Michael (testing and deployment).*

This is a click-by-click script for testing the contract in **Remix VM** (the free, built-in test blockchain: instant, and every account starts with 100 ETH). Run it top to bottom; each step depends on the ones before it.

> ✅ **Already verified:** every expected result on this page is checked by the automated tests in [`SplitLock.test.js`](SplitLock.test.js), which follow these exact steps (Parts A–D) plus extra edge cases and a 30-trip random test. They pass with Remix's default compiler (Solidity **0.8.34**, EVM `osaka`), optimizer both off and on, and the contract compiles with **no warnings**. To rerun them: `npm install` once, then `npm test` and `npm run test:no-optimizer`. If Remix shows something different, check that you're on the right account and that the inputs match exactly.

---

## 0. Setup

1. Upload `contracts/SplitLock.sol` to Remix (File Explorer → upload, same as HW2).
2. **Solidity Compiler** tab: leave Remix's default compiler (`0.8.34`, EVM `osaka`) → **Compile SplitLock.sol** → green check. (The optimizer doesn't change any result on this page; turn it on before deploying to Sepolia.)
3. **Deploy & Run** tab: Environment = **Remix VM**. Next to **Deploy**, enter `120` (`disputeWindowSeconds`) → **Deploy**.
4. Expand the deployed contract. Click the small ▾ arrow next to a function to get one input box per parameter.

### Who is who (Remix VM default accounts, picked in the ACCOUNT dropdown)
| Role | Remix account | Address |
|---|---|---|
| **Heather** (organizer) | Account 1 | `0x5B38Da6a701c568545dCfcB03FcB875f56beddC4` |
| **Ronald** | Account 2 | `0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2` |
| **Cole** | Account 3 | `0x4B20993Bc481177ec7E8f571ceCaE8A9e22C02db` |
| **Michael** | Account 4 | `0x78731D3Ca6b7E34aC0F824c42a7cC18A495cabaB` |
| **Eve** (outsider) | Account 5 | `0x617F2E2fD72FD9D5503197092aC168c91465E7f2` |

*If your Remix shows different addresses, copy them from the ACCOUNT dropdown (copy icon) and use those everywhere below.*

### Copy-paste values
```
INVITEES   ["0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2","0x4B20993Bc481177ec7E8f571ceCaE8A9e22C02db","0x78731D3Ca6b7E34aC0F824c42a7cC18A495cabaB"]
ALL4       ["0x5B38Da6a701c568545dCfcB03FcB875f56beddC4","0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2","0x4B20993Bc481177ec7E8f571ceCaE8A9e22C02db","0x78731D3Ca6b7E34aC0F824c42a7cC18A495cabaB"]
DINNER     ["0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2","0x4B20993Bc481177ec7E8f571ceCaE8A9e22C02db","0x78731D3Ca6b7E34aC0F824c42a7cC18A495cabaB"]
DINNER_$   ["1500000000000000","500000000000000","1000000000000000"]
CONCERT    ["0x5B38Da6a701c568545dCfcB03FcB875f56beddC4","0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2","0x78731D3Ca6b7E34aC0F824c42a7cC18A495cabaB"]
PARKING    ["0x5B38Da6a701c568545dCfcB03FcB875f56beddC4","0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2"]
```

### Amounts cheat sheet
| ETH | wei (type this into function inputs) | Remix VALUE box |
|---|---|---|
| 0.0004 | `400000000000000` | — |
| 0.001 | `1000000000000000` | `1` Finney |
| 0.002 | `2000000000000000` | `2` Finney |
| 0.003 | `3000000000000000` | `3` Finney |
| 0.004 | `4000000000000000` | `4` Finney |
| 0.0045 | `4500000000000000` | — |
| 0.005 | `5000000000000000` | `5` Finney |
| 0.006 | `6000000000000000` | — |
| 0.008 | `8000000000000000` | — |
| 0.01 (budget) | `10000000000000000` | — |

(No Finney option in your Remix? Type the full wei number and pick **Wei**.) **Reset VALUE to 0 after payable calls**, or your next non-payable call will fail.

**Where the VALUE box is:** depending on your Remix version, it's either in the **Deploy** tab (above the Deploy button) **or** at the bottom of the contract card in **Deployed Contracts** (under "Low level interaction"). In newer versions, the Deploy-tab box only applies to deploying. If the terminal shows `value: 0 wei` after a deposit, you used the wrong box: set it in the other place and send again.

**Reading results:** a ✅ step should show a green check in the terminal. A ❌ step should show *"Error provided by the contract: <ErrorName>"* followed by its parameters. Expand a transaction in the terminal to see its **logs** (events).

---

## Part A: The demo trip ("Spring Break Savannah")

| # | Account | Call | Inputs | VALUE | Expected |
|---|---|---|---|---|---|
| A1 | Heather | `createTrip` | `Spring Break Savannah`, INVITEES, `10000000000000000` (budget 0.01 ETH), `86400` | 4 Finney | ✅ log `TripCreated` with tripId `1`, estimatedBudget `10000000000000000`, minDeposit **`3000000000000000`** (0.01 ÷ 4 × 1.2). `getMembers(1)` → Heather, Ronald, Cole, Michael |
| A2 | Eve | `joinTrip` | `1` | 4 Finney | ❌ `NotInvited` |
| A3 | Cole | `joinTrip` | `1` | 1 Finney | ❌ `DepositTooLow` sent `1000000000000000`, required `3000000000000000` |
| A4 | Ronald, then Cole, then Michael | `joinTrip` | `1` | 4 Finney each | ✅ ×3 (more than the minimum is fine). `getTrip(1)` → `Spring Break Savannah`, Heather, `3000000000000000`, `4`, `4`, `0`, pot `16000000000000000`, `false` |
| A5 | Heather | `addExpense` | `1`, `4000000000000000`, ALL4, `Airbnb 2 nights` | 0 | ✅ expenseId 1. `getBalance(1, Heather)` → `3000000000000000`, `getBalance(1, Ronald)` → `-1000000000000000` |
| A6 | Ronald | `addExpenseCustom` | `1`, DINNER, DINNER_$, `Dinner at The Grey` | 0 | ✅ expenseId 2. `getExpense(1,2)` → payer Ronald, `3000000000000000`, active `true`, isCustom `true`, disputes `0`, disputesNeeded `2`, [Ronald, Cole, Michael], [1.5e15, 5e14, 1e15]. `getBalance(1, Ronald)` → `500000000000000` |
| A7 | Cole | `addExpense` | `1`, `4500000000000000`, CONCERT, `Concert tickets` | 0 | ✅ expenseId 3 (**the fake one**). `getBalance(1, Cole)` → `3000000000000000`. `getMemberInfo(1, Ronald)` → deposit `4000000000000000`, share `4000000000000000`, spendingRoom `0`, frozen `false` |
| A8 | Heather | `disputeExpense` | `1`, `3` | 0 | ✅ log `ExpenseDisputed` disputes `1`, disputesNeeded `2`. Heather again → ❌ `AlreadyDisputed`. Cole → ❌ `NotAParticipant` |
| A9 | Michael | `disputeExpense` | `1`, `3` | 0 | ✅ logs `ExpenseDisputed` (2 of 2) **and** `ExpenseRemoved` byDispute `true`. `getExpense(1,3)` → active `false`. `getBalance(1, Cole)` → `-1500000000000000` |
| A10 | Heather | `addExpense` | `1`, `8000000000000000`, ALL4, `Rental car` | 0 | ❌ **`InsufficientDeposit`** who = Ronald, topUpNeeded `500000000000000` |
| A11 | Ronald | `topUp` | `1` | 1 Finney | ✅ log `DepositAdded` newDeposit `5000000000000000` |
| A12 | Heather | `addExpense` | `1`, `8000000000000000`, ALL4, `Rental car` | 0 | ✅ expenseId 4. `getMemberInfo(1, Michael)` → share `4000000000000000`, spendingRoom `0` |
| A13 | Heather | `withdraw` → `forceSettle` → `voteToSettle` | `1` | 0 | `withdraw` ❌ `TripNotSettled`, `forceSettle` ❌ `TooEarly`, `voteToSettle` ✅. `getSettlementInfo(1)` → `false`, votes `1`, votesNeeded `3`. Vote again → ❌ `AlreadyVoted` |
| A14 | Heather | `addExpense` | `1`, `400000000000000`, PARKING, `Parking` | 0 | ✅ expenseId 5. `getSettlementInfo(1)` votes → **`0`** (the ledger changed, so the vote reset). Cole `removeExpense(1,5)` → ❌ `NotPayer`. Heather `removeExpense(1,5)` → ✅ `ExpenseRemoved` byDispute `false`. `getBalance(1, Heather)` → `9000000000000000` |
| A15 | Heather, Ronald, Cole | `voteToSettle` | `1` | 0 | ✅ ×3. The 3rd vote logs `TripSettled` byDeadline `false`. `getTrip(1)` settled → `true` |
| A16 | Heather | `addExpense` | `1`, `1000000000000000`, `["0x5B38Da6a701c568545dCfcB03FcB875f56beddC4"]`, `late` | 0 | ❌ `TripNotOpen` (Michael's `voteToSettle(1)` → ❌ `TripNotOpen` too) |
| A17 | anyone | `getMemberInfo` | `1`, each member | — | payout / balance: **Heather `13000000000000000` / `9000000000000000`**, **Ronald `3500000000000000` / `-1500000000000000`**, **Cole `500000000000000` / `-3500000000000000`**, **Michael `0` / `-4000000000000000`**. `getTrip(1)` pot → `17000000000000000` (= deposits 4 + 5 + 4 + 4 milliETH) |
| A18 | Heather, Ronald, Cole | `withdraw` | `1` | 0 | ✅ logs `Withdrawn` amount `13000000000000000` / `3500000000000000` / `500000000000000`. Michael → ❌ `NothingToWithdraw`. Heather again → ❌ `AlreadyWithdrawn`. `getTrip(1)` pot → `0`; contract balance 0 ETH |

**What Part A proves**
- Equal and custom splits both work (A5, A6).
- A fake expense gets voided by majority dispute (A7–A9).
- **Nobody can be charged past their deposit** (A10), and topping up fixes it (A11–A12).
- Votes reset when the ledger changes (A14), and majority settlement works (A15).
- Payouts add up to exactly the deposits, and the contract ends empty (A17–A18).

---

## Part B: Deadline path (needs about 3 minutes of real waiting)

Remix VM uses the real clock, so you actually have to wait.

| # | Account | Call | Inputs | VALUE | Expected |
|---|---|---|---|---|---|
| B1 | Heather | `createTrip` | `Quick test`, `["0xAb8483F64d9C6d1EcF9b849Ae677dD3315835cb2"]`, `1000000000000000`, `60` | 1 Finney | ✅ tripId 2, minDeposit `600000000000000` (0.001 ÷ 2 × 1.2). Then Ronald `joinTrip(2)` with 1 Finney ✅, then Heather `addExpense(2, 2000000000000000, PARKING, Gas money)` ✅. `getMemberInfo(2, Ronald)` payout → `0` |
| B2 | Heather | `addExpense` | `2`, `1000`, `["0x5B38Da6a701c568545dCfcB03FcB875f56beddC4"]`, `late` | 0 | **wait 60+ s first** → ❌ `ExpensesClosed`. `voteRaiseMinDeposit(2, 2000000000000000)` → ❌ `ExpensesClosed` too |
| B3 | Ronald | `forceSettle` | `2` | 0 | ❌ `TooEarly` (the parameter is the unix time when it opens) |
| B4 | Ronald | `disputeExpense` | `2`, `1` | 0 | ✅ disputes still work after endTime. 1 of 1 needed → `ExpenseRemoved` byDispute `true` |
| B5 | Eve, then Ronald | `forceSettle` | `2` | 0 | **wait until `getSettlementInfo(2)` forceSettleAllowedAt has passed (about 2 more minutes)** → Eve ❌ `NotAMember`, Ronald ✅ `TripSettled` byDeadline `true` |
| B6 | Heather, Ronald | `withdraw` | `2` | 0 | ✅ each gets `1000000000000000` back |

---

## Part C: Guard rails (each one should fail with the named error)

First create trip 3: Heather `createTrip("Guards", ["<Ronald>","<Cole>"], 2500, 3600)` with **VALUE 1000 Wei** (budget 2500 wei ÷ 3 × 1.2 = minDeposit 1000 wei), then Ronald `joinTrip(3)` with **1000 Wei**. Cole has **not** joined yet.

| # | Account | Call → inputs | Expected |
|---|---|---|---|
| C1 | Heather | `createTrip("x", ["<Ronald>"], 1, 0)` | ❌ `InvalidDuration` |
| C2 | Heather | `createTrip("x", ["<Ronald>"], 1, 31536001)` | ❌ `InvalidDuration` (over 365 days) |
| C3 | Heather | `createTrip("x", ["<Ronald>","<Ronald>"], 1, 60)` | ❌ `AlreadyInvited(Ronald)` |
| C4 | Heather | `createTrip("x", ["<Heather>"], 1, 60)` | ❌ `AlreadyInvited(Heather)` (the organizer is added automatically) |
| C5 | Heather | `createTrip("x", ["0x0000000000000000000000000000000000000000"], 1, 60)` | ❌ `ZeroAddress` |
| C6 | Heather | `createTrip` with 64 invitees | ❌ `TooManyMembers` *(automated only; too tedious to type)* |
| C6b | Heather | `createTrip("x", ["<Ronald>"], 0, 60)` / same with budget `1` and VALUE 0 | ❌ `ZeroAmount` (no budget) / `DepositTooLow(0, 1)` (1 wei ÷ 2 × 1.2 rounds **up** to 1) |
| C6c | anyone | `minDepositFor(10000000000000000, 4)` / `minDepositFor(11, 3)` / `minDepositFor(100, 0)` | `3000000000000000` / `5` (4.4 rounded up) / ❌ `NoParticipants` |
| C7 | anyone | `joinTrip(99)` | ❌ `TripNotFound` |
| C8 | Ronald | `joinTrip(3)` with 1000 Wei again | ❌ `AlreadyJoined` |
| C9 | Heather | `addExpense(3, 100, ["<Heather>","<Cole>"], "x")` | ❌ `NotAMember(Cole)` (invited but hasn't deposited) |
| C10 | Eve | `addExpense(3, 100, ["<Heather>"], "x")` | ❌ `NotAMember(Eve)` |
| C11 | Heather | `addExpense(3, 100, [], "x")` / `[H,R,H]` / amount `1` with `[H,R]` | ❌ `NoParticipants` / `DuplicateParticipant(Heather)` / `AmountTooSmall` |
| C12 | Heather | `addExpenseCustom(3, [H,R], ["10"], "x")` / `[H,R], ["10","0"]` | ❌ `LengthMismatch` / `ZeroShare` |
| C13 | Ronald / Heather | `topUp(3)` with VALUE 0 / `disputeExpense(3, 7)` / `getExpense(3, 7)` | ❌ `ZeroAmount` / `ExpenseNotActive` / `ExpenseNotActive` |
| C14 | Heather | `addExpense(3, 10, [H,R], "payer included")` ✅ then `disputeExpense(3, 1)` | ❌ `PayerCannotDispute`. Then Cole `joinTrip(3)` with 1000 Wei ✅, Heather `addExpense(3, 10, [H,R,C], "dust 3-way")` ✅, and `getExpense(3, 2)` → amount `9`, shares `[3,3,3]` (the 1 leftover wei isn't charged) |

---

## Part D: Top-up vote and frozen members

The trip runs over budget, so the group raises the minimum deposit. Cole refuses to top up and gets frozen out of new expenses, but nothing is taken from him. In Remix VM, this is **trip 4** if you ran Parts A–C first.

| # | Account | Call | Inputs | VALUE | Expected |
|---|---|---|---|---|---|
| D1 | Heather | `createTrip` | `Top-up vote`, INVITEES, `10000000000000000`, `86400` | 3 Finney | ✅ tripId 4, minDeposit `3000000000000000`. Then Ronald and Cole `joinTrip(4)` with 3 Finney each ✅. **Michael waits.** |
| D2 | Heather | `addExpense` | `4`, `3000000000000000`, `["<Heather>","<Ronald>","<Cole>"]`, `Groceries` | 0 | ✅ each is charged `1000000000000000` |
| D3 | Cole / Eve | `voteRaiseMinDeposit` | `4`, `2000000000000000` / `4`, `5000000000000000` | 0 | Cole ❌ `MinDepositNotHigher(3000000000000000)` (the minimum can only go up). Eve ❌ `NotAMember(Eve)` |
| D4 | Heather | `voteRaiseMinDeposit` | `4`, `6000000000000000` | 0 | ✅ log `MinDepositVoteCast` supporters `1`, supportersNeeded `2` (3 joined). **No** `MinDepositRaised` yet |
| D5 | Ronald | `voteRaiseMinDeposit` | `4`, `5000000000000000` | 0 | ✅ `MinDepositVoteCast` supporters `2` of `2` **and** `MinDepositRaised` old `3000000000000000`, new `5000000000000000`. Heather's 0.006 vote counts as agreeing to 0.005. `getTrip(4)` minDeposit → `5000000000000000` |
| D6 | anyone | `getMemberInfo` | `4`, Heather / Ronald / Cole | — | frozen → `true` for all three (each deposited 0.003, below the new 0.005) |
| D7 | Michael | `joinTrip` | `4` | 3 Finney, then 5 Finney | ❌ `DepositTooLow(3000000000000000, 5000000000000000)`, then ✅. `getMemberInfo(4, Michael)` frozen → `false` |
| D8 | Heather, then Ronald | `topUp` | `4` | 2 Finney each | ✅ both now frozen `false`. **Cole refuses.** |
| D9 | Heather | `addExpense` | `4`, `4000000000000000`, ALL4, `Boat tour` | 0 | ❌ **`MemberFrozen`** who = Cole, topUpNeeded `2000000000000000`, even though Cole's spendingRoom is still `2000000000000000` |
| D10 | Heather | `addExpense` | `4`, `3000000000000000`, `["<Heather>","<Ronald>","<Michael>"]`, `Boat tour` | 0 | ✅ booked for the three who are covered (*log first, buy second*) |
| D11 | Cole, then Heather | `topUp` 1 Finney, then `addExpense(4, 1000000000000000, ["<Heather>","<Cole>"], "Snacks")` | | | Cole's top-up ✅ but he's still frozen (0.004 < 0.005) → ❌ `MemberFrozen` Cole, topUpNeeded `1000000000000000` |
| D12 | Heather, Ronald, Cole | `voteToSettle` | `4` | 0 | ✅ ×3, settles on the 3rd vote (frozen Cole can still vote) |
| D13 | anyone | `getMemberInfo` | `4`, each member | — | payout → Heather `9000000000000000`, Ronald `3000000000000000`, Cole `3000000000000000`, Michael `4000000000000000`. `getTrip(4)` pot → `19000000000000000` (= deposits 5 + 5 + 4 + 5 milliETH). Cole loses nothing: his 0.004 deposit minus his 0.001 groceries share |

**What Part D proves**
- The group, not one person, can raise the minimum, and a higher vote counts toward a smaller raise (D4–D5).
- Anyone below the new minimum is frozen out of new expenses, even with room left (D9, D11), and late joiners need the new amount (D7).
- Topping up unfreezes immediately (D8); refusing creates no debt, and the refuser still settles and gets back everything they're owed (D12–D13).

---

## Sign-off checklist (for the final submission)
- [ ] Part A all rows match (Remix VM)
- [ ] Part B all rows match
- [ ] Part C all rows match
- [ ] Part D all rows match
- [ ] Deployed to Sepolia; address recorded in `demo/REMIX_GUIDE.md`
- [ ] Demo recorded on Sepolia following `demo/DEMO_SCRIPT.md` (under 3 minutes)
- [ ] Code in Canvas submission = code shown in the presentation (rubric: file submission)
