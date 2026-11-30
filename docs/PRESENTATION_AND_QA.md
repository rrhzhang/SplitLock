# SplitLock: Presentation Outline and Q&A Prep

> **For Q&A prep, start with [`MASTER_QA.md`](../MASTER_QA.md)**, which has every question from this file and the other docs in one place, with short answers to say out loud. This file keeps the talk outline and the slide text.

The course AI policy says *"AI did it" is not an acceptable answer*, and everyone is subject to Q&A. Every member should be able to answer the questions below in their own words. Read `DESIGN_DECISIONS.md` for the reasoning behind each answer.

---

## 6-minute outline (+3 min Q&A)

| Time | Slide | Speaker (suggested) | Rubric line it hits |
|---|---|---|---|
| 0:00–0:40 | **Hook:** "Who here has fronted money for a trip and never got it all back?" Zelle 2026 stats: 76% of Gen Z fronters not fully repaid; 47% went into debt covering group costs | Cole | Concept: pressing need |
| 0:40–1:15 | **The gap:** Splitwise tracks (4 free expenses/day), Venmo/Zelle move money, **nobody enforces** | Cole | Concept: failure of traditional finance |
| 1:15–1:50 | **SplitLock in one picture:** deposit → log → dispute → vote → withdraw. The rule: *you can never owe more than you put in*. One line on economics: *the contract sets deposit = budget ÷ people + 20%, and unused money comes back* (see slide text below) | Heather | Concept: blockchain strengths, sound economics |
| 1:50–4:40 | **Demo** (pre-recorded, < 3:00) per `demo/DEMO_SCRIPT.md` | Michael (narrates) | Execution: runs smoothly |
| 4:40–5:20 | **Under the hood:** 11 state-changing functions + 7 views; payouts always sum to deposits; majority disputes; vote reset; majority top-up vote freezes refusers; pull payments | Ronald | Execution: code does what it says |
| 5:20–5:45 | **Gas:** packed member storage (a trip's first expense went from 223k to 137k gas, −39%, measured), 2-slot expense records (78% cheaper than arrays for a 4-person expense), memos in event logs, one contract for all trips | Ronald | Execution: low gas |
| 5:45–6:00 | **Next steps:** USDC stablecoin, L2, simple web front end. Logo plus a "Split it. Lock it. Settle it." closer | Heather | Marketing |

**Economics slide text (Cole, for the 1:15–1:50 slide or a backup slide):**
> **How much do you lock in?** Budget ÷ people + 20% buffer, **set by the contract**. $2,000 trip, 4 friends → **$600 each**. On budget? About **$100 back** to everyone, automatically.
> **What if someone won't top up?** That's not a debt: you can never owe more than you deposited. If the group votes to raise the deposit, anyone who doesn't top up is **frozen** by the contract and can't be added to anything new. And because we **log first, buy second**, the payer finds out *before* spending a cent.

**Marketing ideas (10 pts):** logo idea is a padlock whose body is a receipt torn in half (Georgia Tech gold and navy). Tagline options: *"Split it. Lock it. Settle it."* / *"Splitwise that actually collects."* / *"No more 'I'll Venmo you later.'"*

---

## Likely questions, with answers

### Concept
**Q: Why not just use Splitwise + Venmo?**
A: Splitwise only *records* debts and Venmo only *moves* money when the debtor decides to pay. Neither enforces anything, and the Zelle data says three in four Gen Z fronters aren't fully repaid. SplitLock collects the money up front in escrow, so the debt is already paid the moment it's created.

**Q: Isn't asking people to deposit up front a barrier?**
A: It's the same as "everyone throw $100 in the pot," which a lot of groups already do. The difference is that whatever you don't spend comes back to you automatically, and the person who fronted the Airbnb is guaranteed to be repaid. If someone's deposit runs out, the contract tells them exactly how much to top up.

**Q: How do you know how much to deposit at the start?**
A: The organizer enters the estimated shared budget, and the contract itself divides it by the group and adds a 20% buffer, so nobody can skip the buffer. It's like everyone throwing $600 into the pot for a $2,000 trip. Anything unused comes back automatically, so guessing high only locks money up for the trip, and guessing low just means a top-up. Anyone can also deposit more than the minimum when they join, and if the trip runs over, the group can vote the minimum up.

**Q: What if someone refuses to top up?**
A: The contract can't force anyone to add money, but it doesn't need to. Refusing doesn't create a debt, because nobody can ever owe more than they deposited. If the trip is running over, a majority votes to raise the minimum deposit (`voteRaiseMinDeposit`). Anyone below the new minimum is **frozen**: the contract rejects every new expense that includes them with `MemberFrozen` until they top up. One person can't block the vote, and the group can't take their money either: they still get back what they're owed at the end. And our rule is **log first, buy second**: the payer logs a big purchase *before* paying, so if someone isn't covered, the payer finds out before spending anything and can book for fewer people instead.

**Q: Couldn't the majority abuse the top-up vote?**
A: The worst a majority can do is ask everyone to lock up more money. A raise never charges anyone or takes anything. It only changes who can be included in *new* expenses, and everything unspent still comes back at withdrawal. Raises are also only possible before the trip's end time.

**Q: Why not report people who don't pay to a credit bureau, or take their deposit?**
A: Only registered businesses that verify real identities can report to credit bureaus, and a wallet has no identity. There's also no unpaid debt to report. Taking someone's deposit would punish them for costs they already covered and would scare people away from joining. Leaving them out of future costs is fairer.

**Q: Could the purchase itself go through the contract?**
A: In theory the contract could pay a merchant directly, but almost no merchants accept ETH and prices often change at checkout. Logging the expense before buying gets the same protection: the group's money is committed before the payer spends theirs, and `removeExpense` handles a price that changes at checkout. We considered a separate "reserve, then confirm the final price" step and rejected it: it still can't prove when anyone actually paid, and it would complicate disputes and settlement votes.

**Q: Why blockchain? Couldn't a normal app hold the deposits?**
A: Then you'd have to trust that company to hold your money, and it would need licenses to do it. Here the escrow is code that nobody can override (there's no owner or admin key), every entry is public, and there's no subscription.

**Q: What about ETH's price changing during the trip?**
A: It's a real issue for a production version. Amounts are fixed in ETH when they're logged, so if ETH moves, the dollar value moves too. Production would use a dollar stablecoin like USDC; the logic is identical, and only the token transfer changes.

**Q: Then why didn't you use a stablecoin now?**
A: On purpose, for the demo. With ETH a deposit is one click. With USDC every deposit is two transactions (`approve`, then deposit), and every wallet needs test USDC as well as test ETH. The guarantee, disputes, freezing and settlement work exactly the same either way; only the deposit and withdraw lines change (`DESIGN_DECISIONS.md` §8).

### Execution / security
**Q: What stops someone from logging a fake expense?**
A: Anyone charged by it can dispute it. Once a strict majority of the people charged (not counting the payer) disputes it, the contract voids it and reverses every charge. We demo this with the fake concert tickets. You can also only log expenses *you* paid, because the payer is always `msg.sender`.

**Q: Couldn't the cheater add fake accounts to win disputes?**
A: The member list is fixed when the trip is created, and everyone sees it before depositing. Nobody can add members later.

**Q: What if one person refuses to vote to settle?**
A: Settlement needs a majority, not everyone. And after the deadline plus the dispute window, *any* member can force settlement, so nobody can hold the money hostage.

**Q: What if someone adds an expense right before the deciding vote?**
A: Votes are tied to the version of the ledger. Any change resets the votes, so the majority has to vote again on the ledger as it is now.

**Q: How do you know the contract won't run out of money?**
A: Every expense adds to someone's "paid" exactly what it adds to everyone's "shares," so total payouts always equal total deposits. And nobody's share can exceed their deposit, so no payout is ever negative. Our test trip proves it: 0.017 ETH went in, 0.017 ETH came out, and the contract ended at 0.

**Q: What's a re-entrancy attack, and are you safe from it?**
A: It's when a malicious contract receiving ETH calls back into `withdraw` before its balance is updated, and withdraws twice. We mark `withdrawn = true` *before* sending ETH (checks-effects-interactions), so a second call fails. We also use pull payments: each person withdraws their own money, and the contract never loops through the group sending ETH.

**Q: What happens with rounding?**
A: For equal splits, any leftover wei (fewer than the number of people) just isn't charged; the payer absorbs a few billionths of a cent. That keeps every share identical and the expense exactly reversible.

**Q: Who owns the contract? Can you take the money?**
A: No one. There's no owner, no admin function, and no way to withdraw anything except your own payout after settlement.

**Q: What if someone never withdraws?**
A: Their payout stays in the contract for them indefinitely. It doesn't affect anyone else, because each withdrawal is independent.

### Gas
**Q: How did you keep gas low?**
A: (0) Each member's deposit, share and flags are packed into one storage slot, so charging someone touches one slot, and their first charge no longer creates a new one (a trip's first expense went from 223k to 137k gas). (1) Each expense is stored in 2 storage slots no matter how many people share it. We use a 64-bit bitmask of "seats" instead of an address array, which is 78% cheaper than arrays for 4 people in our benchmark. (2) Memos live in event logs, which are about 80× cheaper than storage per byte. (3) One contract serves all trips, so nobody pays deployment again. (4) Custom errors instead of long revert strings. (5) Pull payments, so no transaction grows with group size.

**Q: How much does using it cost?**
A: About 120k gas for a 4-person expense. On mainnet, at an assumed 1 gwei gas price and $3,000 ETH, that's about $0.36, and a whole 4-person trip is about $6 total. We cut that by about 16% by packing each member's deposit and share into one storage slot, and we measured every change before and after. On a layer-2 it's a small fraction of that, which is where a real version should live.

**Q: Why a max of 64 members?**
A: The bitmask is 64 bits. That's plenty for trips, and switching to 256 bits is a one-line change if needed.

### "Did you write this?" questions (be ready to point at the code)
- Show `_charge`, the one rule that guarantees settlement (frozen check, then `newShare > deposit` → revert).
- Show `_reverseExpense`, which walks the bitmask seat by seat and undoes each charge.
- Show `voteToSettle`, the `ledgerVersion` reset.
- Show `withdraw`, where `withdrawn = true` comes before `call{value: payout}`.

---

## Division of labor (from HW4, mapped to files)

| Member | HW4 responsibility | Files / functions to own and explain |
|---|---|---|
| **Ronald Zhang** | Expense ledger and balance math (`addExpense`, `removeExpense`, `getBalance`) | `addExpense`, `addExpenseCustom`, `removeExpense`, `disputeExpense`, `getBalance`, `_charge`, `_reverseExpense`; `docs/GAS_NOTES.md` |
| **Heather Partridge** | Trip setup and settlement; decide the settlement initiation and verification method | `createTrip` (deposit formula), `joinTrip`, `topUp`, `voteRaiseMinDeposit`, `voteToSettle`, `forceSettle`, `withdraw`; `docs/DESIGN_DECISIONS.md` §1–2 |
| **Michael Bell** | Testing, deploying to Sepolia, interactive demo | `tests/TEST_PLAN.md`, `demo/REMIX_GUIDE.md`, `demo/DEMO_SCRIPT.md`; view functions |
| **Cole Parker** | Presentation slides; regulatory research and P2P app limits | `docs/RESEARCH.md`, this file, slides |
