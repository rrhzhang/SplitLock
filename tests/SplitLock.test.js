// Tests for SplitLock.
//   npm test                    optimizer on
//   npm run test:no-optimizer   optimizer off
//   npm run gas                 with a gas table

const { expect } = require("chai");
const { ethers, network } = require("hardhat");
const { loadFixture, time } = require("@nomicfoundation/hardhat-toolbox/network-helpers");
const { anyValue } = require("@nomicfoundation/hardhat-chai-matchers/withArgs");

const F = (n) => ethers.parseUnits(String(n), "finney"); // 1 finney = 0.001 ETH
const DAY = 86400;
const DISPUTE_WINDOW = 120;

async function deploy() {
  const [organizer, member1, member2, member3, outsider] = await ethers.getSigners();
  const c = await ethers.deployContract("SplitLock", [DISPUTE_WINDOW]);
  const ORG = organizer.address, M1 = member1.address, M2 = member2.address, M3 = member3.address, OUT = outsider.address;
  return { c, organizer, member1, member2, member3, outsider, ORG, M1, M2, M3, OUT,
    INVITEES: [M1, M2, M3], ALL4: [ORG, M1, M2, M3] };
}

async function info(c, tripId, who) {
  const r = await c.getMemberInfo(tripId, who);
  return { joined: r[0], deposit: r[1], paid: r[2], share: r[3], balance: r[4], payout: r[5],
    spendingRoom: r[6], votedThisRound: r[7], withdrawn: r[8], frozen: r[9] };
}

async function trip(c, tripId) {
  const r = await c.getTrip(tripId);
  return { name: r[0], organizer: r[1], minDeposit: r[2], memberCount: r[3], joinedCount: r[4],
    expenseCount: r[5], pot: r[6], settled: r[7] };
}

// Payouts always add up to exactly the deposits (sum of paid == sum of shares).
async function expectBooksBalance(c, tripId, members) {
  let deposits = 0n, payouts = 0n;
  for (const m of members) {
    const i = await info(c, tripId, m);
    if (!i.joined) continue;
    deposits += i.deposit;
    payouts += i.deposit + i.paid - i.share;
    expect(i.share).to.be.lte(i.deposit);
  }
  expect(payouts).to.equal(deposits);
}

describe("Deposit formula (minDeposit = budget ÷ people × 1.2, rounded up)", () => {
  it("matches worked examples", async () => {
    const { c } = await loadFixture(deploy);
    expect(await c.BUFFER_PERCENT()).to.equal(20n);
    expect(await c.minDepositFor(F(10), 4)).to.equal(F(3));                 // 0.01 ETH, 4 people
    expect(await c.minDepositFor(2000n * 10n ** 18n, 4)).to.equal(600n * 10n ** 18n); // "$2,000 trip → $600 each"
    expect(await c.minDepositFor(F(1), 2)).to.equal(ethers.parseUnits("600", "szabo"));
    expect(await c.minDepositFor(2500, 3)).to.equal(1000n);                
  });

  it("rejects 0 people with a named error instead of a division panic", async () => {
    const { c } = await loadFixture(deploy);
    await expect(c.minDepositFor(100, 0)).to.be.revertedWithCustomError(c, "NoParticipants");
  });

  it("rounds up, so the buffer is never short", async () => {
    const { c } = await loadFixture(deploy);
    expect(await c.minDepositFor(1, 1)).to.equal(2n);       // 1.2 → 2
    expect(await c.minDepositFor(1, 64)).to.equal(1n);      // 0.01875 → 1
    expect(await c.minDepositFor(10, 3)).to.equal(4n);      // exactly 4
    expect(await c.minDepositFor(11, 3)).to.equal(5n);      // 4.4 → 5
  });

  it("createTrip stores the computed minimum and emits the budget", async () => {
    const { c, organizer, INVITEES, ORG } = await loadFixture(deploy);
    await expect(c.connect(organizer).createTrip("t", INVITEES, F(10), DAY, { value: F(3) }))
      .to.emit(c, "TripCreated").withArgs(1, ORG, "t", F(10), F(3), anyValue, [ORG, ...INVITEES]);
    expect((await trip(c, 1)).minDeposit).to.equal(F(3));
  });

  it("organizer must meet the computed minimum; zero budget is rejected", async () => {
    const { c, organizer, INVITEES } = await loadFixture(deploy);
    await expect(c.connect(organizer).createTrip("t", INVITEES, F(10), DAY, { value: F(3) - 1n }))
      .to.be.revertedWithCustomError(c, "DepositTooLow").withArgs(F(3) - 1n, F(3));
    await expect(c.connect(organizer).createTrip("t", INVITEES, 0, DAY, { value: F(3) }))
      .to.be.revertedWithCustomError(c, "ZeroAmount");
  });

  it("members may deposit more than the minimum", async () => {
    const { c, organizer, member1, INVITEES, M1 } = await loadFixture(deploy);
    await c.connect(organizer).createTrip("t", INVITEES, F(10), DAY, { value: F(3) });
    await c.connect(member1).joinTrip(1, { value: F(7) });
    expect((await info(c, 1, M1)).deposit).to.equal(F(7));
  });
});

describe("Full trip", () => {
  it("splits, disputes, tops up, settles and pays out exactly", async () => {
    const { c, organizer, member1, member2, member3, outsider, ORG, M1, M2, M3, INVITEES, ALL4 } = await loadFixture(deploy);
    const DINNER = [M1, M2, M3], DINNER_$ = [F(1.5), F(0.5), F(1)], CONCERT = [ORG, M1, M3], PARKING = [ORG, M1];

    await expect(c.connect(organizer).createTrip("Spring Break Savannah", INVITEES, F(10), DAY, { value: F(4) }))
      .to.emit(c, "TripCreated");
    expect(await c.getMembers(1)).to.deep.equal(ALL4);
    await expect(c.connect(outsider).joinTrip(1, { value: F(4) })).to.be.revertedWithCustomError(c, "NotInvited");
    await expect(c.connect(member2).joinTrip(1, { value: F(1) }))
      .to.be.revertedWithCustomError(c, "DepositTooLow").withArgs(F(1), F(3));
    for (const s of [member1, member2, member3]) await c.connect(s).joinTrip(1, { value: F(4) });
    expect(await c.getTrip(1)).to.deep.equal(["Spring Break Savannah", ORG, F(3), 4n, 4n, 0n, F(16), false]);
    await c.connect(organizer).addExpense(1, F(4), ALL4, "Airbnb 2 nights");
    expect(await c.getBalance(1, ORG)).to.equal(F(3));
    expect(await c.getBalance(1, M1)).to.equal(-F(1));
    await c.connect(member1).addExpenseCustom(1, DINNER, DINNER_$, "Dinner at The Grey");
    expect(await c.getExpense(1, 2)).to.deep.equal([M1, F(3), true, true, 0n, 2n, DINNER, DINNER_$]);
    expect(await c.getBalance(1, M1)).to.equal(F(0.5));
    await c.connect(member2).addExpense(1, F(4.5), CONCERT, "Concert tickets");
    expect(await c.getBalance(1, M2)).to.equal(F(3));
    let r = await info(c, 1, M1);
    expect([r.deposit, r.share, r.spendingRoom, r.frozen]).to.deep.equal([F(4), F(4), 0n, false]);
    await expect(c.connect(organizer).disputeExpense(1, 3)).to.emit(c, "ExpenseDisputed").withArgs(1, 3, ORG, 1, 2);
    await expect(c.connect(organizer).disputeExpense(1, 3)).to.be.revertedWithCustomError(c, "AlreadyDisputed");
    await expect(c.connect(member2).disputeExpense(1, 3)).to.be.revertedWithCustomError(c, "NotAParticipant");
    await expect(c.connect(member3).disputeExpense(1, 3))
      .to.emit(c, "ExpenseDisputed").withArgs(1, 3, M3, 2, 2)
      .and.to.emit(c, "ExpenseRemoved").withArgs(1, 3, true);
    expect((await c.getExpense(1, 3))[2]).to.equal(false);
    expect(await c.getBalance(1, M2)).to.equal(-F(1.5));
    await expect(c.connect(organizer).addExpense(1, F(8), ALL4, "Rental car"))
      .to.be.revertedWithCustomError(c, "InsufficientDeposit").withArgs(M1, F(0.5));
    await expect(c.connect(member1).topUp(1, { value: F(1) })).to.emit(c, "DepositAdded").withArgs(1, M1, F(1), F(5));
    await c.connect(organizer).addExpense(1, F(8), ALL4, "Rental car");
    r = await info(c, 1, M3);
    expect([r.share, r.spendingRoom]).to.deep.equal([F(4), 0n]);
    await expect(c.connect(organizer).withdraw(1)).to.be.revertedWithCustomError(c, "TripNotSettled");
    await expect(c.connect(organizer).forceSettle(1)).to.be.revertedWithCustomError(c, "TooEarly");
    await c.connect(organizer).voteToSettle(1);
    let s = await c.getSettlementInfo(1);
    expect([s[0], s[1], s[2]]).to.deep.equal([false, 1n, 3n]);
    await expect(c.connect(organizer).voteToSettle(1)).to.be.revertedWithCustomError(c, "AlreadyVoted");
    await c.connect(organizer).addExpense(1, F(0.4), PARKING, "Parking");
    expect((await c.getSettlementInfo(1))[1]).to.equal(0n);
    await expect(c.connect(member2).removeExpense(1, 5)).to.be.revertedWithCustomError(c, "NotPayer");
    await expect(c.connect(organizer).removeExpense(1, 5)).to.emit(c, "ExpenseRemoved").withArgs(1, 5, false);
    expect(await c.getBalance(1, ORG)).to.equal(F(9));
    await c.connect(organizer).voteToSettle(1);
    await c.connect(member1).voteToSettle(1);
    await expect(c.connect(member2).voteToSettle(1)).to.emit(c, "TripSettled").withArgs(1, false);
    expect((await trip(c, 1)).settled).to.equal(true);
    await expect(c.connect(organizer).addExpense(1, F(1), [ORG], "late")).to.be.revertedWithCustomError(c, "TripNotOpen");
    await expect(c.connect(member3).voteToSettle(1)).to.be.revertedWithCustomError(c, "TripNotOpen");
    const expected = { [ORG]: [F(13), F(9)], [M1]: [F(3.5), -F(1.5)], [M2]: [F(0.5), -F(3.5)], [M3]: [0n, -F(4)] };
    for (const who of ALL4) {
      const i = await info(c, 1, who);
      expect([i.payout, i.balance]).to.deep.equal(expected[who]);
    }
    expect((await trip(c, 1)).pot).to.equal(F(17));
    await expectBooksBalance(c, 1, ALL4);
    await expect(c.connect(organizer).withdraw(1)).to.emit(c, "Withdrawn").withArgs(1, ORG, F(13));
    await expect(c.connect(member1).withdraw(1)).to.emit(c, "Withdrawn").withArgs(1, M1, F(3.5));
    await expect(c.connect(member2).withdraw(1)).to.emit(c, "Withdrawn").withArgs(1, M2, F(0.5));
    await expect(c.connect(member3).withdraw(1)).to.be.revertedWithCustomError(c, "NothingToWithdraw");
    await expect(c.connect(organizer).withdraw(1)).to.be.revertedWithCustomError(c, "AlreadyWithdrawn");
    expect((await trip(c, 1)).pot).to.equal(0n);
    expect(await ethers.provider.getBalance(await c.getAddress())).to.equal(0n);
  });
});

describe("Deadline path", () => {
  it("closes expenses at endTime, allows late disputes, then force-settles", async () => {
    const { c, organizer, member1, outsider, ORG, M1, OUT } = await loadFixture(deploy);
    await c.connect(organizer).createTrip("Quick test", [M1], F(1), 60, { value: F(1) });
    expect((await trip(c, 1)).minDeposit).to.equal(ethers.parseUnits("600", "szabo"));
    await c.connect(member1).joinTrip(1, { value: F(1) });
    await c.connect(organizer).addExpense(1, F(2), [ORG, M1], "Gas money");
    expect((await info(c, 1, M1)).payout).to.equal(0n);
    await time.increase(61);
    await expect(c.connect(organizer).addExpense(1, 1000, [ORG], "late")).to.be.revertedWithCustomError(c, "ExpensesClosed");
    await expect(c.connect(organizer).voteRaiseMinDeposit(1, F(2))).to.be.revertedWithCustomError(c, "ExpensesClosed");
    await expect(c.connect(member1).forceSettle(1)).to.be.revertedWithCustomError(c, "TooEarly");
    await expect(c.connect(member1).disputeExpense(1, 1)).to.emit(c, "ExpenseRemoved").withArgs(1, 1, true);
    await time.increase(DISPUTE_WINDOW);
    await expect(c.connect(outsider).forceSettle(1)).to.be.revertedWithCustomError(c, "NotAMember").withArgs(OUT);
    await expect(c.connect(member1).forceSettle(1)).to.emit(c, "TripSettled").withArgs(1, true);
    await expect(c.connect(organizer).withdraw(1)).to.emit(c, "Withdrawn").withArgs(1, ORG, F(1));
    await expect(c.connect(member1).withdraw(1)).to.emit(c, "Withdrawn").withArgs(1, M1, F(1));
  });
});

describe("Input validation", () => {
  async function guards() {
    const f = await loadFixture(deploy);
    const { c, organizer, member1, M1, M2 } = f;
    await c.connect(organizer).createTrip("Guards", [M1, M2], 2500, 3600, { value: 1000 });
    await c.connect(member1).joinTrip(1, { value: 1000 });
    return f;
  }

  it("derives a 1000 wei minimum for the fixture trip", async () => {
    const { c } = await guards();
    expect((await trip(c, 1)).minDeposit).to.equal(1000n);
  });

  it("validates createTrip inputs", async () => {
    const { c, organizer, ORG, M1 } = await guards();
    const ct = (inv, budget, dur, value = 0) => c.connect(organizer).createTrip("x", inv, budget, dur, { value });
    await expect(ct([M1], 1, 0)).to.be.revertedWithCustomError(c, "InvalidDuration");
    await expect(ct([M1], 1, 31536001)).to.be.revertedWithCustomError(c, "InvalidDuration");
    await expect(ct([M1, M1], 1, 60)).to.be.revertedWithCustomError(c, "AlreadyInvited").withArgs(M1);
    await expect(ct([ORG], 1, 60)).to.be.revertedWithCustomError(c, "AlreadyInvited").withArgs(ORG);
    await expect(ct([ethers.ZeroAddress], 1, 60)).to.be.revertedWithCustomError(c, "ZeroAddress");
    const many = Array.from({ length: 64 }, (_, i) => ethers.getAddress("0x" + (i + 1).toString(16).padStart(40, "0")));
    await expect(ct(many, 1, 60)).to.be.revertedWithCustomError(c, "TooManyMembers");
    await expect(ct([M1], 0, 60)).to.be.revertedWithCustomError(c, "ZeroAmount");
    await expect(ct([M1], 1, 60, 0)).to.be.revertedWithCustomError(c, "DepositTooLow").withArgs(0, 1);
    // 63 invitees + organizer = 64 is allowed
    await ct(many.slice(0, 63), 1, 60, 1);
  });

  it("validates membership, expenses and top-ups", async () => {
    const { c, organizer, member1, outsider, ORG, M1, M2, OUT } = await guards();
    await expect(c.joinTrip(99)).to.be.revertedWithCustomError(c, "TripNotFound");
    await expect(c.connect(member1).joinTrip(1, { value: 1000 })).to.be.revertedWithCustomError(c, "AlreadyJoined");
    await expect(c.connect(organizer).addExpense(1, 100, [ORG, M2], "x")).to.be.revertedWithCustomError(c, "NotAMember").withArgs(M2);
    await expect(c.connect(outsider).addExpense(1, 100, [ORG], "x")).to.be.revertedWithCustomError(c, "NotAMember").withArgs(OUT);
    await expect(c.connect(organizer).addExpense(1, 100, [], "x")).to.be.revertedWithCustomError(c, "NoParticipants");
    await expect(c.connect(organizer).addExpense(1, 100, [ORG, M1, ORG], "x")).to.be.revertedWithCustomError(c, "DuplicateParticipant").withArgs(ORG);
    await expect(c.connect(organizer).addExpense(1, 1, [ORG, M1], "x")).to.be.revertedWithCustomError(c, "AmountTooSmall");
    await expect(c.connect(organizer).addExpenseCustom(1, [ORG, M1], [10], "x")).to.be.revertedWithCustomError(c, "LengthMismatch");
    await expect(c.connect(organizer).addExpenseCustom(1, [ORG, M1], [10, 0], "x")).to.be.revertedWithCustomError(c, "ZeroShare");
    await expect(c.connect(organizer).addExpenseCustom(1, [], [], "x")).to.be.revertedWithCustomError(c, "NoParticipants");
    await expect(c.connect(member1).topUp(1, { value: 0 })).to.be.revertedWithCustomError(c, "ZeroAmount");
    await expect(c.connect(organizer).disputeExpense(1, 7)).to.be.revertedWithCustomError(c, "ExpenseNotActive");
    await expect(c.getExpense(1, 7)).to.be.revertedWithCustomError(c, "ExpenseNotActive");
    await expect(c.connect(organizer).removeExpense(1, 7)).to.be.revertedWithCustomError(c, "ExpenseNotActive");
  });

  it("blocks payer disputes and leaves the equal-split remainder uncharged", async () => {
    const { c, organizer, member2, ORG, M1, M2 } = await guards();
    await c.connect(organizer).addExpense(1, 10, [ORG, M1], "payer included");
    await expect(c.connect(organizer).disputeExpense(1, 1)).to.be.revertedWithCustomError(c, "PayerCannotDispute");
    await c.connect(member2).joinTrip(1, { value: 1000 });
    await c.connect(organizer).addExpense(1, 10, [ORG, M1, M2], "dust 3-way");
    const e = await c.getExpense(1, 2);
    expect(e[1]).to.equal(9n);
    expect(e[7]).to.deep.equal([3n, 3n, 3n]);
  });

  it("amounts above uint96 (~79 billion ETH) are rejected, never cut off", async () => {
    const { c, organizer, member1, member2, ORG, M1 } = await guards();
    const big = 2n ** 96n;
    await expect(c.connect(organizer).addExpenseCustom(1, [ORG], [big], "x"))
      .to.be.revertedWithCustomError(c, "InsufficientDeposit").withArgs(ORG, big - 1000n); // deposit check comes first
    await expect(c.connect(organizer).voteRaiseMinDeposit(1, big)).to.be.revertedWithCustomError(c, "AmountTooLarge");
    // Give test wallets more ETH than exists, to reach the storage limit
    for (const w of [ORG, M1, member2.address]) await network.provider.send("hardhat_setBalance", [w, "0x" + (2n ** 100n).toString(16)]);
    await expect(c.connect(member2).joinTrip(1, { value: big })).to.be.revertedWithCustomError(c, "AmountTooLarge");
    await expect(c.connect(organizer).createTrip("x", [M1], 1, 60, { value: big })).to.be.revertedWithCustomError(c, "AmountTooLarge");
    await expect(c.connect(organizer).createTrip("x", [M1], big * 2n, 60, { value: big - 1n })).to.be.revertedWithCustomError(c, "AmountTooLarge"); // minDeposit itself too big
    await expect(c.connect(member1).topUp(1, { value: big - 1000n })).to.be.revertedWithCustomError(c, "AmountTooLarge"); // 1000 + (2^96 − 1000) overflows
    await c.connect(member1).topUp(1, { value: big - 1001n });                       // exactly the max is fine
    expect((await info(c, 1, M1)).deposit).to.equal(big - 1n);
  });
});

describe("Raise vote and frozen members", () => {
  async function partD() {
    const f = await loadFixture(deploy);
    const { c, organizer, member1, member2, ORG, M1, M2, INVITEES } = f;
    await c.connect(organizer).createTrip("Top-up vote", INVITEES, F(10), DAY, { value: F(3) });
    await c.connect(member1).joinTrip(1, { value: F(3) });
    await c.connect(member2).joinTrip(1, { value: F(3) });
    await c.connect(organizer).addExpense(1, F(3), [ORG, M1, M2], "Groceries");
    return f;
  }

  it("raises the minimum by majority and freezes members below it", async () => {
    const { c, organizer, member1, member2, member3, outsider, ORG, M1, M2, M3, OUT, ALL4 } = await partD();
    await expect(c.connect(member2).voteRaiseMinDeposit(1, F(2)))
      .to.be.revertedWithCustomError(c, "MinDepositNotHigher").withArgs(F(3));
    await expect(c.connect(member2).voteRaiseMinDeposit(1, F(3)))
      .to.be.revertedWithCustomError(c, "MinDepositNotHigher").withArgs(F(3));
    await expect(c.connect(outsider).voteRaiseMinDeposit(1, F(5)))
      .to.be.revertedWithCustomError(c, "NotAMember").withArgs(OUT);
    // 3 joined → 2 needed. The organizer alone isn't enough.
    await expect(c.connect(organizer).voteRaiseMinDeposit(1, F(6)))
      .to.emit(c, "MinDepositVoteCast").withArgs(1, ORG, F(6), 1, 2)
      .and.not.to.emit(c, "MinDepositRaised");
    // member1 agrees to 5. The organizer's 6 counts as agreeing to 5, so 5 passes.
    await expect(c.connect(member1).voteRaiseMinDeposit(1, F(5)))
      .to.emit(c, "MinDepositVoteCast").withArgs(1, M1, F(5), 2, 2)
      .and.to.emit(c, "MinDepositRaised").withArgs(1, F(3), F(5));
    expect((await trip(c, 1)).minDeposit).to.equal(F(5));
    // everyone who joined is now below 5 → frozen
    for (const who of [ORG, M1, M2]) expect((await info(c, 1, who)).frozen).to.equal(true);
    // late joiners need the new minimum
    await expect(c.connect(member3).joinTrip(1, { value: F(3) }))
      .to.be.revertedWithCustomError(c, "DepositTooLow").withArgs(F(3), F(5));
    await c.connect(member3).joinTrip(1, { value: F(5) });
    expect((await info(c, 1, M3)).frozen).to.equal(false);
    // The organizer and member1 top up; member2 refuses
    await c.connect(organizer).topUp(1, { value: F(2) });
    await c.connect(member1).topUp(1, { value: F(2) });
    expect((await info(c, 1, ORG)).frozen).to.equal(false);
    expect((await info(c, 1, M1)).frozen).to.equal(false);
    // member2 can't be included, even with spending room left
    const cole0 = await info(c, 1, M2);
    expect(cole0.spendingRoom).to.equal(F(2));
    await expect(c.connect(organizer).addExpense(1, F(4), ALL4, "Boat tour"))
      .to.be.revertedWithCustomError(c, "MemberFrozen").withArgs(M2, F(2));
    // book for the other three instead
    await c.connect(organizer).addExpense(1, F(3), [ORG, M1, M3], "Boat tour");
    // a partial top-up isn't enough
    await c.connect(member2).topUp(1, { value: F(1) });
    expect((await info(c, 1, M2)).frozen).to.equal(true);
    await expect(c.connect(organizer).addExpense(1, F(1), [ORG, M2], "Snacks"))
      .to.be.revertedWithCustomError(c, "MemberFrozen").withArgs(M2, F(1));
    // frozen member2 still votes to settle; nothing was taken from them
    await c.connect(organizer).voteToSettle(1);
    await c.connect(member1).voteToSettle(1);
    await expect(c.connect(member2).voteToSettle(1)).to.emit(c, "TripSettled");
    const expected = { [ORG]: F(9), [M1]: F(3), [M2]: F(3), [M3]: F(4) };
    for (const who of ALL4) expect((await info(c, 1, who)).payout).to.equal(expected[who]);
    expect((await trip(c, 1)).pot).to.equal(F(19));
    await expectBooksBalance(c, 1, ALL4);
    for (const s of [organizer, member1, member2, member3]) await c.connect(s).withdraw(1);
    expect(await ethers.provider.getBalance(await c.getAddress())).to.equal(0n);
  });

  it("MemberFrozen reports the full top-up needed, so one top-up is enough", async () => {
    const { c, organizer, member1, member2, ORG, M2 } = await partD();
    // member2's share is 1 of their 3. Raise to 5: member2 is frozen.
    await c.connect(organizer).voteRaiseMinDeposit(1, F(5));
    await c.connect(member1).voteRaiseMinDeposit(1, F(5));
    await c.connect(organizer).topUp(1, { value: F(5) });
    // A charge of 6 would take member2's share to 7: that needs 7 − 3 = 4, not just 5 − 3 = 2 to unfreeze.
    await expect(c.connect(organizer).addExpense(1, F(12), [ORG, M2], "Big dinner"))
      .to.be.revertedWithCustomError(c, "MemberFrozen").withArgs(M2, F(4));
    await c.connect(member2).topUp(1, { value: F(4) });
    await c.connect(organizer).addExpense(1, F(12), [ORG, M2], "Big dinner");   // goes through on the first retry
    // A small charge still reports just the gap to the minimum
    await c.connect(member1).topUp(1, { value: F(0.5) });                    // member1: 3.5 < 5, frozen
    await expect(c.connect(organizer).addExpense(1, F(1), [ORG, member1.address], "Snack"))
      .to.be.revertedWithCustomError(c, "MemberFrozen").withArgs(member1.address, F(1.5));
  });

  it("topping up to the new minimum unfreezes immediately", async () => {
    const { c, organizer, member1, member2, ORG, M1, M2 } = await partD();
    await c.connect(organizer).voteRaiseMinDeposit(1, F(5));
    await c.connect(member1).voteRaiseMinDeposit(1, F(5));
    await c.connect(organizer).topUp(1, { value: F(2) });
    await c.connect(member1).topUp(1, { value: F(2) });
    await c.connect(member2).topUp(1, { value: F(2) });
    expect((await info(c, 1, M2)).frozen).to.equal(false);
    await c.connect(organizer).addExpense(1, F(3), [ORG, M1, M2], "Boat tour");
  });

  it("the raise is the highest amount a majority agreed to", async () => {
    const { c, organizer, member1, member2 } = await partD();
    // 3 joined → 2 needed. Votes 9, 7, 6 → second-highest = 7.
    await c.connect(organizer).voteRaiseMinDeposit(1, F(9));
    await c.connect(member2).voteRaiseMinDeposit(1, F(6));
    expect((await trip(c, 1)).minDeposit).to.equal(F(6));
    await expect(c.connect(member1).voteRaiseMinDeposit(1, F(7)))
      .to.emit(c, "MinDepositRaised").withArgs(1, F(6), F(7));
    expect((await trip(c, 1)).minDeposit).to.equal(F(7));
  });

  it("ignores votes at or below the current minimum; a new vote replaces the old one", async () => {
    const { c, organizer, member1, member2 } = await partD();
    await c.connect(organizer).voteRaiseMinDeposit(1, F(5));
    await c.connect(member1).voteRaiseMinDeposit(1, F(5)); // → 5
    // The organizer's 5 no longer counts toward a raise above 5
    await expect(c.connect(member2).voteRaiseMinDeposit(1, F(8)))
      .to.emit(c, "MinDepositVoteCast").withArgs(1, anyValue, F(8), 1, 2)
      .and.not.to.emit(c, "MinDepositRaised");
    // member2 changes their vote to 6; member1 agrees to 6
    await c.connect(member2).voteRaiseMinDeposit(1, F(6));
    await expect(c.connect(member1).voteRaiseMinDeposit(1, F(6)))
      .to.emit(c, "MinDepositRaised").withArgs(1, F(5), F(6));
  });

  it("a member who refuses can't block the raise", async () => {
    const { c, organizer, member1, member2, M2 } = await partD();
    // member2 votes the lowest possible raise and won't top up; the other two still pass 5
    await c.connect(member2).voteRaiseMinDeposit(1, F(3) + 1n);
    await c.connect(organizer).voteRaiseMinDeposit(1, F(5));
    await expect(c.connect(member1).voteRaiseMinDeposit(1, F(5)))
      .to.emit(c, "MinDepositRaised").withArgs(1, anyValue, F(5));
    expect((await info(c, 1, M2)).frozen).to.equal(true);
  });

  it("a frozen member can still log what they paid for others and dispute charges", async () => {
    const { c, organizer, member1, member2, ORG, M1, M2 } = await partD();
    await c.connect(organizer).voteRaiseMinDeposit(1, F(5));
    await c.connect(member1).voteRaiseMinDeposit(1, F(5));
    await c.connect(organizer).topUp(1, { value: F(2) });
    await c.connect(member1).topUp(1, { value: F(2) });
    await c.connect(member2).addExpense(1, F(2), [ORG, M1], "Gas I paid for");
    expect((await info(c, 1, M2)).paid).to.equal(F(2));
    await expect(c.connect(member2).addExpense(1, F(3), [ORG, M1, M2], "incl. me"))
      .to.be.revertedWithCustomError(c, "MemberFrozen").withArgs(M2, F(2));
    await expect(c.connect(member2).disputeExpense(1, 1)).to.emit(c, "ExpenseDisputed");
  });

  it("raising doesn't touch existing charges or votes to settle", async () => {
    const { c, organizer, member1, ORG, M1, M2 } = await partD();
    const before = await Promise.all([ORG, M1, M2].map((w) => info(c, 1, w)));
    await c.connect(organizer).voteToSettle(1);
    await c.connect(organizer).voteRaiseMinDeposit(1, F(5));
    await c.connect(member1).voteRaiseMinDeposit(1, F(5));
    const after = await Promise.all([ORG, M1, M2].map((w) => info(c, 1, w)));
    for (let i = 0; i < 3; i++) {
      expect(after[i].share).to.equal(before[i].share);
      expect(after[i].payout).to.equal(before[i].payout);
    }
    expect((await c.getSettlementInfo(1))[1]).to.equal(1n);
  });

  it("can't vote after settlement", async () => {
    const { c, organizer, member1 } = await partD();
    await c.connect(organizer).voteToSettle(1);
    await c.connect(member1).voteToSettle(1);
    await expect(c.connect(organizer).voteRaiseMinDeposit(1, F(5))).to.be.revertedWithCustomError(c, "TripNotOpen");
  });

  it("not-yet-joined invitees can't vote and don't count", async () => {
    const { c, member3, M3 } = await partD();
    await expect(c.connect(member3).voteRaiseMinDeposit(1, F(5)))
      .to.be.revertedWithCustomError(c, "NotAMember").withArgs(M3);
  });

  it("works for a full 64-member trip (gas stays reasonable)", async () => {
    const { c, organizer } = await loadFixture(deploy);
    const signers = (await ethers.getSigners()).slice(0, 64);
    expect(signers.length).to.equal(64);
    const others = signers.slice(1).map((s) => s.address);
    await c.connect(organizer).createTrip("big", others, 64, DAY, { value: 2 });
    for (const s of signers.slice(1)) await c.connect(s).joinTrip(1, { value: 2 });
    let receipt;
    for (let i = 0; i < 33; i++) {
      receipt = await (await c.connect(signers[i]).voteRaiseMinDeposit(1, 10 + i)).wait();
    }
    // 33 votes of 10..42 → the 33rd-largest is 10
    expect((await trip(c, 1)).minDeposit).to.equal(10n);
    expect(receipt.gasUsed).to.be.lt(1_000_000n);
  });
});

describe("Payout safety", () => {
  it("a member who can't receive ETH gets TransferFailed and blocks nobody else", async () => {
    const { c, organizer, member1, ORG, M1 } = await loadFixture(deploy);
    const bad = await ethers.deployContract("RejectingMember", [await c.getAddress()], { value: F(5) });
    const badAddr = await bad.getAddress();
    await c.connect(organizer).createTrip("t", [M1, badAddr], F(10), DAY, { value: F(4) });
    await c.connect(member1).joinTrip(1, { value: F(4) });
    await bad.join(1, F(4));
    await c.connect(organizer).voteToSettle(1);
    await c.connect(member1).voteToSettle(1);
    await expect(bad.withdraw(1)).to.be.revertedWithCustomError(c, "TransferFailed");
    await expect(c.connect(organizer).withdraw(1)).to.emit(c, "Withdrawn").withArgs(1, ORG, F(4));
    await expect(c.connect(member1).withdraw(1)).to.emit(c, "Withdrawn").withArgs(1, M1, F(4));
    expect((await info(c, 1, badAddr)).withdrawn).to.equal(false); // the failed attempt rolled back, so it can retry later
  });
});

describe("Invariant: random trips always balance and empty out", () => {
  it("payouts sum to deposits across 30 random trips", async () => {
    const { c } = await loadFixture(deploy);
    const signers = (await ethers.getSigners()).slice(0, 6);
    let seed = 12345;
    const rand = (n) => { seed = (seed * 1103515245 + 12345) % 2 ** 31; return Math.floor((seed / 2 ** 31) * n); }; // high bits (an LCG's low bits cycle)
    const ok = { topUp: 0, raised: 0, removed: 0, added: 0, frozenBlocked: 0 };

    for (let t = 1; t <= 30; t++) {
      const n = 2 + rand(5);
      const group = signers.slice(0, n);
      const addrs = group.map((s) => s.address);
      await c.connect(group[0]).createTrip("r", addrs.slice(1), F(10), DAY, { value: F(10) });
      for (const s of group.slice(1)) await c.connect(s).joinTrip(t, { value: F(6 + rand(10)) });

      for (let k = 0; k < 16; k++) {
        const payer = group[rand(n)];
        const action = rand(8);
        try {
          if (action === 0) { await c.connect(payer).topUp(t, { value: F(1 + rand(3)) }); ok.topUp++; }
          else if (action === 1 || action === 2) {
            const before = (await trip(c, t)).minDeposit;
            await c.connect(payer).voteRaiseMinDeposit(t, before + F(4 + rand(2)));
            if ((await trip(c, t)).minDeposit > before) ok.raised++;
          }
          else if (action === 3 && (await trip(c, t)).expenseCount > 0n) {
            await c.connect(payer).removeExpense(t, 1 + rand(Number((await trip(c, t)).expenseCount))); ok.removed++;
          }
          else {
            const parts = addrs.filter(() => rand(2) === 0);
            if (parts.length) { await c.connect(payer).addExpense(t, F(1 + rand(8)), parts, "x"); ok.added++; }
          }
        } catch (e) {
          // Only the reverts the rules call for are allowed here.
          const allowed = ["MemberFrozen", "InsufficientDeposit", "NotPayer", "ExpenseNotActive"];
          expect(allowed.some((name) => String(e.message).includes(name)), e.message).to.equal(true);
          if (String(e.message).includes("MemberFrozen")) ok.frozenBlocked++;
        }
      }
      await expectBooksBalance(c, t, addrs);
      for (const s of group) { try { await c.connect(s).voteToSettle(t); } catch (e) {} }
      for (const s of group) { try { await c.connect(s).withdraw(t); } catch (e) {} }
      expect((await trip(c, t)).pot).to.equal(0n);
    }
    expect(await ethers.provider.getBalance(await c.getAddress())).to.equal(0n);
    // Make sure the random walk actually exercised every path, not just reverts.
    for (const [k, v] of Object.entries(ok)) expect(v, k).to.be.greaterThan(3);
  });
});
