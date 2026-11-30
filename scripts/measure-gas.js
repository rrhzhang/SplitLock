// Measures gas for each row of docs/GAS_NOTES.md by replaying the TEST_PLAN scenarios.
//   npx hardhat run scripts/measure-gas.js                              (optimizer on)
//   SPLITLOCK_OPTIMIZER=off npx hardhat run scripts/measure-gas.js      (optimizer off)
const { ethers, network } = require("hardhat");

const F = (n) => ethers.parseUnits(String(n), "finney");
const rows = [];
async function g(label, txPromise) {
  const r = await (await txPromise).wait();
  rows.push([label, r.gasUsed]);
  return r;
}

async function main() {
  const s = await ethers.getSigners();
  const [h, r, c, m] = s;
  const [H, R, C, M] = [h, r, c, m].map((x) => x.address);
  const ALL4 = [H, R, C, M];

  const factory = await ethers.getContractFactory("SplitLock");
  const k = await factory.deploy(120);
  rows.push(["Deploy", (await k.deploymentTransaction().wait()).gasUsed]);

  // Part A
  await g("createTrip (organizer + 3 invitees)", k.connect(h).createTrip("Spring Break Savannah", [R, C, M], F(10), 86400, { value: F(4) }));
  await g("joinTrip", k.connect(r).joinTrip(1, { value: F(4) }));
  await k.connect(c).joinTrip(1, { value: F(4) });
  await k.connect(m).joinTrip(1, { value: F(4) });
  await g("addExpense, 4 people, first expense in the trip", k.connect(h).addExpense(1, F(4), ALL4, "Airbnb 2 nights"));
  await g("addExpenseCustom, 3 people (payer's first expense)", k.connect(r).addExpenseCustom(1, [R, C, M], [F(1.5), F(0.5), F(1)], "Dinner at The Grey"));
  await k.connect(c).addExpense(1, F(4.5), [H, R, M], "Concert tickets");
  await g("disputeExpense (not yet a majority)", k.connect(h).disputeExpense(1, 3));
  await g("disputeExpense (reaches majority, voids a 3-person expense)", k.connect(m).disputeExpense(1, 3));
  await g("topUp", k.connect(r).topUp(1, { value: F(1) }));
  await g("addExpense, 4 people, later expense", k.connect(h).addExpense(1, F(8), ALL4, "Rental car"));
  await k.connect(h).voteToSettle(1);
  await g("addExpense, 2 people", k.connect(h).addExpense(1, F(0.4), [H, R], "Parking"));
  await g("removeExpense (2-person expense)", k.connect(h).removeExpense(1, 5));
  await k.connect(h).voteToSettle(1);
  await g("voteToSettle", k.connect(r).voteToSettle(1));
  await g("voteToSettle (deciding vote, settles)", k.connect(c).voteToSettle(1));
  await g("withdraw", k.connect(h).withdraw(1));

  // Part B
  await k.connect(h).createTrip("Quick test", [R], F(1), 60, { value: F(1) });
  await k.connect(r).joinTrip(2, { value: F(1) });
  await network.provider.send("evm_increaseTime", [200]);
  await g("forceSettle", k.connect(r).forceSettle(2));

  // Part D (4 joined → 3 votes needed)
  await k.connect(h).createTrip("Top-up vote", [R, C, M], F(10), 86400, { value: F(3) });
  for (const x of [r, c, m]) await k.connect(x).joinTrip(3, { value: F(3) });
  await g("voteRaiseMinDeposit, 4 people (not yet a majority)", k.connect(h).voteRaiseMinDeposit(3, F(5)));
  await k.connect(r).voteRaiseMinDeposit(3, F(5));
  await g("voteRaiseMinDeposit, 4 people (deciding vote, raises the minimum)", k.connect(c).voteRaiseMinDeposit(3, F(5)));

  // 64-member worst case
  const big = s.slice(0, 64);
  await k.connect(big[0]).createTrip("big", big.slice(1).map((x) => x.address), 64, 86400, { value: 2 });
  for (const x of big.slice(1)) await k.connect(x).joinTrip(4, { value: 2 });
  for (let i = 0; i < 32; i++) await k.connect(big[i]).voteRaiseMinDeposit(4, 10 + i);
  await g("voteRaiseMinDeposit, 64 people (deciding vote, worst case)", k.connect(big[32]).voteRaiseMinDeposit(4, 42));

  for (const [label, gas] of rows) console.log(`${label.padEnd(72)} ${gas.toLocaleString("en-US").padStart(10)}`);
  const code = await ethers.provider.getCode(await k.getAddress());
  console.log(`runtime bytecode: ${(code.length - 2) / 2} bytes`);
}

main().catch((e) => { console.error(e); process.exitCode = 1; });
