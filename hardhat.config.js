// Hardhat is only used for the automated tests. The team still compiles and deploys in Remix
// (see demo/REMIX_GUIDE.md and tests/TEST_PLAN.md).
require("@nomicfoundation/hardhat-toolbox");

module.exports = {
  solidity: {
    version: process.env.SOLC_VERSION || "0.8.20",   // the lowest version the contract supports
    settings: {
      optimizer: { enabled: process.env.SPLITLOCK_OPTIMIZER !== "off", runs: Number(process.env.SPLITLOCK_RUNS || 200) },
      ...(process.env.SPLITLOCK_EVM ? { evmVersion: process.env.SPLITLOCK_EVM } : {}),   // e.g. cancun/prague, to match Remix's default
    },
  },
  paths: { tests: "./tests" },
  networks: { hardhat: { accounts: { count: 64 } } },   // the 64-member test needs 64 wallets
  gasReporter: {
    enabled: process.env.REPORT_GAS === "true",
    outputFile: process.env.REPORT_GAS_FILE,
    noColors: !!process.env.REPORT_GAS_FILE,
  },
};
