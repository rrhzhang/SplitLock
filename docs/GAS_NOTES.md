# SplitLock: Gas Notes

Rubric: *"Does it keep gas costs low?"* (10 pts). This page lists what we did to keep gas low and the gas we **measured**.

## Measured gas per call

Measured by running the contract on a local Ethereum test chain (Hardhat) with the exact steps in `tests/TEST_PLAN.md`, compiled with **Remix's default settings: Solidity 0.8.34, EVM version `osaka`**. To reproduce, run `npx hardhat run scripts/measure-gas.js` (add `SPLITLOCK_OPTIMIZER=off` in front for the first column). Remix's numbers should be within a few percent of these. "Optimizer on" is Remix → Solidity Compiler → *Settings* → **Enable optimization (200 runs)**, which is what we deploy with. The last column is the contract *before* we packed member storage (§4), measured with the same compiler.

| Call | Optimizer off | Optimizer on | Before packing (on) |
|---|---:|---:|---:|
| **Deploy** (one time, serves every trip) | 4,592,524 | **2,872,486** | 2,720,176 |
| `createTrip` (organizer + 3 invitees) | 333,653 | 327,237 | 370,869 |
| `joinTrip` | 38,007 | **37,104** | 58,855 |
| `topUp` | 32,758 | 31,742 | 33,621 |
| `addExpense`, 4 people, **first expense in the trip** | 143,665 | **137,061** | 223,121 |
| `addExpense`, 4 people, later expense | 126,505 | **119,901** | 137,561 |
| `addExpense`, 2 people | 108,656 | 104,606 | 114,310 |
| `addExpenseCustom`, 3 people (payer's first expense) | 202,279 | 197,324 | 211,273 |
| `disputeExpense` (not yet a majority) | 42,868 | 40,516 | 40,534 |
| `disputeExpense` (reaches majority → voids a 3-person expense) | 77,827 | 73,869 | 74,774 |
| `removeExpense` (2-person expense) | 65,303 | 63,340 | 62,510 |
| `voteRaiseMinDeposit`, 4 people (not yet a majority) | 75,483 | 73,714 | 54,803 |
| `voteRaiseMinDeposit`, 4 people (deciding vote → raises the minimum) | 82,490 | 79,963 | 60,899 |
| `voteRaiseMinDeposit`, 64 people (deciding vote, worst case) | 594,606 | 540,517 | 524,813 |
| `voteToSettle` | 39,805 | 38,039 | 38,035 |
| `voteToSettle` (deciding vote → settles) | 44,552 | 42,556 | 42,552 |
| `forceSettle` | 31,865 | 31,082 | 31,088 |
| `withdraw` | 41,909 | 40,601 | 44,669 |

*The last digits shift by a few gas from run to run, because addresses differ and zero bytes in the input data are cheaper than non-zero bytes. Treat these as ± a few dozen gas.*

### Before and after packing member storage (§4 below)

| What a group does | Before | After | Saved |
|---|---:|---:|---:|
| First 4-person expense of a trip | 223,121 | 137,061 | **−39%** |
| Every later 4-person expense | 137,561 | 119,901 | **−13%** |
| Each friend joining | 58,855 | 37,104 | **−37%** |
| Creating a 4-person trip | 370,869 | 327,237 | −12% |
| Each withdrawal | 44,669 | 40,601 | −9% |
| A whole 4-person trip (see "Turning gas into dollars") | ≈ 2.31M | ≈ 1.94M | **−16%** |

**The trade-offs, measured honestly:**
- Deployment went up 6% (2.72M → 2.87M), because the contract now checks that amounts fit the smaller number type. It's paid once, by us, not by groups.
- A member's **first** raise vote costs about 19,000 more (55k → 74k), because their vote now lives in the second member slot, which starts empty. Raise votes only happen when a trip runs over budget, while expenses happen all the time, so this is the right trade.
- Everything else is within a few hundred gas of before.

**Why is the first expense still more expensive than later ones?** Writing to a storage slot for the first time (0 → non-zero) costs 20,000 gas, but updating a slot that's already non-zero costs about 2,900–5,000. Before packing, the first expense created every participant's `share` slot (4 × 20,000). Now `share` lives in the slot that joining already filled, so only the payer's `paid` slot is new.

**Optimizer settings:** Remix starts with the optimizer **off**. Turn it **on** with the default **200 runs** for the Sepolia deployment. It shrinks the deployed bytecode from 20.6 KB to 12.7 KB (the limit is 24 KB) and cuts deployment gas by about 37%. We also measured **10,000 runs** (which tells the compiler to favor cheaper calls over a cheaper deployment): every call got less than 1% cheaper, but deployment went up 30% (2.87M → 3.74M). Not worth it, so we kept 200. Both optimizer on and off pass the same automated tests (`npm test` and `npm run test:no-optimizer`).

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

### 4. Packed structs: one slot per member charge
Small fields share slots. Our biggest single saving came from packing `Member`:

```
Member slot 0: deposit uint96 | share uint96 | votedVersion uint32 | seat | invited | joined | withdrawn   (32 bytes)
Member slot 1: paid uint96 | minDepositVote uint96
```

Everything `_charge` needs (`joined`, `seat`, `deposit`, `share`) is in **one** slot, so charging a person reads and writes one slot instead of three. And because joining already filled that slot, a person's first charge is a cheap update (~2,900 gas) instead of creating a new slot (20,000 gas). That's where the 39% saving on a trip's first expense comes from.

`uint96` holds up to about 79 billion ETH, far more than exists (about 120 million). Every place that stores an amount goes through `_toUint96`, which reverts with `AmountTooLarge` instead of silently cutting the number off, and the tests check that at the exact limit.

In `Trip`, the organizer address, `endTime` (uint64), `joinedCount`, and `status` fit in one slot. The expense counters, vote fields, and `minDeposit` (also `uint96`) fit in another. `addExpense` updates the counters anyway, so the frozen check's read of `minDeposit` costs almost nothing extra.

### 5. Custom errors instead of `require("long message")`
Errors like `InsufficientDeposit(who, topUpNeeded)` are encoded as a 4-byte selector plus their arguments, instead of storing and returning text strings. That makes the bytecode smaller (cheaper to deploy), makes failures cheaper, and still gives Remix enough to show the error name and values.

### 6. Pull payments
Settlement doesn't loop over the group sending ETH. Each member pays the gas for their own `withdraw` (≈41k), and no single transaction grows with group size.

### 7. Bounded loops
Every loop that writes storage is bounded by the participants passed in (max 64). The loops that walk all members (`_potOf`, `_listParticipants`) are only used by **view** functions, which are free when called from Remix or a website. The one exception is `voteRaiseMinDeposit`, which has to read every member's vote to find the amount a majority agreed to. It only *reads* one slot per member (a non-zero vote already proves the member joined, so it doesn't need to read their other slot) and never writes in the loop. It costs about 74k–80k gas for a 4-person trip and about 540k at the 64-member maximum.

### 8. `immutable` and `constant`
`DISPUTE_WINDOW` is `immutable`, and `MAX_MEMBERS`/`MAX_TRIP_LENGTH`/`BUFFER_PERCENT` are `constant`. They're baked into the bytecode, so reading them costs no storage read.

## Turning gas into dollars

`cost in ETH = gas used × gas price (in gwei) × 0.000000001`

Example, **assuming** a 1 gwei gas price and ETH at $3,000 (check a live gas tracker on presentation day, because both change constantly):
- one 4-person expense (~120,000 gas) is about 0.00012 ETH, or about **$0.36**
- a whole 4-person trip (create + 3 joins + 10 expenses + 3 votes + 4 withdrawals ≈ 1.94M gas, down from ≈ 2.31M before packing) is about 0.0019 ETH, or **about $6 for the entire group** (about $1.50 each)

Being honest: on Ethereum mainnet that's roughly the price of a month of Splitwise Pro. On a layer-2 network the same transactions typically cost a small fraction of that, which is why a production version would deploy to an L2 (see `DESIGN_DECISIONS.md` §8–9). Either way, the group gets something Splitwise doesn't offer: **guaranteed repayment**.

## Ideas we didn't implement (could mention as "next steps")

- **Hash-only expenses:** store only `keccak256(participants, shares)` and require the caller to pass the arrays again when removing. That is even cheaper, but clunkier to demo in Remix.
- **Batching:** log several expenses in one transaction to pay the 21,000 base cost once. Skipped because the demo doesn't need it and it adds another function to test and explain.
- **Hand-written assembly or the `viaIR` compiler pipeline:** could shave a bit more, but would make the code harder to read ("does your code clearly do what it says?") and add a Remix setting someone could forget on demo day.
