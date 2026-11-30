# SplitLock: Gas Notes

Rubric: *"Does it keep gas costs low?"* (10 pts). This page lists what we did to keep gas low and the gas we **measured**.

## Measured gas per call

Measured by running the contract on a local Ethereum test chain (Hardhat) with the exact steps in `tests/TEST_PLAN.md`. To reproduce, run `npx hardhat run scripts/measure-gas.js` (add `SPLITLOCK_OPTIMIZER=off` in front for the left column). Remix's numbers should be within a few percent of these, because newer EVM versions make some operations slightly cheaper. "Optimizer off" is Remix's default; "on" is Remix → Solidity Compiler → *Advanced Configurations* → **Enable optimization (200 runs)**.

| Call | Optimizer off | Optimizer on |
|---|---:|---:|
| **Deploy** (one time, serves every trip) | 4,319,411 | **2,782,215** |
| `createTrip` (organizer + 3 invitees) | 377,682 | 371,083 |
| `joinTrip` | 59,717 | 58,862 |
| `topUp` | 34,361 | 33,631 |
| `addExpense`, 4 people, **first expense in the trip** | 229,253 | 223,420 |
| `addExpense`, 4 people, later expense | **143,693** | **137,860** |
| `addExpense`, 2 people | 118,198 | 114,493 |
| `addExpenseCustom`, 3 people (payer's first expense) | 216,364 | 211,714 |
| `disputeExpense` (not yet a majority) | 42,933 | 40,549 |
| `disputeExpense` (reaches majority → voids a 3-person expense) | 78,890 | 74,817 |
| `removeExpense` (2-person expense) | 64,604 | 62,541 |
| `voteRaiseMinDeposit`, 4 people (not yet a majority) | 57,772 | 55,094 |
| `voteRaiseMinDeposit`, 4 people (deciding vote → raises the minimum) | 65,319 | 61,580 |
| `voteRaiseMinDeposit`, 64 people (deciding vote, worst case) | 734,101 | 600,562 |
| `voteToSettle` | 39,744 | 38,045 |
| `voteToSettle` (deciding vote → settles) | 44,495 | 42,563 |
| `forceSettle` | 31,891 | 31,096 |
| `withdraw` | 45,776 | 44,679 |

**What the deposit-formula and frozen-member rules cost:** each `addExpense` now reads the trip's `minDeposit` to check that nobody charged is frozen. That adds about 3,500 gas per expense (one cold storage read, then cheap warm reads). The formula itself is a few arithmetic operations in `createTrip`. Raise votes are the only new transaction, and groups only send them when a trip runs over budget.

*The last digits shift by a few gas from run to run, because addresses differ and zero bytes in the input data are cheaper than non-zero bytes. Treat these as ± a few dozen gas.*

**Why is the first expense more expensive?** Writing to a storage slot for the first time (0 → non-zero) costs 20,000 gas, but updating a slot that's already non-zero costs about 2,900–5,000. The first expense of a trip creates every member's `share` total and the payer's `paid` total. Later expenses only update them.

**Recommendation for the Sepolia deployment:** turn the optimizer **on**. It shrinks the deployed bytecode from 19.4 KB to 12.3 KB (the limit is 24 KB) and cuts deployment gas by about 36%. Both builds pass the same automated tests (`npm test` and `npm run test:no-optimizer`).

## What we did to keep gas low

### 1. An expense is 2 storage slots, no matter how many people share it
Storage is the most expensive thing on Ethereum. A brand-new 32-byte slot costs 20,000 gas, and loading one for the first time in a transaction adds about 2,100 more. The obvious design stores an `address[]` of participants plus a `uint256[]` of shares for every expense, which takes 2 slots per person plus the array lengths.

Instead, each member gets a **seat number** (0–63), and an expense stores *who shares it* as a single **64-bit bitmask**: bit *k* = 1 means seat *k* is charged. The whole expense record (payer, amount, participant mask, dispute mask, counts, flags) is packed into **2 slots**:

```
slot 0: payer (20 bytes) | amount uint96 (12 bytes)
slot 1: participants uint64 | disputedBy uint64 | participantCount | disputeCount | isCustom | active
```

**Benchmark (just the cost of recording an expense, measured):**

| People in the expense | Bitmask record + memo in event | Arrays + memo in storage | Saved |
|---:|---:|---:|---:|
| 2 | 77,302 | 253,247 | 69% |
| 4 | 77,302 | 344,673 | **78%** |
| 8 | 77,302 | 527,501 | 85% |
| 16 | 77,314 | 893,157 | 91% |

Our cost stays flat as the group grows, while the array design grows with every person. *(Both columns include the fixed 21,000-gas cost every transaction pays.)*

Equal splits don't store shares at all, because every share is `amount / count`. Custom splits store one share per person, since exact amounts have to be reversible. That's why `addExpenseCustom` costs more and equal splits are the cheap default.

### 2. Text lives in event logs, not storage
Memos ("Airbnb 2 nights") are emitted in the `ExpenseAdded` event instead of being stored. Log data costs 8 gas per byte, about 256 gas per 32 bytes, compared with 20,000+ gas per 32-byte storage slot. Events are still public and permanent (visible in Remix and on Etherscan); contracts just can't read them back, and ours never needs to.

### 3. One deployment for all trips
Deployment is the most expensive transaction by far, and it happens once. Each new trip costs only its own storage.

### 4. Packed structs
Small fields share slots. In `Trip`, the organizer address, `endTime` (uint64), `joinedCount`, and `status` fit in one slot, and the expense counters and vote fields fit in another. In `Member`, the vote version, seat number, three booleans, and the member's raise vote (`minDepositVote`, a `uint96`) share one slot, so casting a raise vote doesn't create a new storage slot.

### 5. Custom errors instead of `require("long message")`
Errors like `InsufficientDeposit(who, topUpNeeded)` are encoded as a 4-byte selector plus their arguments, instead of storing and returning text strings. That makes the bytecode smaller (cheaper to deploy), makes failures cheaper, and still gives Remix enough to show the error name and values.

### 6. Pull payments
Settlement doesn't loop over the group sending ETH. Each member pays the gas for their own `withdraw` (≈46k), and no single transaction grows with group size.

### 7. Bounded loops
Every loop that writes storage is bounded by the participants passed in (max 64). The loops that walk all members (`_potOf`, `_listParticipants`) are only used by **view** functions, which are free when called from Remix or a website. The one exception is `voteRaiseMinDeposit`, which has to read every member's vote to find the amount a majority agreed to. It only *reads* (one slot per member) and never writes in the loop, so it stays around 55k gas for a 4-person trip and about 600k at the 64-member maximum.

### 8. `immutable` and `constant`
`DISPUTE_WINDOW` is `immutable`, and `MAX_MEMBERS`/`MAX_TRIP_LENGTH`/`BUFFER_PERCENT` are `constant`. They're baked into the bytecode, so reading them costs no storage read.

## Turning gas into dollars

`cost in ETH = gas used × gas price (in gwei) × 0.000000001`

Example, **assuming** a 1 gwei gas price and ETH at $3,000 (check a live gas tracker on presentation day, because both change constantly):
- one 4-person expense (~140,000 gas) is 0.00014 ETH, or about **$0.42**
- a whole 4-person trip (create + 3 joins + 10 expenses + 3 votes + 4 withdrawals ≈ 2.3M gas) is about 0.0023 ETH, or **about $7 for the entire group** (under $2 each)

Being honest: on Ethereum mainnet that's roughly the price of a month of Splitwise Pro. On a layer-2 network the same transactions typically cost a small fraction of that, which is why a production version would deploy to an L2 (see `DESIGN_DECISIONS.md` §8). Either way, the group gets something Splitwise doesn't offer: **guaranteed repayment**.

## Ideas we didn't implement (could mention as "next steps")

- **Hash-only expenses:** store only `keccak256(participants, shares)` and require the caller to pass the arrays again when removing. That is even cheaper, but clunkier to demo in Remix.
- **Batching:** log several expenses in one transaction to pay the 21,000 base cost once.
- **`uint128` money fields** packed in pairs so the deposit check and the share update touch one slot instead of two. We skipped this to keep the math readable.
