# SplitLock

Team: Ronald Zhang · Cole Parker · Heather Partridge · Michael Bell (Section A)

- **Demo video:** https://youtu.be/OXtR5vtXMgg
- **Slides:** `SplitLock_Presentation.pptx`

## Files

- `contracts/SplitLock.sol`: the smart contract
- `tests/SplitLock.test.js`: automated tests
- `contracts/test/RejectingMember.sol`: a test helper (a wallet that refuses ETH)
- `scripts/measure-gas.js`: prints the gas used by each function
- `demo/webapp/index.html`: a phone-style web app for the contract (details in `demo/webapp/README.md`)

## Run the tests

Requires Node.js 18 or later.

```
npm install
npx hardhat test
npx hardhat run scripts/measure-gas.js
```

## Deploy in Remix

1. Open https://remix.ethereum.org and upload `contracts/SplitLock.sol`.
2. **Solidity Compiler:** keep the default compiler (0.8.34). Under Advanced configurations, tick **Enable optimization** (200 runs), then compile.
3. **Deploy & Run:** pick **Remix VM** to try it locally, or **Browser Extension → Sepolia Testnet – MetaMask** for the testnet. Enter `120` next to **Deploy** and click Deploy.
4. For payable functions (`createTrip`, `joinTrip`, `topUp`), enter the ETH amount in the **Value** box before calling.

## Run the web app

- **Demo mode** (no wallet needed): double-click `demo/webapp/index.html` to open it in Chrome.
- **Live mode** (a contract deployed on Sepolia, with MetaMask): from this folder, run `python3 -m http.server 8000`, open http://localhost:8000/demo/webapp/, then tap the avatar → **Live on Sepolia** → paste the contract address → **Connect MetaMask**.
