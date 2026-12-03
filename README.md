# SplitLock
### Splitwise that actually collects. *Split it. Lock it. Settle it.*

Team: Ronald Zhang · Cole Parker · Heather Partridge · Michael Bell (Section A)

---

## The problem (the failure of traditional finance we address)
On group trips, one person fronts the Airbnb, the car, and the dinner, then spends weeks chasing everyone for their share. Apps like Splitwise **track** who owes what, and Venmo or Zelle **move** money, but **nothing makes anyone pay**. In Zelle's 2026 survey, 76% of Gen Z who covered a group expense were never fully repaid, and 47% went into debt covering group costs. (Details and sources are in [`docs/RESEARCH.md`](docs/RESEARCH.md).)

## The fix
SplitLock is one Solidity contract on Ethereum (Sepolia testnet) that turns a group's IOUs into **guaranteed settlement**:

1. **Lock:** each friend joins a trip by depositing ETH into the contract. The organizer enters the estimated budget, and the contract sets the minimum deposit to budget ÷ people + 20%. Unused money comes back.
2. **Log:** whoever pays for something logs it, split equally or by exact amounts. For big purchases: **log first, buy second**, so the payer knows everyone is covered before spending anything.
3. **Guarantee:** no one can ever be charged more than they deposited. If a charge would go over, the contract blocks it until that person tops up. If the trip runs over budget, a majority can vote to raise everyone's minimum deposit. Anyone who refuses to top up is frozen: they don't owe anything, but the contract won't let them be added to new expenses.
4. **Dispute:** fake expense? If most of the people charged dispute it, it's cancelled automatically.
5. **Settle:** a majority vote closes the trip, or anyone can close it after the deadline.
6. **Withdraw:** everyone pulls out `deposit + what they paid − their share`. The payouts always add up to exactly what went in.

No owner, no admin, no subscription, no daily expense cap.

## Files

- `contracts/SplitLock.sol`: the smart contract
- `tests/SplitLock.test.js`: automated tests (`contracts/test/RejectingMember.sol` is a test helper)
- `scripts/measure-gas.js`: prints the gas used by each function
- `demo/webapp/`: a phone-style web app for the contract (see its README)

## Run the tests

Requires Node.js 18 or later.

```
npm install
npx hardhat test
npx hardhat run scripts/measure-gas.js
```

The contract is deployed with [Remix](https://remix.ethereum.org) using its default compiler (0.8.34), with optimization on (200 runs), to the Sepolia testnet.
