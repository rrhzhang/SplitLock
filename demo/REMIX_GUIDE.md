# SplitLock: Compile and Deploy with Remix (Remix VM → Sepolia)

*Owner: Michael. This follows the same Remix + MetaMask steps as HW2.*

---

## 1. Compile

1. Open https://remix.ethereum.org → **File Explorer** → create a folder (e.g. `SplitLock`) → upload `contracts/SplitLock.sol`.
2. **Solidity Compiler** tab:
   - **Compiler: leave Remix's default, `0.8.34+commit.80d5c536`, with EVM version `osaka`.** That's the exact setup our automated tests and gas measurements use.
   - **Settings → Enable optimization, runs = 200.** Remix starts with it **off**, so tick it. This cuts deployment gas by about 37% and keeps the contract well under the 24 KB size limit (12.7 KB instead of 20.6 KB). Both were tested with the same results. The settings row should no longer say "no optimizer".
   - Click **Compile SplitLock.sol** → green check ✔.

> **Stack too deep?** You shouldn't see this error. It means someone edited the contract and added too many local variables to one function. Move some of the logic into a `private` helper function, the same way `_addEqualExpense` is split out.

## 2. Test in Remix VM first (free, instant)

**Deploy & Run Transactions** → Environment **Remix VM** → type `120` next to **Deploy** → Deploy. Then run `tests/TEST_PLAN.md`.

> **Where the VALUE box is:** depending on your Remix version, it's either in the **Deploy** tab (above the Deploy button) **or** at the bottom of the contract card in **Deployed Contracts** (under "Low level interaction"). In newer versions, the Deploy-tab box only applies to deploying. If the terminal shows `value: 0 wei` after a deposit, you used the wrong box: set it in the other place and send again.

## 3. Deploy to Sepolia

**Before you start, each wallet needs SepoliaETH.** Use the faucet from HW2, https://cloud.google.com/application/web3/faucet/ethereum/sepolia (0.05 SepoliaETH per wallet per 24 h).

| Wallet | Needs (demo amounts) |
|---|---|
| Deployer | deployment gas: ~2.9M gas with the optimizer on (about 4.6M with it off) |
| Heather | 0.004 deposit + gas |
| Ronald | 0.005 (0.004 deposit + 0.001 top-up) + gas |
| Cole | 0.004 + gas |
| Michael | 0.004 + gas |

Gas in ETH = gas used × gas price. Check the current Sepolia gas price on https://sepolia.etherscan.io before deploying. **If funds are tight, divide every amount in the demo by 10.** All the math scales, so the expected results are just ÷10 too.

**Recommended:** each teammate uses their **own** MetaMask wallet from HW1/HW2 and runs their own part of the demo. That also shows that four real people are using it. Alternatively, Michael can create 4 accounts in MetaMask and send SepoliaETH to each.

### Steps
1. **Deploy & Run** → Environment: **Browser Extension** → **Sepolia Testnet – MetaMask** → **Connect** in the MetaMask pop-up. You should see your address, your SepoliaETH balance, and a "Sepolia (11155111)" label, as in HW2.
2. Enter `120` next to **Deploy** → **Deploy** → MetaMask pop-up → **untick "Added protection"** (HW2: leaving it ticked makes the transaction fail) → **Confirm**.
3. Wait for the green check in the terminal (~12–30 s), then copy the contract address under **Deployed Contracts**.
4. **Everyone else:** compile the same file → **Deployed Contracts** → **+ Add Contract** / **At Address** → paste the address → Add. *(Same as loading BuzzCoin in HW2.)*
5. Click **view on etherscan** in the Remix terminal to see each transaction publicly.

### If a call is going to fail
On Sepolia, Remix estimates gas before sending. If the call would revert, you'll see **"Gas estimation failed"**, and the contract's error (for example `InsufficientDeposit`) is shown in the pop-up and/or the Remix terminal. **Click Cancel, not "Send Transaction"**, or you'll pay gas for a transaction that fails. In the demo this popup is actually useful, because it *shows* the guarantee working.

### Optional: verify the source on Etherscan
Verifying shows the readable code on Etherscan, which looks good in the presentation. Use Remix's **Contract Verification** plugin or Etherscan's **Verify and Publish** page. The compiler version and optimizer settings must match **exactly** what you deployed with.

## 4. Deployment record (fill in, and put it on a slide)

| Field | Value |
|---|---|
| Network | Sepolia (chain id 11155111) |
| Contract address | `0x…` |
| Deploy tx hash | `0x…` |
| Deployed by | `0x…` |
| Compiler | `0.8.__` |
| Optimizer | on, 200 runs |
| Constructor arg (`disputeWindowSeconds`) | `120` |
| Etherscan link | https://sepolia.etherscan.io/address/0x… |

## 5. Remix input tips
- **Arrays:** `["0xabc…","0xdef…"]`, with double quotes around each address. An empty array is `[]`.
- **Big numbers inside arrays:** put them in quotes, `["1500000000000000","500000000000000"]`, so the browser doesn't round them.
- **VALUE:** set it only for `createTrip`, `joinTrip`, and `topUp`, and **set it back to 0** afterward.
- **Where the VALUE box is:** depending on your Remix version, it's either in the **Deploy** tab (above the Deploy button) **or** at the bottom of the contract card in **Deployed Contracts** (under "Low level interaction"). In newer versions, the Deploy-tab box only applies to deploying. If the terminal shows `value: 0 wei` after a deposit, you used the wrong box: set it in the other place and send again.
- **Times:** `getSettlementInfo` returns unix timestamps. Paste one into https://www.epochconverter.com to read it.
