// Hardhat runs the automated tests and gas measurements. Deployment uses Remix (see demo/REMIX_GUIDE.md).
// Compiler defaults match Remix's; override with SOLC_VERSION, SPLITLOCK_EVM, SPLITLOCK_OPTIMIZER=off, SPLITLOCK_RUNS.
require("@nomicfoundation/hardhat-toolbox");

module.exports = {
  solidity: {
    version: process.env.SOLC_VERSION || "0.8.34",   // Remix's default compiler (the contract supports 0.8.20+)
    settings: {
      optimizer: { enabled: process.env.SPLITLOCK_OPTIMIZER !== "off", runs: Number(process.env.SPLITLOCK_RUNS || 200) },
      evmVersion: process.env.SPLITLOCK_EVM || "osaka",   // Remix's default EVM for 0.8.34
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
