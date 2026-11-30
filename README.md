# 🔒 SplitLock
### Splitwise that actually collects. *Split it. Lock it. Settle it.*

**MGT 4074 Final Project (Smart Contract option), Fall 2026: ROUGH DRAFT**
Team: Ronald Zhang · Cole Parker · Heather Partridge · Michael Bell (Section A)

---

## The problem (the failure of traditional finance we address)
On group trips, one person fronts the Airbnb, the car, and the dinner, then spends weeks chasing everyone for their share. Apps like Splitwise **track** who owes what, and Venmo or Zelle **move** money, but **nothing makes anyone pay**. In Zelle's 2026 survey, 76% of Gen Z who covered a group expense were never fully repaid, and 47% went into debt covering group costs. (Details and sources are in [`docs/RESEARCH.md`](docs/RESEARCH.md).)

## The fix
SplitLock is one Solidity contract on Ethereum (Sepolia testnet) that turns a group's IOUs into **guaranteed settlement**:

1. **Lock:** each friend joins a trip by depositing ETH into the contract (rule of thumb: budget ÷ people + 20%; unused money comes back).
2. **Log:** whoever pays for something logs it, split equally or by exact amounts. For big purchases: **log first, buy second**, so the payer knows everyone is covered before spending anything.
3. **Guarantee:** no one can ever be charged more than they deposited. If a charge would go over, the contract blocks it until that person tops up. Someone who refuses doesn't owe anything; they just can't be added to new expenses.
4. **Dispute:** fake expense? If most of the people charged dispute it, it's cancelled automatically.
5. **Settle:** a majority vote closes the trip, or anyone can close it after the deadline.
6. **Withdraw:** everyone pulls out `deposit + what they paid − their share`. The payouts always add up to exactly what went in.

No owner, no admin, no subscription, no daily expense cap.

---

## Folder map: what each file is for

```
SplitLock/
├── README.md                    ← you are here: overview + how everything fits together
├── contracts/
│   └── SplitLock.sol            ← THE smart contract (upload this to Remix). Heavily commented.
├── docs/
│   ├── FUNCTIONS.md             ← every function: what it does, who can call it, inputs, errors, events, gas
│   ├── DESIGN_DECISIONS.md      ← why it works this way (settlement method, deposits, disputes, trade-offs)
│   ├── GAS_NOTES.md             ← measured gas for every call + the gas-saving techniques we used
│   ├── RESEARCH.md              ← problem evidence, Splitwise/Venmo/Zelle limits, prior art, regulation, sources
│   └── PRESENTATION_AND_QA.md   ← 6-minute talk outline, likely Q&A with answers, who owns what
├── demo/
│   ├── REMIX_GUIDE.md           ← compile + deploy (Remix VM → Sepolia with MetaMask), like HW2
│   └── DEMO_SCRIPT.md           ← < 3-minute recorded demo storyboard with exact inputs and numbers
└── tests/
    └── TEST_PLAN.md             ← click-by-click Remix test script with expected results (all verified)
```

---

## All functions at a glance
Full details are in [`docs/FUNCTIONS.md`](docs/FUNCTIONS.md). The rubric requires at least 2N = 8 interoperable functions; we have **10 that change state + 6 free views**.

| Function | What it does | Owner |
|---|---|---|
| `createTrip(name, invitees[], minDeposit, durationSeconds)` 💰 | start a trip; the organizer joins with their deposit | Heather |
| `joinTrip(tripId)` 💰 | invited friend deposits ≥ minDeposit and joins | Heather |
| `topUp(tripId)` 💰 | add to your deposit so more can be charged to you | Heather |
| `addExpense(tripId, amount, participants[], memo)` | log something you paid, split **equally** | Ronald |
| `addExpenseCustom(tripId, participants[], shares[], memo)` | log something you paid, split by **exact amounts** | Ronald |
| `removeExpense(tripId, expenseId)` | payer takes back their own expense | Ronald |
| `disputeExpense(tripId, expenseId)` | object to a charge; a majority voids the expense | Ronald |
| `voteToSettle(tripId)` | majority vote closes the trip (votes reset if the ledger changes) | Heather |
| `forceSettle(tripId)` | anyone closes the trip after deadline + dispute window | Heather |
| `withdraw(tripId)` | collect your payout after settlement (pull payment) | Heather |
| `getBalance(tripId, member)` 👁 | Splitwise balance: paid − share (+ = owed, − = owes) | Ronald |
| `getTrip` · `getSettlementInfo` · `getMembers` · `getMemberInfo` · `getExpense` 👁 | read-only views for the demo | Michael |

💰 = payable (send ETH in Remix's VALUE box) · 👁 = free view (blue button)

---

## Quick start (Remix)
1. https://remix.ethereum.org → upload `contracts/SplitLock.sol`.
2. Compile with **0.8.20 or newer**. Enable the optimizer (200 runs) for Sepolia.
3. Deploy with constructor argument **`120`** (a 2-minute dispute window for the demo).
4. Run [`tests/TEST_PLAN.md`](tests/TEST_PLAN.md) in **Remix VM**, then deploy to **Sepolia** with [`demo/REMIX_GUIDE.md`](demo/REMIX_GUIDE.md).
5. Record the demo with [`demo/DEMO_SCRIPT.md`](demo/DEMO_SCRIPT.md).

All amounts are in **wei** (0.001 ETH = `1000000000000000`). In Remix's VALUE box you can type `4` and choose **Finney** for 0.004 ETH.

---

## Status of this draft

| | |
|---|---|
| ✅ Compiles | Solidity 0.8.20 → 0.8.39, **no warnings**; 17.5 KB unoptimized / 11.1 KB optimized (limit 24 KB) |
| ✅ Tested | 83 automated checks covering every function and every error, following the exact steps in `TEST_PLAN.md`, with the optimizer off and on |
| ✅ Money math | in every test trip the payouts summed exactly to the deposits, and the contract ended with a 0 balance |
| ⚠️ Not audited | class project on testnet only, so not for real funds |
| ⚠️ ETH-denominated | production should use a stablecoin (USDC) on a layer-2. See `DESIGN_DECISIONS.md` §8 |

### To-do before the final submission (Wed 12/16, 5:30 PM)
- [ ] Team reads `DESIGN_DECISIONS.md` and agrees on the settlement method (majority vote + deadline fallback), which was the open question in our proposal
- [ ] Michael: run `TEST_PLAN.md` in Remix VM, deploy to Sepolia, fill in the deployment record in `REMIX_GUIDE.md`
- [ ] Record the < 3-minute demo on Sepolia
- [ ] Cole: slides + logo; double-check the stats in `RESEARCH.md` before they go on a slide
- [ ] Everyone: practice the Q&A in `PRESENTATION_AND_QA.md`
- [ ] Final Canvas upload: this folder + slides + demo video. The code must match what we present.

## How it maps to the rubric
| Rubric | Where we address it |
|---|---|
| Concept: pressing need (10) | `RESEARCH.md` §1 |
| Concept: blockchain strengths (10) | `RESEARCH.md` §2, escrow with no owner, public event receipts |
| Concept: sound economics (10) | `RESEARCH.md` §3, `DESIGN_DECISIONS.md` §2 (payouts always balance) |
| Execution: runs smoothly (15) | `TEST_PLAN.md` (verified), `REMIX_GUIDE.md` |
| Execution: code does what it says (15) | commented contract + `FUNCTIONS.md` |
| Execution: low gas (10) | `GAS_NOTES.md` (2-slot expenses, events for text, one deployment) |
| Marketing (10) | name, tagline, logo idea in `PRESENTATION_AND_QA.md` |
| Q&A (10) | `PRESENTATION_AND_QA.md` |
| File submission (10) | this folder = what we present |
