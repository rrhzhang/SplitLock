// Measures gas for each SplitLock call and prints one row per call.
//   npx hardhat run scripts/measure-gas.js                              (optimizer on)
//   SPLITLOCK_OPTIMIZER=off npx hardhat run scripts/measure-gas.js      (optimizer off)
const { ethers, network } = require("hardhat");

const F = (n) => ethers.parseUnits(String(n), "finney");
const rows = [];
async function g(label, txPromise) {
  const receipt = await (await txPromise).wait();
  rows.push([label, receipt.gasUsed]);
  return receipt;
}

async function main() {
  const s = await ethers.getSigners();
  const [organizer, member1, member2, member3] = s;
  const [ORG, M1, M2, M3] = [organizer, member1, member2, member3].map((x) => x.address);
  const ALL4 = [ORG, M1, M2, M3];

  const factory = await ethers.getContractFactory("SplitLock");
  const k = await factory.deploy(120);
  rows.push(["Deploy", (await k.deploymentTransaction().wait()).gasUsed]);

  // Full trip: create, join, expenses, dispute, top-up, settle, withdraw
  await g("createTrip (organizer + 3 invitees)", k.connect(organizer).createTrip("Spring Break Savannah", [M1, M2, M3], F(10), 86400, { value: F(4) }));
  await g("joinTrip", k.connect(member1).joinTrip(1, { value: F(4) }));
  await k.connect(member2).joinTrip(1, { value: F(4) });
  await k.connect(member3).joinTrip(1, { value: F(4) });
  await g("addExpense, 4 people, first expense in the trip", k.connect(organizer).addExpense(1, F(4), ALL4, "Airbnb 2 nights"));
  await g("addExpenseCustom, 3 people (payer's first expense)", k.connect(member1).addExpenseCustom(1, [M1, M2, M3], [F(1.5), F(0.5), F(1)], "Dinner at The Grey"));
  await k.connect(member2).addExpense(1, F(4.5), [ORG, M1, M3], "Concert tickets");
  await g("disputeExpense (not yet a majority)", k.connect(organizer).disputeExpense(1, 3));
  await g("disputeExpense (reaches majority, voids a 3-person expense)", k.connect(member3).disputeExpense(1, 3));
  await g("topUp", k.connect(member1).topUp(1, { value: F(1) }));
  await g("addExpense, 4 people, later expense", k.connect(organizer).addExpense(1, F(8), ALL4, "Rental car"));
  await k.connect(organizer).voteToSettle(1);
  await g("addExpense, 2 people", k.connect(organizer).addExpense(1, F(0.4), [ORG, M1], "Parking"));
  await g("removeExpense (2-person expense)", k.connect(organizer).removeExpense(1, 5));
  await k.connect(organizer).voteToSettle(1);
  await g("voteToSettle", k.connect(member1).voteToSettle(1));
  await g("voteToSettle (deciding vote, settles)", k.connect(member2).voteToSettle(1));
  await g("withdraw", k.connect(organizer).withdraw(1));

  // Deadline path
  await k.connect(organizer).createTrip("Quick test", [M1], F(1), 60, { value: F(1) });
  await k.connect(member1).joinTrip(2, { value: F(1) });
  await network.provider.send("evm_increaseTime", [200]);
  await g("forceSettle", k.connect(member1).forceSettle(2));

  // Raise vote, 4 members (3 votes needed)
  await k.connect(organizer).createTrip("Top-up vote", [M1, M2, M3], F(10), 86400, { value: F(3) });
  for (const x of [member1, member2, member3]) await k.connect(x).joinTrip(3, { value: F(3) });
  await g("voteRaiseMinDeposit, 4 people (not yet a majority)", k.connect(organizer).voteRaiseMinDeposit(3, F(5)));
  await k.connect(member1).voteRaiseMinDeposit(3, F(5));
  await g("voteRaiseMinDeposit, 4 people (deciding vote, raises the minimum)", k.connect(member2).voteRaiseMinDeposit(3, F(5)));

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
