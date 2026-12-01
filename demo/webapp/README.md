# SplitLock web app (demo)

A phone-style app for `contracts/SplitLock.sol`, made for the demo video. It's one HTML file: no installs, no build step, no libraries. It runs in Chrome on a laptop, and on an iPhone inside the MetaMask app's browser.

## Two modes

| Mode | What it does | Use it for |
|---|---|---|
| **Live on Sepolia** | Talks to the deployed contract through MetaMask. Every button sends a real transaction, and every number on screen is read back from the contract. | The recording |
| **Demo** | Runs a copy of the contract's rules in the browser, with play money and the Remix VM's sample accounts. Nothing touches a blockchain. | Practice, or a backup if Sepolia is down |

Switch modes in **Settings** (tap the avatar, top right). The app remembers the mode you used last.

## Run it

**On your computer:** MetaMask doesn't run on pages opened straight from a file, so serve the repo folder:

```
cd SplitLock
python3 -m http.server 8000
```

Then open http://localhost:8000/demo/webapp/

**For the whole team:** turn on GitHub Pages (repo **Settings → Pages → Deploy from a branch → `main`, `/ (root)` → Save**; only the repo owner can change Settings). The app is then at https://rrhzhang.github.io/SplitLock/demo/webapp/ for everyone, phones included.

**Connect:**
1. Tap the avatar → **Live on Sepolia** → paste the contract address → **Use** → **Connect MetaMask**.
2. Under **Names**, paste names and addresses from the class sheet, one person per line, either order. Names stay in this browser; the contract only knows addresses.
3. Under **Link for teammates**, tap **Copy**. That link opens the app in Live mode with the contract and the names already set.

Switching accounts in MetaMask switches who "you" are in the app.

## What each button calls

| In the app | Contract function |
|---|---|
| More → New trip | `createTrip(name, invitees, estimatedBudget, durationSeconds)` with your deposit as VALUE. The minimum it shows is `minDepositFor(budget, people)`: budget ÷ people × 1.2, rounded up. |
| Join | `joinTrip(tripId)` with VALUE at or above the minimum |
| Top up | `topUp(tripId)` |
| Add expense → Split equally | `addExpense(tripId, amount, participants, memo)` |
| Add expense → Exact amounts | `addExpenseCustom(tripId, participants, shares, memo)` |
| Tap an expense → Dispute this charge | `disputeExpense(tripId, expenseId)` |
| Tap an expense → Remove my expense | `removeExpense(tripId, expenseId)` |
| More → Raise the minimum deposit | `voteRaiseMinDeposit(tripId, newMinDeposit)` |
| Settle → Vote to settle / Force settle | `voteToSettle(tripId)` / `forceSettle(tripId)` |
| Withdraw | `withdraw(tripId)` |

The screen comes from the view functions (`tripCount`, `getTrip`, `getSettlementInfo`, `getMembers`, `getMemberInfo`, `getExpense`). Memos and the Activity feed come from the contract's events.

## Worth pointing out on camera

- **Blocked before MetaMask opens.** Before sending, the app runs the call as a free dry run (`eth_call`). If the contract would revert, the app shows the contract's own error in plain words, such as "Ronald needs to top up 0.0005 ETH first (InsufficientDeposit)", and nothing is sent. That's "log first, buy second".
- **Everyone sees everyone.** The app checks for new blocks every few seconds. When a teammate's transaction lands, it pops up like a payment-app notification ("Heather paid for Airbnb 2 nights") with an Etherscan link. A new trip that includes you opens by itself.
- **Real receipts.** Once your own transaction is mined, the toast shows the gas it used and links to Etherscan.
- **Frozen members.** If the group votes the minimum up, anyone below it gets a red banner with a one-tap top-up for the exact amount (`MemberFrozen`).

## How it was checked

Demo mode re-implements each contract function in JavaScript, with the same checks in the same order and the same custom errors. It was run side by side with the compiled contract on a local test chain: 1,500 random transactions, including ones the contract rejects, and all 22,614 compared results, errors and view outputs matched. Live mode was tested end to end in Chrome against the same contract on a local chain, with a stand-in for MetaMask, including two phones watching each other's transactions.

Demo's people use the Remix VM's first five accounts: Heather `0x5B38…ddC4`, Ronald `0xAb84…5cb2`, Cole `0x4B20…02db`, Michael `0x7873…abaB`, and Eve `0x617F…E7f2`, who isn't invited.

Demo controls: **Main story** replays `demo/DEMO_SCRIPT.md` with the same numbers. **Top-up vote** replays `tests/TEST_PLAN.md` Part D without step D11. **Jump to the next deadline** moves Demo's clock forward so you can show force settle.

## Troubleshooting

- "MetaMask isn't available": the page was opened as a file. Serve it (above). On an iPhone, open the link in the MetaMask app's browser, not Safari.
- "Not connected" or the wrong network: Settings → **Switch MetaMask to Sepolia**.
- "Couldn't read the contract": the address is wrong, or MetaMask is on another network.
- The avatar doesn't change when you switch accounts: that account isn't connected to this site. Connect it from MetaMask's connected-sites menu.
- Activity says "History isn't available from this RPC": the RPC refused the log query. Balances are still exact.

## Files

- `index.html`: the whole app (HTML, CSS and JavaScript in one file)
- `SIDE_BY_SIDE.md`: setup and shot list for the Remix + app video
- `README.md`: this file

Web app and recording guide: michaelmwb
