# SplitLock: Demo Script (pre-recorded on Sepolia, under 3 minutes)

The rubric allows a pre-recorded demo, but it has to be **less than half** of the 6-minute presentation, so keep it **under 3:00**. Sepolia takes about 12–30 s per transaction, so **record the whole flow, then cut out the waiting**. Do the boring setup (the joins) before you start recording.

**Story:** four friends on spring break in Savannah. One fake expense, one person who didn't deposit enough, and everyone still gets paid correctly.

Inputs are exactly Part A of `tests/TEST_PLAN.md`, which has already been verified. Swap in your real Sepolia addresses.

---

### Before recording (off camera)
> **Where the VALUE box is:** depending on your Remix version, it's either in the **Deploy** tab (above the Deploy button) **or** at the bottom of the contract card in **Deployed Contracts** (under "Low level interaction"). In newer versions, the Deploy-tab box only applies to deploying. If the terminal shows `value: 0 wei` after a deposit, you used the wrong box: set it in the other place and send again.

- Contract deployed with `120` (see `REMIX_GUIDE.md`).
- **Heather:** `createTrip("Spring Break Savannah", [Ronald, Cole, Michael], 10000000000000000, 86400)` with VALUE 0.004 ETH. The third input is the **estimated budget** (0.01 ETH); the contract sets the minimum deposit to 0.01 ÷ 4 × 1.2 = 0.003 ETH.
- **Ronald, Cole, Michael:** `joinTrip(1)` with VALUE 0.004 ETH each.
- Have `getTrip(1)` ready to click (pot = 0.016 ETH).

---

| Time | On screen | Who | Say (roughly) |
|---|---|---|---|
| **0:00–0:15** | `getTrip(1)` output | narrator | "Four of us are on a trip. Each of us locked 0.004 ETH into SplitLock to join, so the pot is 0.016. Splitwise can only *remind* people to pay; this contract can't be skipped." |
| **0:15–0:35** | `addExpense(1, 0.004 ETH, all 4, "Airbnb 2 nights")` → then `getBalance` | Heather | "I paid the Airbnb. It's split four ways, so I'm owed 0.003 and everyone else is down 0.001." |
| **0:35–0:55** | `addExpenseCustom(1, [Ronald, Cole, Michael], [0.0015, 0.0005, 0.001], "Dinner")` | Ronald | "Dinner wasn't even: I had the steak, Cole had a salad. Custom split." |
| **0:55–1:30** | Cole logs `addExpense(1, 0.0045 ETH, [Heather, Ronald, Michael], "Concert tickets")` → Heather `disputeExpense(1,3)` → Michael `disputeExpense(1,3)` → show `ExpenseRemoved` in the logs and Cole's balance going back down | Cole, then Heather and Michael | "Cole says he bought concert tickets for all of us… he didn't. Two of the three people he charged dispute it. That's a majority, so the contract cancels it automatically." |
| **1:30–2:05** | Heather tries `addExpense(1, 0.008 ETH, all 4, "Rental car")` → **"Gas estimation failed: InsufficientDeposit(Ronald, 0.0005)"** → Cancel → Ronald `topUp(1)` with 0.001 → Heather retries → ✅ | Heather, Ronald | "Here's the key feature. Before I book the rental car, I log it, because our rule is *log first, buy second*. It would push Ronald's share past what he locked in, so the contract **refuses** and tells him exactly how much to add. I haven't paid for anything yet, so I'm not out a cent. Ronald tops up, it goes through, and *now* I book. If he'd refused, I'd just book for three. Nobody can ever owe more than they've already put in." |
| **2:05–2:25** | Heather, Ronald, Cole `voteToSettle(1)` → `TripSettled` in the logs | three members | "Trip's over. Three of four vote to settle, and the books are closed. (If we never got a majority, anyone could force settlement after the deadline.)" |
| **2:25–2:50** | `getMemberInfo` for Heather (payout 0.013) → Heather `withdraw(1)` → MetaMask balance goes up → Etherscan shows the `Withdrawn` event | Heather | "Heather fronted the Airbnb and the car, so she gets 0.013 back. Everyone else withdraws what's left of their deposit. The payouts add up to exactly what went in, and no one had to send a single reminder text." |
| **2:50–3:00** | Etherscan page of the contract | narrator | "Every expense, dispute, and payout is public and permanent on Sepolia." |

### Backup plan
- If Sepolia is slow on recording day, record the same script in **Remix VM** as a backup. The rubric wants a Sepolia demo, though, so use the Sepolia recording if you have one.
- Keep a screenshot of the `InsufficientDeposit` popup. It's the best "aha" moment, so don't let a re-take lose it.

### Why the demo trip goes over budget
The contract enforces `minDeposit` = budget ÷ people × 1.2 (see `DESIGN_DECISIONS.md` §2). The demo budget is 0.01 ETH (minimum 0.003, everyone deposits 0.004), but the group ends up spending 0.015 ETH. That happens **on purpose**, so the top-up guarantee shows up on camera. Say so if asked.

### If there's time to spare (or as a backup clip): the top-up vote
The demo above shows one person topping up. `tests/TEST_PLAN.md` Part D shows the group version: a majority calls `voteRaiseMinDeposit`, the person who refuses gets **`MemberFrozen`**, and the payer books for the others instead. It doesn't fit in the 3:00 demo, so it's better as a Q&A answer or a backup slide with a screenshot of the `MemberFrozen` error.

### Numbers to know cold (for Q&A)
| Member | Deposit | Paid | Share | Balance | Payout |
|---|---|---|---|---|---|
| Heather | 0.004 | 0.012 | 0.003 | +0.009 | **0.013** |
| Ronald | 0.005 | 0.003 | 0.0045 | −0.0015 | **0.0035** |
| Cole | 0.004 | 0 | 0.0035 | −0.0035 | **0.0005** |
| Michael | 0.004 | 0 | 0.004 | −0.004 | **0** |
| **Total** | **0.017** | **0.015** | **0.015** | **0** | **0.017** |

Payouts (0.017) = deposits (0.017). Balances sum to 0.
