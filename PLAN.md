# SplitLock: Plan, Testing & Status

How to run, test and deploy is in [`README.md`](README.md); the problem and the fix are in [`MASTER_QA.md`](MASTER_QA.md). This file holds the file map, function list, testing/deploy steps, status, to-dos, and rubric mapping.

## Folder map: what each file is for

```
SplitLock/
├── README.md                    ← how to run, test and deploy (submitted)
├── PLAN.md                      ← you are here: file map, functions, testing, status, to-dos, rubric
├── MASTER_QA.md                 ← every likely question with a short answer, in one place (start here for Q&A prep)
├── contracts/
│   ├── SplitLock.sol            ← THE smart contract (upload this to Remix). Each function has a short doc comment.
│   └── test/RejectingMember.sol ← test-only helper (a wallet that refuses ETH); don't upload
├── docs/
│   ├── FUNCTIONS.md             ← every function: what it does, who can call it, inputs, errors, events, gas
│   ├── DESIGN_DECISIONS.md      ← why it works this way (settlement method, deposits, disputes, trade-offs)
│   ├── GAS_NOTES.md             ← measured gas for every call + the gas-saving techniques we used
│   ├── RESEARCH.md              ← problem evidence, Splitwise/Venmo/Zelle limits, prior art, regulation, sources
│   └── PRESENTATION_AND_QA.md   ← 6-minute talk outline, likely Q&A with answers, who owns what
├── demo/
│   ├── REMIX_GUIDE.md           ← compile + deploy (Remix VM → Sepolia with MetaMask), like HW2
│   └── DEMO_SCRIPT.md           ← < 3-minute recorded demo storyboard with exact inputs and numbers
├── tests/
│   ├── TEST_PLAN.md             ← click-by-click Remix test script with expected results (Parts A–D)
│   └── SplitLock.test.js        ← the same steps as automated tests (npm test)
├── scripts/
│   └── measure-gas.js           ← reproduces the gas table in GAS_NOTES.md
└── package.json, hardhat.config.js  ← test tooling only; the team still compiles and deploys in Remix
```

---

## All functions at a glance
Full details are in [`docs/FUNCTIONS.md`](docs/FUNCTIONS.md). The rubric requires at least 2N = 8 interoperable functions; we have **11 that change state + 7 free views**.

| Function | What it does | Owner |
|---|---|---|
| `createTrip(name, invitees[], estimatedBudget, durationSeconds)` 💰 | start a trip; the contract sets minDeposit = budget ÷ people × 1.2; the organizer joins with their deposit | Heather |
| `joinTrip(tripId)` 💰 | invited friend deposits ≥ minDeposit and joins | Heather |
| `topUp(tripId)` 💰 | add to your deposit so more can be charged to you (also unfreezes you) | Heather |
| `voteRaiseMinDeposit(tripId, newMinDeposit)` | majority raises the minimum deposit; anyone below it is frozen out of new expenses until they top up | Heather |
| `addExpense(tripId, amount, participants[], memo)` | log something you paid, split **equally** | Ronald |
| `addExpenseCustom(tripId, participants[], shares[], memo)` | log something you paid, split by **exact amounts** | Ronald |
| `removeExpense(tripId, expenseId)` | payer takes back their own expense | Ronald |
| `disputeExpense(tripId, expenseId)` | object to a charge; a majority voids the expense | Ronald |
| `voteToSettle(tripId)` | majority vote closes the trip (votes reset if the ledger changes) | Heather |
| `forceSettle(tripId)` | anyone closes the trip after deadline + dispute window | Heather |
| `withdraw(tripId)` | collect your payout after settlement (pull payment) | Heather |
| `getBalance(tripId, member)` 👁 | Splitwise balance: paid − share (+ = owed, − = owes) | Ronald |
| `getTrip` · `getSettlementInfo` · `getMembers` · `getMemberInfo` · `getExpense` 👁 | read-only views for the demo (`getMemberInfo` shows `frozen`) | Michael |
| `minDepositFor(budget, people)` 👁 | the deposit formula, to check before creating a trip | Heather |

💰 = payable (send ETH in Remix's VALUE box) · 👁 = free view (blue button)

---

## Quick start (Remix)
1. https://remix.ethereum.org → upload `contracts/SplitLock.sol`.
2. Compile with **Remix's defaults: 0.8.34, EVM `osaka`**. Turn the optimizer **on** (Settings → Enable optimization, 200 runs) for Sepolia.
3. Deploy with constructor argument **`120`** (a 2-minute dispute window for the demo).
4. Run [`tests/TEST_PLAN.md`](tests/TEST_PLAN.md) in **Remix VM**, then deploy to **Sepolia** with [`demo/REMIX_GUIDE.md`](demo/REMIX_GUIDE.md).
   - Automated version of the same tests: `npm install` once, then `npm test` (optimizer on) and `npm run test:no-optimizer`. Gas table: `npx hardhat run scripts/measure-gas.js`.
5. Record the demo with [`demo/DEMO_SCRIPT.md`](demo/DEMO_SCRIPT.md).

All amounts are in **wei** (0.001 ETH = `1000000000000000`). In Remix's VALUE box you can type `4` and choose **Finney** for 0.004 ETH. The VALUE box is either in the **Deploy** tab or at the bottom of the contract card in **Deployed Contracts**, depending on your Remix version.

---

## Status

| | |
|---|---|
| ✅ Compiles | Remix's default Solidity 0.8.34 (EVM `osaka`), **no warnings**; 20.6 KB unoptimized / 12.7 KB optimized (limit 24 KB) |
| ✅ Tested | 26 automated tests in `tests/SplitLock.test.js` cover every function and every error. They follow `TEST_PLAN.md` Parts A–D step for step and add a 30-trip random test. All pass with Remix's default compiler (0.8.34, `osaka`), optimizer off and on |
| ✅ Enforced on-chain | the 20% deposit buffer (`createTrip` computes `minDeposit`), and freezing members who won't top up after a majority raise (`voteRaiseMinDeposit`, `MemberFrozen`) |
| ✅ Money math | in every test trip the payouts summed exactly to the deposits, and the contract ended with a 0 balance |
| ⚠️ Not audited | class project on testnet only, so not for real funds |
| ⚠️ ETH-denominated | production should use a stablecoin (USDC) on a layer-2. See `DESIGN_DECISIONS.md` §8–9 |

### Code status: frozen ✅
The contract, tests and docs are final. Don't change `contracts/SplitLock.sol` before the presentation: the rubric checks that the submitted code matches what you present, and any change means re-running the tests and updating the docs and gas numbers.

### To-do before the presentation
**Tomorrow (deploy and record):**
- [ ] Everyone: get SepoliaETH from the faucet now (0.05 per wallet per day). Amounts are in `demo/REMIX_GUIDE.md` §3
- [ ] Michael: quick run of `TEST_PLAN.md` Part A in Remix VM as a rehearsal (Parts B–D are covered by the automated tests if time is short)
- [ ] Michael: deploy to Sepolia (compiler 0.8.34, EVM `osaka`, optimizer on, 200 runs, constructor `120`) and fill in the deployment record in `REMIX_GUIDE.md` §4
- [ ] Record the < 3-minute demo on Sepolia per `demo/DEMO_SCRIPT.md`. Screenshot the `InsufficientDeposit` popup; optionally run Part D and screenshot `MemberFrozen` for a backup slide

**In parallel (slides and Q&A):**
- [ ] Cole: slides + logo. Ready-made text: economics slide in `PRESENTATION_AND_QA.md`, gas slide from the before/after table in `GAS_NOTES.md`. Double-check the stats in `RESEARCH.md` before they go on a slide
- [ ] Heather and Ronald: read `DESIGN_DECISIONS.md` §1–2 and `GAS_NOTES.md` §4 (the deposit formula, top-up vote, frozen check, and why amounts are `uint96`); you'll be asked about them
- [ ] Everyone: practice the Q&A in `MASTER_QA.md` (bold answers first; section 11 has the numbers to know cold)

**Submission:**
- [ ] Final Canvas upload: this repo + slides + demo video. The code must match what we present.

## How it maps to the rubric
| Rubric | Where we address it |
|---|---|
| Concept: pressing need (10) | `RESEARCH.md` §1 |
| Concept: blockchain strengths (10) | `RESEARCH.md` §2, escrow with no owner, public event receipts |
| Concept: sound economics (10) | `RESEARCH.md` §3, `DESIGN_DECISIONS.md` §2 (payouts always balance; deposit buffer and top-up vote enforced on-chain) |
| Execution: runs smoothly (15) | `TEST_PLAN.md` (verified by `tests/SplitLock.test.js`), `REMIX_GUIDE.md` |
| Execution: code does what it says (15) | commented contract + `FUNCTIONS.md` |
| Execution: low gas (10) | `GAS_NOTES.md` (measured before/after: packed member storage cut a trip's first expense by 39%; 2-slot expenses, events for text, one deployment) |
| Marketing (10) | name, tagline, logo idea in `PRESENTATION_AND_QA.md` |
| Q&A (10) | `MASTER_QA.md` (all questions in one place), `PRESENTATION_AND_QA.md` |
| File submission (10) | this folder = what we present |
