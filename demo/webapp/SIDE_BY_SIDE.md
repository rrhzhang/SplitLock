# Side-by-side video: Remix + the app

One screen recording, **under 3:00**, on **Sepolia**, with everyone using their **own wallet**, as `REMIX_GUIDE.md` recommends.

- **Left half: Remix** on Michael's laptop. It shows the code behind each step and reads the results back with the free blue buttons.
- **Right half: the app** on Michael's laptop, in a phone-sized window. When a teammate taps on their own device, Michael's app shows it a few seconds later ("Heather paid for Airbnb 2 nights") and the balances change.

Same story, numbers and "Say" lines as `DEMO_SCRIPT.md`. Say your line while you tap, with the microphone on.

**Rule:** every transaction is sent once, from someone's app. Remix only shows code and runs free view calls. The one exception is beat 5, where the call fails before anything is sent.

## Two ways to record

A wallet address alone only lets you invite someone and read their balances. Joining, expenses, disputes, votes and withdrawals must each be signed by that person's own wallet. So pick one of these:

- **Everyone on their own wallet** (the rest of this page): shows four real people. Everyone has to be together, and the app has to be on GitHub Pages.
- **Solo, with four accounts in your MetaMask:** one laptop and one person, so retakes are easy.
  1. Make three more accounts (MetaMask → account menu → Add account) and name them Heather, Ronald and Cole.
  2. Send each about 0.01 Sepolia ETH from your main account.
  3. Connect all four accounts to the app and to Remix.
  4. Follow the same setup and shot list, but before each tap, switch MetaMask to that person. The app's avatar changes to match, and every tap happens on your screen. In beat 5, Heather can try the rental car herself, as `DEMO_SCRIPT.md` has it.
  5. Skip GitHub Pages and the teammate link.

## Before the meeting (Michael)

### 1. Put the code in Remix and deploy it
1. Open https://remix.ethereum.org → File Explorer → upload `Documents/SplitLock/contracts/SplitLock.sol`. Use the upload icon, or right-click a folder → Upload files.
2. **Solidity Compiler:** keep the default compiler (0.8.34, EVM osaka). Under Advanced configurations, tick **Enable optimization** with 200 runs → **Compile SplitLock.sol**.
3. **Deploy & Run:** set Environment to **Browser Extension → Sepolia Testnet – MetaMask** → Connect. Type `120` next to **Deploy** → Deploy → in MetaMask, untick **Added protection** → Confirm.
4. When the terminal shows the green check, copy the address under **Deployed Contracts**. Fill in the record in `REMIX_GUIDE.md` §4.

### 2. Get the app onto every screen
- **Your laptop:** in Terminal, run `cd ~/Documents/SplitLock`, then `python3 -m http.server 8000`. Open http://localhost:8000/demo/webapp/ in Chrome. Leave Terminal open while you use it.
- **Teammates' laptops and phones** need a web address. Ask Ronald to turn on GitHub Pages:
  1. Merge this branch.
  2. In the repo, go to **Settings → Pages → Deploy from a branch** and pick `main` with `/ (root)` → **Save**.
  3. About a minute later the app is at **https://rrhzhang.github.io/SplitLock/demo/webapp/**.
- **On an iPhone,** open that link in the MetaMask app's built-in browser. Safari can't connect a wallet.

### 3. Set the app up once, then share it
Do this in the hosted app if Pages is on.
1. Tap the avatar → **Live on Sepolia** → paste the contract address → **Use** → **Connect MetaMask**.
2. Under **Names**, paste each teammate's name and address from the class sheet, one per line → **Save names**.
3. Under **Link for teammates**, tap **Copy** and paste the link in the group chat. Opening it loads the contract and the names on their device.

## At the meeting: setup (off camera, about 5 minutes)
1. Everyone opens the link and taps **Connect MetaMask** with their own wallet (Sepolia, with test ETH).
2. **Heather** sets up the trip:
   1. Tap **Create a trip** (or More → **New trip** if a trip already exists) → name it "Spring Break Savannah". Ronald, Cole and Michael are already ticked.
   2. Budget `0.01`, 1 day. The minimum shows 0.003.
   3. Deposit `0.004` → **Create trip and lock deposit**.
3. Everyone else's app opens the trip by itself: "Heather added you to Spring Break Savannah". Each person taps **Join**, types `0.004` and taps **Join and lock deposit**.
4. Check Michael's screen: **0.016 ETH · 4 of 4 joined · minimum 0.003**.
5. **Michael's layout:**
   - Remix fills the left two-thirds, with `SplitLock.sol` open and the contract expanded under Deployed Contracts. Zoom the editor (Cmd +) so the code is readable.
   - Chrome with the app is on the right, about 500 px wide. For an exact iPhone frame, use DevTools → device toolbar → iPhone 14 Pro.
6. **Record** with Cmd+Shift+5 → Record Entire Screen, with Options → Microphone on. Cut out the Sepolia waits afterwards in iMovie or CapCut.

Optional, for a richer right half: each teammate screen-records their own app while they tap, and you cut their tap in just before the notification lands on your screen.
- Mac: Cmd+Shift+5
- Windows: Win+Alt+R
- iPhone: Control Center → Screen Recording

## Shot list

Times match `DEMO_SCRIPT.md`. "Taps" happen on that person's own device. Remix shows amounts in wei (1 ETH = 10^18 wei), so 0.016 ETH appears as 16000000000000000.

### 1 · 0:00–0:15 · The pot
- **App:** the home screen shows **0.016 ETH** locked in the pot, 4 of 4 joined, minimum 0.003.
- **Remix:** `getTrip(1)` → `pot` 16000000000000000.
- **Remix (optional):** show the `minDepositFor` code and call `minDepositFor(10000000000000000, 4)` → 3000000000000000.

### 2 · 0:15–0:35 · Airbnb, split equally
- **Heather taps:** Add expense → `0.004` → "Airbnb 2 nights" → Split equally, all four → Add.
- **App:** "Heather paid for Airbnb 2 nights".
- **Remix:** show the code for `addExpense`, then `_charge`, where every share is checked against that person's deposit. Read back `getBalance(1, <Heather>)` → 3000000000000000.

### 3 · 0:35–0:55 · Dinner, exact amounts
- **Ronald taps:** Add expense → Exact amounts → untick Heather → Ronald `0.0015`, Cole `0.0005`, Michael `0.001` → "Dinner" → Add.
- **App:** "Ronald paid for Dinner".
- **Remix:** show the code for `addExpenseCustom`. Read back `getExpense(1, 2)` → `shares` 1500000000000000, 500000000000000, 1000000000000000.

### 4 · 0:55–1:30 · Fake concert tickets, voided by the group
- **Cole taps:** Add expense → `0.0045` → "Concert tickets" → untick Cole → Add.
- **Heather taps:** Concert tickets in Activity → **Dispute this charge**.
- **Michael taps, on camera:** the same. The expense flips to **Voided by the group**, and the balances snap back.
- **Remix:** show the code for `disputeExpense`, where a majority of the people charged triggers `_reverseExpense`. Read back:
  - `getExpense(1, 3)` → `active` false
  - `getBalance(1, <Cole>)` → -1500000000000000

### 5 · 1:30–2:05 · Rental car: blocked, top up, retry
This is the key moment.
- **Michael taps, on camera:** Add expense → `0.008` → "Rental car" → all four → Add. A red message appears: *Ronald needs to top up 0.0005 ETH first (InsufficientDeposit)*. Nothing is sent.
- **Remix, same moment:** make the same call by hand.
  1. Call `addExpense` with `1, 8000000000000000, ["<Heather>","<Ronald>","<Cole>","<Michael>"], "Rental car"`.
  2. Remix shows "Gas estimation failed" with `InsufficientDeposit` → click **Cancel**.
  3. Show the `revert InsufficientDeposit` line in `_charge`.
- **Ronald taps:** Top up → `0.001`. **App:** "Ronald topped up".
- **Heather taps:** adds the rental car (0.008, all four). **App:** "Heather paid for Rental car".

A blocked attempt never reaches the chain, so it only shows on the screen of whoever tried. That's why Michael tries it on camera. The contract gives the same answer whoever asks, because it's Ronald's deposit that's short. If Heather wants to do it herself, she screen-records her attempt and you cut it in.

### 6 · 2:05–2:25 · Settle
- **Heather, Ronald and Cole tap:** Settle → **Vote to settle**.
- **App:** "…voted to settle", then "Trip settled".
- **Remix:** show the code for `voteToSettle`. Read back `getSettlementInfo(1)` → `settled` true.

### 7 · 2:25–2:50 · Payout
- **Remix first:** `getMemberInfo(1, <Heather>)` → `payout` 13000000000000000.
- **Heather taps:** **Withdraw 0.013 ETH**.
- **App:** "Heather withdrew 0.013 ETH".
- **Remix:** show the code for `withdraw`. Read back `getMemberInfo(1, <Heather>)` → `withdrawn` true.

### 8 · 2:50–3:00 · Public record
- Tap **View on Etherscan** in any notification. It shows every transaction and event, memos included.

Aim to finish around 2:55.

## If something goes wrong
- **A transaction is slow:** keep recording and cut it later. The sender's app shows "Sent to Sepolia" with an Etherscan link while it waits.
- **An app lags behind:** it checks for new blocks every few seconds. Reloading the page also works, and it stays in Live mode.
- **GitHub Pages isn't on:** teammates do their parts in Remix instead (At Address with the contract address, then the calls in `DEMO_SCRIPT.md`). Michael's app still shows each one as it lands.
- **Wrong account in MetaMask:** click Reject, and nothing happens.
- **Sepolia is down:** use `DEMO_SCRIPT.md`'s backup (Remix VM) on the left. On the right, switch the app to Demo in Settings, tap **Restart**, then **Next step** after each Remix call.
