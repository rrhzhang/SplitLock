# SplitLock: Design Decisions

This file records **why** the contract works the way it does. Most of it answers the open question in our HW4 proposal ("who gets the power to start settlement?") and the questions we expect in Q&A. Every decision also lists the alternatives we considered, so we can defend the choice.

---

## 1. Who can start settlement? *(the open question from our proposal)*

The proposal listed three options: one member, everyone, or a vote. We compared four:

| Option | Who can **block** settlement? | Who can **rush** it? | Problem |
|---|---|---|---|
| **A. Organizer only** | the organizer (by doing nothing) | the organizer | One person holds everyone's money hostage. If the organizer is the debtor, they have every reason to stall. |
| **B. Everyone must agree (unanimous)** | **any single member** | nobody | The person who owes the most has every reason to never vote yes. This recreates the problem we're trying to solve. |
| **C. Majority vote** | a majority | a majority | Fair and fast, but a vote can be ambushed if someone adds an expense right before the deciding vote. |
| **D. Deadline only** | nobody | nobody | Predictable, but slow. The group can't close early even if everyone is done. |

### ✅ Decision: majority vote + deadline fallback + vote reset (C + D, with one fix)

- **`voteToSettle`**: more than half of the *joined* members (3 of 4) can close the trip at any time.
- **`forceSettle`**: if the vote never passes, **any** member can close the trip after `endTime + DISPUTE_WINDOW`. No one, the organizer included, can lock the money forever. A trip can also last at most 365 days.
- **Vote reset (the fix for C's weakness):** each vote counts only for the current version of the ledger (`ledgerVersion`). Adding, removing, or voiding an expense increases the version, so votes cast before the change stop counting. A majority can only settle a ledger that it has actually seen.

**Why the timing of settlement isn't dangerous:** settling only freezes the ledger. It never changes how much anyone gets. Payouts are fixed by `deposit + paid − share`. Settling early can't steal money; it only ends the logging phase.

---

## 2. How do we *force* people to pay? (escrowed deposits)

On a blockchain you can't reach into someone's wallet and take money. The only way to guarantee payment is to **hold the money before the debt exists**. So:

1. Every member **deposits** ETH to join (at least `minDeposit`). The contract computes `minDeposit` from the organizer's budget estimate; see "Choosing the deposit" below.
2. **The rule:** a member can never be charged more than they have deposited (`share ≤ deposit`). `_charge` checks it on every expense. If a charge would break it, the whole expense reverts with `InsufficientDeposit(who, topUpNeeded)`, and that person has to `topUp` before the expense can be logged.
3. At the end, each member withdraws `deposit + paid − share`.

**Why this always balances (the math in plain words):**
- Every expense adds the same amount to someone's `paid` as it adds to everyone's `share`s. Across the whole group, **total paid = total shares**. That's why all the `getBalance` values add up to 0.
- So **total payouts = total deposits + total paid − total shares = total deposits**. The contract never owes more than it holds.
- And each single payout is `(deposit − share) + paid`, where `deposit − share ≥ 0` because of the rule and `paid ≥ 0`. **No payout is ever negative**, so no one is left owing money that the contract can't collect.

The test run confirms this: in the demo trip, deposits of 0.004 + 0.005 + 0.004 + 0.004 = 0.017 ETH produce payouts of 0.013 + 0.0035 + 0.0005 + 0 = 0.017 ETH, and the contract ends with exactly 0.

### Why your credits don't count toward your limit (a subtle choice)
A looser rule would let people "spend" what they're owed: *balance ≥ −deposit*. If Alice is owed 0.01, she could then be charged 0.01 more without topping up. That needs smaller deposits, but it breaks when expenses are **removed or voided**. If Alice's 0.01 credit came from a fake expense that the group later voids, she would be left owing money that isn't covered, and the pool would be short. With our rule (only deposits count), removing or voiding an expense can **never** make the pool insolvent. It costs a bit more capital up front, and in return the math is safe and easy to explain.

### Choosing the deposit (enforced by the contract)
The contract can't know what a trip will cost, so the organizer gives `createTrip` an **estimated shared budget**, and the contract computes the minimum itself:

> **minDeposit = (estimated shared budget ÷ number of people) × 1.2**, rounded up to the next wei

The 20% buffer is a constant in the code (`BUFFER_PERCENT = 20`), so no organizer can skip it or quietly set a tiny minimum. Anyone can check the number first with the free `minDepositFor(budget, people)` view.

**Example:** four friends expect about $2,000 of shared costs. $2,000 ÷ 4 = $500, and the 20% buffer brings it to **$600 each** ($2,400 locked in total). If the trip comes in on budget, each person gets about $100 back automatically at `withdraw`.

**Why lean high:** the deposit isn't spent, it's *held*. Whatever isn't used comes back, so guessing too high only locks money up for the length of the trip. Guessing too low means extra `topUp` calls and expenses that fail until someone adds money. The buffer trades a little locked-up money for fewer interruptions.

Other notes:
- `joinTrip` accepts **more** than `minDeposit` and records the full amount, so anyone who expects to spend more can deposit more up front.
- The organizer could still lowball the *budget*. That only hurts the group's convenience (more top-ups), never the guarantee, because `share ≤ deposit` holds whatever the minimum is. And if the trip runs over, the group can raise the minimum by vote (next section).
- `getMemberInfo` shows each person's `spendingRoom` (`deposit − share`), so the group can see when someone is getting close to their limit.
- **The demo trip goes over budget on purpose.** Its budget is 0.01 ETH (minimum 0.003 ETH, everyone deposits 0.004), but the group ends up spending 0.015 ETH, so the top-up guarantee shows up on camera.

### What if someone refuses to top up?
The contract can't force anyone to add money, and it doesn't need to. Three rules handle it, and the first two are enforced in code:

1. **Refusing doesn't create a debt.** Because `share ≤ deposit` always holds, nobody ever owes more than they've already locked in. Someone who stops topping up has not defaulted on anything; everything they've been charged so far is already covered.
2. **They're left out of anything new, explicitly.** This happens in two ways:
   - *Individually:* `_charge` rejects any charge that would push someone past their deposit (`InsufficientDeposit`), so once their `spendingRoom` runs out, every expense that includes them fails.
   - *As a group decision:* if the trip is costing more than planned, members call `voteRaiseMinDeposit`. When a majority agrees, the trip's `minDeposit` goes up, and anyone below it is **frozen**: `_charge` rejects them with `MemberFrozen(who, topUpNeeded)` even if they still have some room left, and `getMemberInfo` shows `frozen = true`. Topping up to the new minimum unfreezes them immediately.

   Either way, nothing is taken from them. They still vote, dispute, and withdraw `deposit + paid − share` at settlement. A refuser also can't block the vote, because they're only one vote, and voting "no" isn't a thing; they just don't vote "yes".
3. **Log first, buy second.** For any big purchase, the payer calls `addExpense` *before* paying. If it fails, they haven't spent anything yet, so they can buy for fewer people (log it without the person who refused) or not buy at all. If the booking falls through or the price changes, the payer calls `removeExpense` and logs it again. This way the payer never fronts money for someone who isn't covered.

**Ideas we considered and rejected**
| Idea | Why not |
|---|---|
| Report non-payers to credit bureaus | Only registered businesses that follow federal credit-reporting law (FCRA) can furnish data, and they must verify real identities; a wallet has none. There's also no debt to report (rule 1). |
| Confiscate the deposit of anyone who doesn't match a group top-up | That money covers costs they already agreed to, so taking it is a penalty, and a contract that can take your money makes people afraid to join. Freezing them out of *future* costs (rule 2) is fairer, and that's what `voteRaiseMinDeposit` does. |
| Let the organizer raise the minimum alone | One person could freeze everyone else out. A majority vote (same threshold as settlement) keeps it a group decision. |
| A separate `active` flag that members toggle | Extra state that can drift out of sync. `frozen` is computed from `deposit < minDeposit`, so a top-up fixes it with no extra transaction. |
| `reserveExpense` / `confirmExpense` (hold shares, then confirm the price) | It still can't prove *when* anyone paid, which happens off-chain. `addExpense` already works as the reservation and `removeExpense` handles price changes, while a second kind of expense would complicate disputes and settlement votes. |
| Pay merchants directly from the contract | Almost no merchants accept ETH, the final price is often unknown in advance, and the contract still can't verify what was bought. Possible future work for on-chain ticket sales. |

**Known limitations:** "log first, buy second" is a habit, not a contract rule, because purchases happen off-chain. It protects the *payer*, but it doesn't stop a fake purchase; that's what disputes are for (§3). A raise vote reads every member's vote, so its gas grows with group size (≈ 74k–81k for 4 people, ≈ 616k for 64).

**Future work:** an optional on-chain track record (completed trips, missed top-ups) that organizers could use to ask for a bigger deposit from wallets with no history.

### Alternatives we rejected
| Alternative | Why not |
|---|---|
| Just record debts and let people pay later (most on-chain Splitwise clones do this) | That's Splitwise again. Nothing makes anyone pay. |
| Each member gets a credit limit based on reputation | No reliable on-chain reputation for friends; too complex for a class project |
| Send ETH to the payer immediately on every expense | Every expense becomes a payment, so the fronting problem moves to every purchase, and it costs more gas |

---

## 3. What stops someone from logging a fake expense? (disputes)

The contract can't see receipts, so someone could log "Concert tickets 0.0045 ETH" that never happened and drain everyone's deposits. Our defense:

- You can only log expenses **you** paid (`payer = msg.sender`).
- Anyone **charged** by an expense can call `disputeExpense`. When a **strict majority of the people charged (not counting the payer)** disputes it, the expense is **voided automatically**, and every charge and credit is reversed.
- The ledger stays open for disputes during the **dispute window** after `endTime`, so a last-second fake expense can still be challenged before `forceSettle` is allowed.
- The member list is **fixed at creation**. If anyone could add members later, a cheater could invite sock-puppet accounts and include them in a fake expense, which would dilute the honest people's dispute majority.

**Trust assumption (say this out loud in Q&A):** SplitLock assumes **most of your group is honest**. That is also how real friend groups resolve disputes. The difference is that the contract enforces the group's decision automatically and publicly.

| Alternative dispute rule | Problem |
|---|---|
| Anyone charged can veto (1 dispute voids) | A debtor could veto every legitimate expense and escape paying their share |
| Each person can opt out of their own share | Same problem: the person who owes money just opts out of everything |
| Everyone must approve each expense before it counts | Safest, but every expense then needs N extra transactions (more gas and friction) |
| Upload receipts / use an oracle | Real-world receipt verification is out of scope for a class project (listed as future work) |

**Known limitation:** if one person was wrongly included in a large group expense (for example, Carol wasn't at the dinner), she needs a majority of the other people charged to back her dispute. The fix is for the payer to `removeExpense` and log it again without her. That only takes one transaction, and the on-chain history makes refusing to fix it obvious.

---

## 4. Equal splits: what happens to leftover wei?

`amount / count` in Solidity rounds down. Instead of handing the extra wei to someone arbitrary, we **don't charge the leftover**. The expense records `share × count`, so the payer absorbs at most `count − 1` wei, which is a few billionths of a cent. This keeps every equal share identical, so the expense can be reversed exactly using only the stored total and participant count. That is also what lets us skip storing a shares array (see `GAS_NOTES.md`).

---

## 5. Paying people out safely

- **Pull, not push.** The contract never loops through members sending ETH. Each member calls `withdraw` for themselves. One member whose address can't receive ETH can't block everyone else, and there's no loop that could run out of gas.
- **Checks-effects-interactions.** `withdraw` marks you `withdrawn = true` *before* sending the ETH, so a malicious contract can't call back in and withdraw twice (a re-entrancy attack).
- **No owner, no admin, no fallback.** There is no `onlyOwner` function and no way for anyone (including us) to move funds. The contract has no `receive()` function, so ETH sent to it by mistake (outside `createTrip`/`joinTrip`/`topUp`) is rejected rather than lost.

---

## 6. One contract for all trips

We deploy **one** contract that holds many trips (`tripId` 1, 2, 3, …) instead of deploying a new contract per trip. Deployment is by far the most expensive transaction (≈2.9–4.7M gas), so groups never pay it. Creating a trip only costs the storage for that trip (≈330k gas for 4 people).

---

## 7. Time

- `endTime = creation time + durationSeconds`. After that, no **new** expenses; removals, disputes, and votes still work.
- `DISPUTE_WINDOW` is set once at deployment (`immutable`): 120 s for the demo, 2 days for real use.
- `block.timestamp` can be nudged by validators only by a few seconds. Our deadlines are minutes to days long, so that doesn't matter. Security guidance treats a time-dependent event that can tolerate about 15 seconds of variance as safe to use `block.timestamp`.

---

## 8. Why ETH and not a stablecoin (yet)

SplitLock settles in **ETH** (SepoliaETH on the testnet). A real version should settle in a **dollar stablecoin like USDC**, because ETH's price moves: a $50 dinner logged in ETH could be worth $45 or $55 by the time people withdraw. We chose ETH for this project on purpose:

| | ETH (what we built) | USDC (production) |
|---|---|---|
| **Depositing** | 1 transaction: type the amount in Remix's VALUE box and call `joinTrip` | 2 transactions: `approve` the contract to take your USDC, then `joinTrip` |
| **Gas per deposit** | ≈ 37k | ≈ 45k more for the `approve` and the token transfer |
| **What each wallet needs** | SepoliaETH only | SepoliaETH for gas **and** test USDC from Circle's faucet |
| **Testing in Remix VM** | works out of the box | you'd first deploy your own fake token |
| **Price risk during a trip** | yes: amounts are fixed in ETH | none: 1 USDC ≈ $1 |

**What would change in the code:** only how money moves in and out. The ledger, the `share ≤ deposit` rule, disputes, freezing, voting, and the payout formula stay exactly the same.
- `createTrip`, `joinTrip`, `topUp`: take an `amount` parameter and call `usdc.transferFrom(msg.sender, address(this), amount)` instead of reading `msg.value`.
- `withdraw`: call `usdc.transfer(msg.sender, payout)` instead of sending ETH. Use OpenZeppelin's `SafeERC20`, because some tokens don't return `true` on success.
- USDC has 6 decimals instead of ETH's 18, so `$600` is `600000000`. `uint96` still holds far more than any trip needs.

**Why not switch now:** the demo would need twice as many MetaMask pop-ups and two kinds of test money per wallet. It also wouldn't show anything new: escrow, the deposit cap, disputes, freezing and settlement work exactly the same in either currency. Your course's BuzzCoin is the same kind of token (an ERC-20), so the class will recognize the `approve` → deposit pattern when you describe it.

---

## 9. Limits and future work (things we chose *not* to build yet)

| Topic | Current behavior | Production idea |
|---|---|---|
| **Currency** | native ETH (SepoliaETH on testnet) | A **stablecoin** (e.g. USDC) so a $50 dinner stays $50 even if ETH moves during the trip. Same logic; swap `msg.value` for an ERC-20 `transferFrom`. See §8. |
| **Gas** | Ethereum L1 / Sepolia | Deploy on a layer-2 (Base, Arbitrum, Optimism), where each expense costs a fraction of a cent |
| **Group size** | max 64 (bitmask width) | Use `uint256` masks for 256 |
| **Adding members later** | not allowed (anti-sock-puppet) | Allow it only by majority vote |
| **Receipts** | memo text in the event log | Store an IPFS hash of a receipt photo |
| **Debt simplification** (Splitwise "simplify debts") | **not needed**: the pool model means everyone settles with one `withdraw`, never pairwise transfers | — |
| **Early reimbursement** | payers get paid back only at settlement | Allow partial withdrawal of credits that are past the dispute window |
| **Unclaimed money** | stays claimable forever (no admin can sweep it) | Optional: after N months unclaimed funds go back to the depositor |
| **Front end** | Remix buttons | Simple web page that reads the view functions and shows names instead of addresses |
| **Audit** | none (class project, testnet only) | Independent review before any real money |
