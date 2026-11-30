# SplitLock: Master Q&A

Every question we expect, with a short answer you can say out loud, in one place. The detailed reasoning still lives in the other docs; each section links to them.

**How to use this:** read the bold answer first. That's the version for the room. The lines under it are backup if they push further. "→" points to the file with the full explanation.

**Who answers what (default):** Concept and research → **Cole**. Deposits, settlement and the top-up vote → **Heather**. Expenses, disputes, gas → **Ronald**. Testing, deployment and the demo → **Michael**. Anyone can answer anything; this just avoids four people talking at once.

**Contents**
1. [The pitch in 30 seconds](#1-the-pitch-in-30-seconds)
2. [The problem and the concept](#2-the-problem-and-the-concept)
3. [Deposits and economics](#3-deposits-and-economics)
4. [Currency: ETH vs. stablecoins](#4-currency-eth-vs-stablecoins)
5. [Design decisions](#5-design-decisions)
6. [How the code works](#6-how-the-code-works)
7. [Security](#7-security)
8. [Gas](#8-gas)
9. [Testing, tools and deployment](#9-testing-tools-and-deployment)
10. [Curveball questions](#10-curveball-questions)
11. [Numbers to know cold](#11-numbers-to-know-cold)

---

## 1. The pitch in 30 seconds

> On group trips, one person fronts the Airbnb and then chases everyone for weeks. Splitwise **tracks** who owes what, Venmo **moves** money, but **nothing makes anyone pay**. 76% of Gen Z who fronted a group expense were never fully repaid. SplitLock is a smart contract where everyone deposits up front, expenses are logged against those deposits, and nobody can ever be charged more than they put in. So when the trip ends, everyone is paid back automatically. *Split it. Lock it. Settle it.*

---

## 2. The problem and the concept
→ `docs/RESEARCH.md`

**Q: What failure of traditional finance are you fixing?**
**A: IOUs between friends aren't enforceable. Tracking apps and payment apps are separate, and neither makes the debtor pay.**
- Zelle (2026): 76% of Gen Z who covered a group expense were never fully repaid; 47% went into debt covering group costs.
- 42% of Gen Z say "one person fronts, everyone pays back later" is how their group usually does it.
- LendingTree (2025): 32% of people who lent a friend money didn't get it back.

**Q: Why not just use Splitwise + Venmo?**
**A: Splitwise only records debts and Venmo only moves money when the debtor decides to pay. SplitLock collects the money up front, so the debt is already covered the moment it's created.**
- Splitwise's free tier is also capped at 4 new expenses a day; Pro is about $40/year.

**Q: Why blockchain? Couldn't a normal app hold the deposits?**
**A: Then you'd have to trust a company with your money, and it would need licenses to hold it. Here the escrow is code nobody can override: no owner, no admin key, every entry public.**
- Strengths we use: programmable escrow, neutral enforcement, a public receipt trail on Etherscan, no middleman or subscription, works for anyone with a wallet.

**Q: Hasn't someone built this already?**
**A: Several on-chain Splitwise clones exist (TRUST, Splitmatic, Owe3, Tabmates…), but they put the *ledger* on-chain and still let the debtor choose whether to pay. We put the *guarantee* on-chain: debts can't exceed the escrowed deposits.**
- We also add majority-vote disputes, the vote-reset rule, and the top-up vote with freezing.

**Q: Is this legal?**
**A: It's a class prototype on a testnet with no real money. A real launch would need a legal review, because the contract holds funds in escrow, and FinCEN's 2019 guidance says money-transmission rules can apply to decentralized apps.**
- It has no owner, no operator and no fees, which helps, but doesn't settle the question.

---

## 3. Deposits and economics
→ `docs/DESIGN_DECISIONS.md` §2

**Q: Isn't depositing up front a barrier?**
**A: It's the same as "everyone throw $100 in the pot," which many groups already do. The difference: whatever you don't spend comes back automatically, and whoever fronted the Airbnb is guaranteed to be repaid.**

**Q: How do you know how much to deposit?**
**A: The organizer enters the estimated shared budget, and the contract itself sets the minimum deposit to budget ÷ people + 20%. Example: a $2,000 trip for 4 people is $600 each. If the trip comes in on budget, everyone gets about $100 back.**
- The 20% is a constant in the code (`BUFFER_PERCENT`), so no organizer can skip it.
- It rounds up to the next wei, so the buffer is never short.
- You can check the number first with the free `minDepositFor(budget, people)` button.
- Anyone can deposit more than the minimum.

**Q: Why lean high?**
**A: The deposit isn't spent, it's held. Guessing high only locks money up for the trip. Guessing low means extra top-ups.**

**Q: What if the organizer lowballs the budget?**
**A: That only costs the group convenience (more top-ups), never the guarantee. Nobody can be charged past their deposit regardless of the minimum, and the group can vote the minimum up mid-trip.**

**Q: What if someone's deposit runs out?**
**A: Any expense that would push them past their deposit is rejected, and the error says exactly how much they need to add (`InsufficientDeposit(who, topUpNeeded)`). They call `topUp`, and the payer retries.** (This is the rental-car moment in the demo.)

**Q: What if someone refuses to top up?**
**A: Refusing never creates a debt, because nobody can owe more than they deposited. If the trip runs over budget, a majority votes to raise the minimum deposit. Anyone below it is frozen: the contract rejects every new expense that includes them until they top up. They still get back everything they're owed at the end.**
- The `MemberFrozen(who, topUpNeeded)` error tells them the full amount: enough to unfreeze *and* cover the charge, so one top-up is always enough.
- `getMemberInfo` shows `frozen = true`.
- One person can't block the vote. There is no "no" vote; they just don't vote yes.
- Plus our habit **log first, buy second**: the payer logs a big purchase *before* paying, so they find out someone isn't covered before spending anything, and can book for fewer people.

**Q: How does the top-up vote decide the new amount?**
**A: Each vote means "I agree to a minimum of up to X." The new minimum is the highest amount more than half the joined members agreed to.**
- Example (test plan Part D): Heather votes 0.006, Ronald votes 0.005. Heather's 0.006 also counts as agreeing to 0.005, so with 2 of 3 agreeing, the minimum becomes 0.005.
- The minimum can only go up, and only before the trip's end time.

**Q: Couldn't the majority abuse the top-up vote?**
**A: The worst a majority can do is ask everyone to lock up more money. A raise never charges anyone or takes anything; everything unspent still comes back.**

**Q: Why not just take the deposit of someone who won't top up, or report them to a credit bureau?**
**A: Their deposit covers costs they already agreed to, so taking it is a penalty that would scare people off joining. Credit bureaus need verified identities, and a wallet has none. And there's no unpaid debt to report anyway.**

**Q: Do the economics work for users?**
**A: The person who fronts money is guaranteed to be made whole, which is the whole point. Everyone else deposits roughly what they'd owe anyway and gets the rest back. The only cost is gas: about $6 for a whole 4-person trip on mainnet at today's assumptions, and a fraction of that on a layer-2.**

---

## 4. Currency: ETH vs. stablecoins
→ `docs/DESIGN_DECISIONS.md` §8

**Q: What currency does it settle in?**
**A: ETH. On the testnet that's SepoliaETH, which is free test money. The contract does its math in wei (1 ETH = 10¹⁸ wei).**

**Q: What if ETH's price changes during the trip?**
**A: That's a real weakness: a $50 dinner logged in ETH could be worth $45 or $55 at withdrawal. A production version would settle in a dollar stablecoin like USDC on a layer-2.**

**Q: Then why didn't you use a stablecoin now?**
**A: On purpose, for the demo. With ETH, a deposit is one click. With USDC, every deposit is two transactions (`approve`, then deposit), and every wallet needs test USDC as well as test ETH. The guarantee, disputes, freezing and settlement work exactly the same either way.**

**Q: How much would have to change to switch?**
**A: Only how money moves in and out. Deposits use `usdc.transferFrom(...)` instead of `msg.value`, and `withdraw` uses `usdc.transfer(...)` instead of sending ETH. The ledger, the `share ≤ deposit` rule, voting and the payout formula don't change.**
- Use OpenZeppelin's `SafeERC20`, because some tokens don't return `true` on success.
- USDC has 6 decimals, not 18.
- It's the same token standard (ERC-20) as the course's BuzzCoin.

---

## 5. Design decisions
→ `docs/DESIGN_DECISIONS.md` §1–7

**Q: Who can start settlement? (the open question from our proposal)**
**A: A majority vote, with a deadline fallback. More than half of the joined members (3 of 4) can close the trip any time. If the vote never passes, any member can force settlement after the end time plus the dispute window.**
- We rejected "organizer only" (one person holds everyone's money hostage) and "unanimous" (the biggest debtor never votes yes).

**Q: What if one person refuses to vote to settle?**
**A: Settlement needs a majority, not everyone. And after the deadline, any member can force it, so nobody can hold the money hostage.**

**Q: What if someone adds an expense right before the deciding vote?**
**A: Votes are tied to the version of the ledger. Any added, removed or voided expense resets the votes, so the majority has to vote again on the ledger as it is now.**

**Q: Can settling early steal money?**
**A: No. Settling only stops new expenses. Payouts are fixed by `deposit + paid − share` either way.**

**Q: Why don't credits you're owed count toward your limit?**
**A: Because credits can disappear. If your credit came from an expense the group later voids, you'd be left owing money nobody covered. Counting only deposits means removing or voiding an expense can never make the pool insolvent.**

**Q: What stops someone logging a fake expense?**
**A: Anyone charged by it can dispute it. Once a strict majority of the people charged (not counting the payer) disputes it, the contract voids it and reverses every charge. That's the fake concert tickets in the demo.**
- You can only log expenses *you* paid (the payer is always `msg.sender`).

| People charged (excluding payer) | Disputes needed |
|---|---|
| 1 | 1 |
| 2 | 2 |
| 3 | 2 |
| 4 | 3 |

**Q: Why majority disputes and not a single veto?**
**A: With a veto, the person who owes money could veto every legitimate expense. Requiring everyone to approve every expense would be safest, but would cost extra transactions on every expense.**

**Q: Couldn't a cheater add fake accounts to win disputes?**
**A: The member list is fixed when the trip is created, and everyone sees it before depositing. Nobody can add members later.**

**Q: What if someone was wrongly included in a big expense?**
**A: The payer removes it and logs it again without them; that's one transaction. If the payer refuses, the person needs a majority of the others charged to back their dispute, and the public history makes the refusal obvious.**

**Q: What's the trust assumption?**
**A: Most of your group is honest. That's how real friend groups resolve disputes too; the difference is the contract enforces the decision automatically and publicly.**

**Q: What happens with rounding?**
**A: In an equal split, the leftover wei (fewer than the number of people, a few billionths of a cent) isn't charged. Every share stays identical, so the expense can be reversed exactly.**

**Q: Why one contract for all trips?**
**A: Deployment is by far the most expensive transaction (about 2.9M gas). Doing it once means no group ever pays it; creating a trip costs about 327k gas.**

**Q: Why the "dispute window"?**
**A: It gives people time to dispute an expense logged at the last minute before anyone can force settlement. It's 2 minutes for the demo, and would be 2 days in real use.**

**Q: Isn't `block.timestamp` manipulable?**
**A: Only by a few seconds. Our deadlines are minutes to days long, and standard guidance says that's safe if you can tolerate about 15 seconds of variance.**

---

## 6. How the code works
→ `docs/FUNCTIONS.md`

**Q: How many functions does it have? (rubric: at least 2N = 8)**
**A: 11 that change state and 7 free views, all working on the same trip.**
- **State:** `createTrip`, `joinTrip`, `topUp`, `voteRaiseMinDeposit`, `addExpense`, `addExpenseCustom`, `removeExpense`, `disputeExpense`, `voteToSettle`, `forceSettle`, `withdraw`.
- **Views:** `getBalance`, `getTrip`, `getSettlementInfo`, `getMembers`, `getMemberInfo`, `getExpense`, `minDepositFor`.

**Q: What are the numbers it stores per person?**
**A: Three: `deposit` (what you locked in), `paid` (what you paid for the group) and `share` (your part of the costs). Everything else comes from these.**
- balance = paid − share (Splitwise's number)
- payout = deposit + paid − share (what `withdraw` sends you)
- spending room = deposit − share
- frozen = deposit < current minimum

**Q: What's the one rule that makes it work?**
**A: `share ≤ deposit`, for every member, always. `_charge` checks it on every expense.**
- **Why payouts always balance:** every expense adds the same amount to someone's `paid` as it adds to everyone's `share`s. So total payouts = total deposits, and no payout is ever negative.

**Q: Show us the code that guarantees settlement. ("Did you write this?")**
- **`_charge`:** checks the person joined and isn't listed twice, then the frozen check, then `newShare > deposit` → revert. The whole guarantee in about 15 lines.
- **`_reverseExpense`:** walks the bitmask seat by seat and undoes each charge. Used by both remove and dispute.
- **`voteToSettle`:** the `ledgerVersion` reset.
- **`withdraw`:** `withdrawn = true` comes *before* the ETH is sent.
- **`voteRaiseMinDeposit` / `_minDepositTally`:** finds the highest amount a majority agreed to.

**Q: What's a bitmask, and why use one?**
**A: Each member has a seat number from 0 to 63. An expense stores who shares it as a single 64-bit number, where bit k = 1 means seat k is charged. That fits in one storage slot no matter how many people share the expense.**

**Q: Why are amounts stored as `uint96` instead of `uint256`?**
**A: So a member's deposit, share, seat and flags all fit in one storage slot, which cut a trip's first expense from 223k to 137k gas. `uint96` holds about 79 billion ETH, far more than exists (about 120 million).**
- Every place that stores an amount checks it fits and reverts with `AmountTooLarge` instead of silently cutting it off. The tests check the exact limit.

**Q: Why a maximum of 64 members?**
**A: The bitmask is 64 bits. That's plenty for trips; switching to 256 is a small change.**

**Q: Can the organizer do anything special?**
**A: No. After creating the trip, the organizer is just a member: same vote, same rules.**

---

## 7. Security
→ `docs/DESIGN_DECISIONS.md` §5, `docs/RESEARCH.md` §5

**Q: Who owns the contract? Can you take the money?**
**A: No one. There's no owner, no admin function, and no way to move anything except your own payout after settlement.**

**Q: What's a re-entrancy attack, and are you safe from it?**
**A: It's when a malicious contract receiving ETH calls back into `withdraw` before its balance is updated, and withdraws twice. We mark you as withdrawn *before* sending ETH (checks-effects-interactions), so a second call fails.**

**Q: Why pull payments?**
**A: Each person withdraws their own money; the contract never loops through the group sending ETH. One broken wallet can't block anyone else, and no transaction grows with group size.**
- Tested: a wallet that rejects ETH gets `TransferFailed`, and everyone else still withdraws.

**Q: How do you know the contract won't run out of money?**
**A: The math (section 6) plus tests. In the demo trip, 0.017 ETH went in, 0.017 ETH came out, and the contract ended at exactly 0. A random test runs 30 more trips and checks the same thing.**

**Q: What if someone sends ETH to the contract by mistake?**
**A: It's rejected. The contract only accepts ETH through `createTrip`, `joinTrip` and `topUp`.**

**Q: Was it audited?**
**A: No. It's a class project on a testnet. We'd want an independent audit before any real money.**

---

## 8. Gas
→ `docs/GAS_NOTES.md`

**Q: How did you keep gas low?**
**A: Five main things, all measured:**
1. **Packed member storage:** charging someone touches one storage slot, and their first charge doesn't create a new one. A trip's first expense went from 223k to 137k gas (−39%).
2. **2-slot expenses:** the bitmask instead of address arrays, 78% cheaper for a 4-person expense in our benchmark.
3. **Memos in event logs**, which are about 80× cheaper than storage per byte.
4. **One contract for all trips**, so nobody pays deployment again.
5. **Custom errors and pull payments**: smaller code, and no transaction grows with group size.

**Q: How much does it cost to use?**
**A: About 120k gas for a 4-person expense. On mainnet, at an assumed 1 gwei and $3,000 ETH, that's about $0.36, and a whole 4-person trip is about $6. On a layer-2, it's a small fraction of that.**

**Q: What did the optimizations cost you?**
**A: Deployment went up 6% (paid once, by us), and a member's first top-up vote costs about 19k more. Votes are rare and expenses are constant, so it's the right trade. We also measured a higher optimizer setting, and it wasn't worth it: calls less than 1% cheaper, deployment 30% more expensive.**

**Q: Why not batch expenses or use assembly?**
**A: Batching adds a function the demo doesn't need. Assembly would make the code harder to read, and the rubric weights "does your code clearly do what it says" higher than gas.**

---

## 9. Testing, tools and deployment
→ `tests/TEST_PLAN.md`, `demo/REMIX_GUIDE.md`

**Q: How do you know it works?**
**A: Two ways. A click-by-click Remix test plan with the expected result for every step (Parts A–D), and 26 automated tests that run those exact steps plus edge cases and a 30-trip random test. They all pass with the optimizer on and off.**

**Q: What are the JavaScript files?**
**A: Testing tools, not part of the product.** `tests/SplitLock.test.js` is the automated tests; `scripts/measure-gas.js` produces the gas numbers; `hardhat.config.js` and `package.json` set up Hardhat, the tool that runs them. Only `contracts/SplitLock.sol` goes into Remix.

**Q: Do users need MetaMask?**
**A: For Sepolia, yes: MetaMask signs each transaction and pays the deposits and gas. For practice in Remix VM, no: Remix gives you fake accounts with 100 ETH.** A real app would work with any Ethereum wallet.

**Q: What settings did you deploy with?**
**A: Remix's default compiler, Solidity 0.8.34 with EVM `osaka`, with the optimizer turned on (200 runs), and constructor argument `120` (a 2-minute dispute window for the demo).**

**Q: Why does the demo show "Gas estimation failed"?**
**A: That's the guarantee working. Remix checks whether a transaction would succeed before sending it. When a charge would exceed someone's deposit, it shows the contract's error and we click Cancel, so nobody pays gas for a failed transaction.**

**Q: Is the code you submitted the code you presented?**
**A: Yes. The contract was frozen before the demo was recorded, and the address on our slide is that deployment on Sepolia Etherscan.**

---

## 10. Curveball questions

**Q: What if someone loses their wallet?**
**A: Their payout stays in the contract for them; nobody else is affected, because every withdrawal is independent. It's the same as losing the key to any wallet.**

**Q: What if someone never withdraws?**
**A: Their money stays claimable forever. No admin can sweep it, and it doesn't affect anyone else.**

**Q: Is everything public? What about privacy?**
**A: Yes: amounts, memos and wallet addresses are visible on Etherscan. Addresses are pseudonymous, but don't write anything private in a memo. A production version could store only a hash of the memo.**

**Q: What if the majority colludes against one person?**
**A: Our trust assumption is that most of the group is honest. Even then, a majority can't take anyone's deposit, can't charge anyone past their deposit, and everything they do is publicly recorded.**

**Q: Can someone join halfway through the trip?**
**A: Only if they were invited when the trip was created; the list is fixed. If the group already raised the minimum, they need the new amount.**

**Q: What if an invited person never deposits?**
**A: They're simply not a member: they can't be charged and don't count toward votes. The trip works without them.**

**Q: What if a frozen person paid for something?**
**A: They can still log it. Being frozen stops *charges* to them, not credits. They can also still vote, dispute and withdraw.**

**Q: What if the price changes at checkout?**
**A: The payer calls `removeExpense` and logs it again with the real price; that's one transaction.**

**Q: Why should anyone pay gas for something Splitwise does for free?**
**A: Splitwise can't make anyone pay; we guarantee repayment. On a layer-2 it costs pennies, and there's no subscription or 4-expense daily cap.**

**Q: Could this work for roommates or recurring bills?**
**A: The same rules work for any shared pot. Trips just have a natural start and end, so they're the cleanest fit for a first version.**

---

## 11. Numbers to know cold

**Demo trip** (budget 0.01 ETH → minimum 0.003; everyone deposits 0.004; Ronald tops up 0.001):

| Member | Deposit | Paid | Share | Balance | Payout |
|---|---|---|---|---|---|
| Heather | 0.004 | 0.012 | 0.003 | +0.009 | **0.013** |
| Ronald | 0.005 | 0.003 | 0.0045 | −0.0015 | **0.0035** |
| Cole | 0.004 | 0 | 0.0035 | −0.0035 | **0.0005** |
| Michael | 0.004 | 0 | 0.004 | −0.004 | **0** |
| **Total** | **0.017** | **0.015** | **0.015** | **0** | **0.017** |

**Contract**
- 11 state-changing functions + 7 views; max 64 members; trips up to 365 days
- Votes needed (settle and raise): more than half of joined members (3 of 4)
- Deposit rule: budget ÷ people × 1.2, rounded up

**Gas** (optimizer on)
- Deploy ≈ 2.87M · create a 4-person trip ≈ 327k · join ≈ 37k
- 4-person expense ≈ 120k (first one ≈ 137k, was 223k) · withdraw ≈ 41k
- Whole 4-person trip ≈ 1.94M gas ≈ **$6** at 1 gwei and $3,000 ETH

**Testing**
- 26 automated tests; Remix test plan Parts A–D
- Contract size: 12.7 KB optimized (limit 24 KB)
- Compiler: Remix's default 0.8.34 (EVM `osaka`), optimizer on, 200 runs

**Research**
- 76% of Gen Z fronters not fully repaid · 47% went into debt covering group costs
- Splitwise free tier: 4 expenses/day; Pro ≈ $40/year
