# SplitLock: Research Notes

*Owner: Cole (slides and research). These notes back up the "Concept" part of the rubric: a pressing need, using what blockchain is good at, and economics that make people want to use it. Sources are linked at the bottom. **Re-check any number before putting it on a slide**, since app prices and limits change.*

---

## 1. The failure of traditional finance we're fixing

> **Shared expenses run on IOUs, and nothing enforces an IOU between friends.** Splitwise-style apps *track* who owes what, and Venmo or Zelle can *move* the money, but no tool makes the debtor pay. The person who fronted the money has to chase everyone else, and often doesn't get paid back in full.

### The problem is big and getting worse (especially for our age group)
- **Zelle's "Avoidance Economy" report (July 2026):** 47% of Gen Z say they've gone into debt covering a group expense they expected to be repaid for, compared with 13% of Boomers. The survey covered 1,000 U.S. adults plus 1,000 frequent Zelle users.
- In the same report, **76% of Gen Z who covered a group expense were never fully repaid**, and more than half said unpaid expenses caused tension or damaged a relationship.
- **20% of Gen Z have cancelled plans or muted or ignored group chats to avoid paying someone back.**
- Fronting is the normal way Gen Z handles group costs: **42% of Gen Z say one person fronting and being paid back later is how their group usually does it**, about double the rate for millennials.
- Older data shows the same pattern. **LendingTree (2025):** of the 77% of Americans who've lent money to a friend, **32% didn't get it back**. **Bankrate (2021):** **33% of people who paid a group bill lost money.**

### Why existing tools don't solve it
| Tool | What it does | What it doesn't do |
|---|---|---|
| **Splitwise** | tracks balances; "simplify debts" | **can't make anyone pay**. Since late 2023 the free tier also limits you to **4 new expenses a day** (with ads and a countdown delay). Pro is about **$4.99/month or $39.99/year** in the US. Reviewers also note that groups have no admins, so anyone can edit or delete an expense. |
| **Venmo** | moves money between friends | a payment *request* can just be ignored. Instant cash-out costs **1.75% (min $0.25, max $25)**, credit-card funding costs **3%**, and unverified accounts are capped at **$299.99/week** |
| **Zelle** | free bank-to-bank transfers in minutes | limits are set by each bank, and there's no group ledger and no enforcement |

**The gap:** tracking and payment are separate tools, and neither one enforces anything. SplitLock combines tracking, escrow, and settlement into a single set of rules that nobody can skip.

## 2. Why blockchain? (rubric: "plays to the strengths of blockchain")

| Blockchain strength | How SplitLock uses it |
|---|---|
| **Programmable escrow** | Deposits sit in a contract that releases them *only* by the agreed math. No organizer is holding the money. |
| **Neutral enforcement** | Payout = deposit + paid − share. Code enforces it, not the person who's awkward to confront. |
| **Transparency** | Every expense, dispute, vote, and payout is a public event. Anyone can check the ledger on Etherscan. |
| **No middleman** | No subscription, no expense cap, no company holding the funds. The contract has **no owner or admin**. |
| **Open to anyone with a wallet** | No bank account or minimum credit history needed, and it works across borders for international trips. |

## 3. Do the economics work? (rubric: "sound enough that people will use it")
- **For the person who fronts money:** guaranteed repayment, which is the whole point. The Zelle data says three in four Gen Z fronters are currently *not* fully repaid.
- **For everyone else:** the deposit is roughly what you'd owe anyway, and whatever isn't used comes back automatically. There are no awkward reminder texts.
- **Cost:** gas only. See `GAS_NOTES.md`: about 120k gas per 4-person expense, roughly $0.36 on mainnet at a 1 gwei gas price and $3,000 ETH (the cost scales with both), and a small fraction of that on a layer-2. There is no monthly fee and no per-day expense cap.
- **Main friction (be upfront about it):** members need a crypto wallet and must lock funds up front. A production version should use a **dollar stablecoin** so deposits don't swing with the ETH price (see `DESIGN_DECISIONS.md` §8–9).

## 4. What already exists on-chain (prior art) and how we're different

| Project | Chain | What it does | Who enforces payment? |
|---|---|---|---|
| TRUST | Ethereum | Splitwise clone with debt simplification, settles in an ERC-20 token | debtor chooses to pay |
| Splitmatic | Ethereum | group ledger in an ERC-20 token; a debtor who *decides* to settle sends the difference | debtor chooses |
| split3 (ETHNYC hackathon) | Ethereum | records each transaction, then settlement transactions reconcile debts | debtor chooses |
| SplitChain (HackMoney 2026) | multi-chain | state channels so adding expenses is gasless; settle across chains | debtor chooses |
| Owe3 | Base | USDC settlement; batch contract clears all your debts in one transaction | debtor chooses |
| Tabmates | Monad | "settle = pay", contract holds no funds | debtor chooses |

**Our angle:** most projects we found put the **ledger** on-chain but still rely on the debtor choosing to pay. SplitLock puts the **guarantee** on-chain: debts can't exceed escrowed deposits, so settlement can't be skipped. We also add **majority-vote disputes** against fake expenses and a **vote-reset rule** against last-second ambushes.

Ideas worth borrowing for "future work": SplitChain's point that paying gas on every expense adds up (our answer is a cheap 2-slot record plus an L2 deployment), and Owe3's use of USDC on an L2.

## 5. Security patterns we followed (with sources)
- **Pull over push payments.** OpenZeppelin's documentation calls pull payments the best practice for sending Ether, because they stop recipients from blocking execution and eliminate re-entrancy concerns. → `withdraw()`.
- **Checks-effects-interactions:** update state before sending ETH. → `withdraw()` sets `withdrawn = true` first.
- **Timestamps:** the ConsenSys best-practices guide says that if a time-dependent event can tolerate about 15 seconds of variation, `block.timestamp` is safe to use. Our deadlines are minutes to days long.
- **Custom errors** (Solidity 0.8.4+): cheaper than revert strings and still readable in Remix.

## 6. Regulatory notes *(starting point only, not legal advice)*
- In its 2019 guidance (FIN-2019-G001), **FinCEN** said that when a decentralized app performs money transmission, money-transmitter rules can apply to the app, its owners or operators, or both.
- Points for the slides:
  - SplitLock is a **class prototype on a testnet** (no real money).
  - The contract has **no owner/operator, charges no fee, and has no admin key**, but it does **hold funds in escrow**, so a real launch would need a legal review of money-transmission rules (federal and state).
  - Using a stablecoin in production brings in stablecoin-specific rules. Cole: worth checking the latest U.S. stablecoin legislation before presenting.

## 7. Talking-point summary for the slides
1. **Pain:** 3 in 4 Gen Z fronters aren't fully repaid; nearly half go into debt covering group costs.
2. **Gap:** Splitwise tracks, Venmo and Zelle move money, and nobody enforces.
3. **Fix:** deposits in escrow + a shared ledger + majority disputes + automatic payout.
4. **Why chain:** neutral escrow, transparent receipts, no middleman or subscription.
5. **Economics:** pay only gas; the payer is guaranteed to be made whole; the cheapest home is an L2 with a stablecoin.

---

## Sources

**Problem evidence**
- Zelle press release, "Group chat lit, settling another story" (2026): https://www.zelle.com/press-releases/new-zelle-research-group-chat-lit-settling-another-story
- Fortune, "Gen Z avoidance economy" (Jul 27, 2026): https://fortune.com/2026/07/27/genz-zelle-avoidance-economy-debt-group-expenses/
- Scripps News, "Friends owe you money? Gen Z goes into debt covering group expenses": https://www.scrippsnews.com/politics/economy/friends-owe-you-money-gen-z-goes-into-debt-covering-group-expenses-survey-finds
- Black Enterprise (summarizing the Zelle survey): https://www.blackenterprise.com/gen-z-friends-loan-money-group-trips/
- Newsweek, "Money is ruining Gen Z friendships": https://www.newsweek.com/money-is-ruining-gen-z-friendships-12142541
- LendingTree, 2025 Friends and Money Report: https://www.lendingtree.com/credit-cards/study/friends-money-report/
- Bankrate, lending-money survey (2021): https://bankrate.com/finance/credit-cards/lending-money-survey

**Splitwise and P2P apps**
- Splitwise on the App Store (developer reply on the 4-expense daily limit): https://apps.apple.com/us/app/splitwise/id458023433
- Money Crashers, Splitwise review (pricing, free-tier limits): https://www.moneycrashers.com/splitwise-review/
- Venmo Help Center, instant transfer fee: https://help.venmo.com/hc/en-us/articles/115015844068
- Venmo Help Center, payment limits: https://help.venmo.com/hc/en-us/articles/221010968
- Wise, Zelle vs Venmo: https://wise.com/us/blog/zelle-vs-venmo

**Prior art**
- TRUST: https://github.com/lorenzobandini/Trust
- Splitmatic: https://github.com/egemengol/splitmatic
- split3: https://www.github.com/chris13524/split3
- SplitChain (HackMoney 2026): https://ethglobal.com/showcase/splitchain-n38x1
- Owe3: https://www.producthunt.com/p/owe3-fintech-web3-bill-splitting/owe3
- Tabmates: https://github.com/lynnmeanslight/tabmates

**Security and Solidity**
- OpenZeppelin PullPayment (v4.7 source with docs): https://cdn.jsdelivr.net/npm/openzeppelin@1.0.0/contracts/security/PullPayment.sol
- ConsenSys, timestamp dependence: https://consensys.github.io/smart-contract-best-practices/development-recommendations/solidity-specific/timestamp-dependence/
- Solidity blog, custom errors: https://soliditylang.org/blog/2021/04/21/custom-errors/

**Regulatory**
- FinCEN, FIN-2019-G001: https://www.fincen.gov/sites/default/files/2019-05/FinCEN%20Guidance%20CVC%20FINAL%20508.pdf
- Sidley summary of the FinCEN guidance (DApps): https://www.sidley.com/ja/insights/newsupdates/2019/05/fincen-updates-guidance-regarding-convertible-virtual-currencies
