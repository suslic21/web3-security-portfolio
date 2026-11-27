# Web3 Security Research & Foundry PoC Portfolio

**Researcher:** Svyatoslav (`suslic21`)  
**Role Focus:** Async / Task-Based Smart Contract Security Researcher & Auditor (Solidity, Foundry, TypeScript; GitHub / Telegram — text-first / deadline-based)  
**Contact:** Telegram [@Suslic210311](https://t.me/Suslic210311)

---

## Verified Bug Bounty Track Record (NDA-Compliant)
- **dYdX Bug Bounty (Cantina):** Validated **Critical**-severity `Duplicate` (`v4-chain` protocol, Finding `#1190`, Nov 2026 — technical details withheld per coordinated disclosure)
- **OKX Labs (Cantina):** 2 active submissions currently in triage (`#648`, `#650`)
- **Phantom (Cantina):** Validated `Duplicate` on a live bounty (details withheld per disclosure policy)

---

## Core Focus Areas & Multi-Stack Verification
- **Perps, Orderbooks & Lending Math:** Quantum/decimal normalization, collateralization invariants, bad-debt & liquidation caps (`Solidity`, `Go`).
- **DeFi Strategy Vaults & Cross-Chain Accounting:** Hub-and-spoke AUM snapshots, ERC-4626 share pricing, virtual offsets, bridge settlement, **Foundry Stateful Handler Invariant Fuzzing**.
- **DEX Routing, AMM Hooks & Reentrancy:** Cross-contract balance-delta inflation, Uniswap v4 hooks, adapter/swap slippage bypasses.
- **Signatures & SDK Security (`TypeScript` / `Node.js` / `Solidity`):** EIP-712 `domain.chainId` validation, EIP-2612 / ERC-1271 scoping, Merkle-whitelisted execution.
- **Sample Audit Deliverable:** See [docs/PUBLIC_AUDIT_SAMPLE.md](docs/PUBLIC_AUDIT_SAMPLE.md) for a commercial-format security review sample (architecture, trust boundaries, invariants, findings).

---

## Public PoC & Invariant Test Suites (`9` Foundry Suites / `17` Tests + Node.js Test)
All reproductions below are standalone minimal models of **publicly disclosed, patched, or standard DeFi/Web3 vulnerability classes** (inspired by public post-fix audit disclosures such as *ChainSecurity / OpenZeppelin* public reports), engineered to prove both the exploit path and remediation without exposing any undisclosed bounty targets.

| # | Vulnerability Class / Suite | Impact / Coverage | Implementation | Test Suite |
|---|---|---|---|---|
| 01 | **Cross-Contract Reentrancy During Swap / Bridge Settlement** | Up to 50% AUM swap slippage masked by mid-tx bridged inflow | [Case01_CrossContractSlippageBypass.sol](src/Case01_CrossContractSlippageBypass.sol) | [Case01_CrossContractSlippageBypass.t.sol](test/Case01_CrossContractSlippageBypass.t.sol) |
| 02 | **Accounting Reentrancy Resets Before/After Delta to Zero** | Unbacked debt / slippage check bypassed completely | [Case02_AccountingReentrancyZeroDelta.sol](src/Case02_AccountingReentrancyZeroDelta.sol) | [Case02_AccountingReentrancyZeroDelta.t.sol](test/Case02_AccountingReentrancyZeroDelta.t.sol) |
| 03 | **Unscoped ERC-1271 Signature Delegation (`EIP-2612` Permit Drain)** | Off-chain permit bypasses on-chain strategy instruction bounds | [Case03_Erc1271PermitDrain.sol](src/Case03_Erc1271PermitDrain.sol) | [Case03_Erc1271PermitDrain.t.sol](test/Case03_Erc1271PermitDrain.t.sol) |
| 04 | **ERC-4626 First-Depositor Share Inflation via Donation** | First depositor rounds victim shares to `0` and steals deposit | [Case04_VaultShareInflation.sol](src/Case04_VaultShareInflation.sol) | [Case04_VaultShareInflation.t.sol](test/Case04_VaultShareInflation.t.sol) |
| 05 | **Cross-Chain Snapshot Overwrite on Same-Timestamp L2 Blocks** | Older block's higher AUM overwrites drawdown within same second | [Case05_StaleSnapshotOverwrite.sol](src/Case05_StaleSnapshotOverwrite.sol) | [Case05_StaleSnapshotOverwrite.t.sol](test/Case05_StaleSnapshotOverwrite.t.sol) |
| 06 | **Token Decimal Scaling Mismatch in Collateral Admission** | `$1` of 18-dec collateral backs `$100k+` of 6-dec debt | [Case06_DecimalScalingMismatch.sol](src/Case06_DecimalScalingMismatch.sol) | [Case06_DecimalScalingMismatch.t.sol](test/Case06_DecimalScalingMismatch.t.sol) |
| 07 | **Stateful Vault Solvency & Performance Fee Invariant Fuzzing** | `256` runs / `128,000` randomized handler calls (`0` reverts) | [Case07_VaultStatefulInvariant.sol](src/Case07_VaultStatefulInvariant.sol) | [Case07_VaultStatefulInvariant.t.sol](test/Case07_VaultStatefulInvariant.t.sol) |
| 08 | **Multi-Stack (`Node.js` / `TS`): EIP-712 `chainId` Domain Scoping** | Arbitrum-configured signer blindly signs Mainnet ERC-2612 Permit | — | [eip712_domain_scope.test.mjs](multi-stack/eip712_domain_scope.test.mjs) |
| 09 | **Uncapped Liquidation Bonus & Bad-Debt Insolvency Drain** | Underwater self-liquidation drains pooled LP collateral | [Case09_LiquidationBadDebtDrain.sol](src/Case09_LiquidationBadDebtDrain.sol) | [Case09_LiquidationBadDebtDrain.t.sol](test/Case09_LiquidationBadDebtDrain.t.sol) |
| 10 | **AMM Spot Reserve Oracle Manipulation Draining Lending Pool** | Single-tx spot spike inflates collateral `9x` to drain pool | [Case10_OracleReserveManipulation.sol](src/Case10_OracleReserveManipulation.sol) | [Case10_OracleReserveManipulation.t.sol](test/Case10_OracleReserveManipulation.t.sol) |

---

## Quick Start

Zero external dependencies are required — run directly with Foundry and Node.js:

```bash
git clone https://github.com/suslic21/web3-security-portfolio.git
cd web3-security-portfolio

# Run all 9 Foundry suites (16 unit exploit/fix tests + 128,000 stateful invariant fuzz calls)
forge test -vv

# Run Node.js EIP-712 domain-scoping security test
node --test multi-stack/eip712_domain_scope.test.mjs
```

---

## Case Summaries

### 01. Cross-Contract Reentrancy Masks Swap Slippage
- **Root Cause:** An execution vault enforces `tokenOut.balanceOf(vault) - outBefore >= minOut`, while a separate `BridgeMailbox` contract settles incoming bridged `tokenOut` into the vault using only its own local `nonReentrant` lock.
- **Attack Path:** During an arbitrary pool call inside `swap()`, a callback invokes `BridgeMailbox.claimToVault()`. Because the locks live on separate contracts, `tokenOut` arrives mid-swap, artificially inflating `outAfter - outBefore` and masking 100% swap slippage.
- **Fix:** Check vault execution lock state (`if (vault.isLocked()) revert`) inside cross-contract inflow paths or track explicit expected inflows separately from raw `balanceOf` deltas.

### 02. Accounting Helper Reentrancy Zeroes State Delta
- **Root Cause:** `manageBorrow()` runs `accountPosition()` before and after external protocol calls, validating `delta = after - before` against tokens received. Because `accountPosition()` lacks a reentrancy guard, a callback inside `borrow()` invokes `accountPosition()` right after debt increases.
- **Attack Path:** The intermediate `accountPosition()` call updates `recordedDebt` to the new post-borrow debt. When the outer `manageBorrow()` invokes `accountPosition()` at exit, `delta` evaluates to `0`, bypassing `UnbackedDebtIncrease()`.
- **Fix:** Gate accounting functions against reentrancy during active management flows and hold `debtBefore` in a local stack variable rather than re-reading mutated storage.

### 03. Unscoped ERC-1271 Delegation Enables EIP-2612 Permit Drain
- **Root Cause:** Delegating `IERC1271.isValidSignature(hash, sig)` directly to an operator EOA without domain/typehash scoping allows any `hash` signed by that operator to be accepted as a contract signature.
- **Attack Path:** An operator restricted on-chain by Merkle-whitelisted strategy instructions signs an off-chain `EIP-2612` `permit()` digest for USDC held by the vault and drains all vault tokens via `transferFrom()`.
- **Fix:** Remove unscoped operator ERC-1271 delegation or strictly restrict `isValidSignature` to explicitly on-chain-approved/domain-bound digests.

### 04. ERC-4626 First-Depositor Share Inflation
- **Root Cause:** Without virtual shares/assets offsets, `(assets * totalSupply) / totalAssets` rounds down to `0` shares whenever `totalAssets` is inflated above `assets * totalSupply` via a direct ERC-20 donation.
- **Attack Path:** An attacker deposits `1 wei`, transfers `100_000 USDC` directly to the vault, waits for a victim to deposit `99_999 USDC` (minting `0` shares), and redeems `1` share for all `199_999 USDC`.
- **Fix:** Apply ERC-4626 virtual shares/assets offsets (`+ 10**offset`, `+ 1`) so donating becomes exponentially unprofitable and never zeroes normal deposits.

### 05. Same-Timestamp Cross-Chain Snapshot Overwrite
- **Root Cause:** Accepting `snapshot.timestamp >= lastTimestamp` fails to order sequential L2 blocks mined within the same `block.timestamp`.
- **Attack Path:** Block `1001` reports an AUM drawdown (`600k`) at timestamp `T`; a relayer replays block `1000` (`1M` AUM) at the same timestamp `T`, overwriting real drawdown state and inflating share prices.
- **Fix:** Require strictly increasing `(timestamp, blockNumber)` tuples (`s.timestamp > prevTs || (s.timestamp == prevTs && s.blockNumber > prevBlk)`).

### 06. Decimal Scaling Mismatch in Collateral Admission
- **Root Cause:** Comparing WAD-normalized collateral value (`1e18`) directly against raw 6-decimal debt units introduces a `10^12` precision mismatch.
- **Attack Path:** Posting `$1` of 18-decimal collateral allows borrowing `$100,000+` (`100_000e6 = 1e11 < 0.8e18`) in 6-decimal USDC debt.
- **Fix:** Normalize both collateral and debt amounts to `1e18` WAD before enforcing LTV bounds.

### 07. Stateful Vault Solvency & Performance Fee Invariant Fuzzing
- **Focus:** Randomized multi-actor handler sequences (`actorDeposit`, `actorRedeem`, `accrueYield`, `triggerFeeMint`) over `256` runs / `128,000` calls verifying strict share conservation and asset solvency (`redeemableByAll <= totalAssets + 1`).

### 08. Multi-Stack EIP-712 `chainId` & `primaryType` Scoping (`Node.js`)
- **Root Cause:** Signing wallets/SDK clients without verifying `typedData.domain.chainId` against the configured EVM network ID lets an Arbitrum (`eip155:42161`) session sign an Ethereum Mainnet (`chainId: 1`) ERC-2612 Permit.
- **Fix:** Enforce exact `domain.chainId` match against `networkId` and allowlist `primaryType` before calling `signTypedData`.

### 09. Uncapped Liquidation Bonus & Bad-Debt Insolvency Drain
- **Root Cause:** Liquidating an underwater position (`collateralValue < debt`) computes `seizeCollateral` with a 10% liquidation bonus and clamps `userCollateral` to `0` while transferring full `seizeCollateral` out of shared pool reserves.
- **Attack Path:** An underwater borrower self-liquidates `90 USDC` debt at a `40%` collateral drop, extracting `165` collateral tokens (`65` tokens directly stolen from innocent depositors) while leaving unbacked debt.
- **Fix:** Cap `seizeCollateral <= userCollateral`, pro-rate effective `actualRepay` when collateral is exhausted, and explicitly write off residual `totalBadDebt`.

### 10. AMM Spot Reserve Oracle Manipulation Draining Lending Pool
- **Root Cause:** Pricing collateral directly via instantaneous constant-product AMM `reserveQuote / reserveBase` lets a single-transaction swap inflate collateral valuation.
- **Attack Path:** Flash-swapping `200k USDC` into a `100k / 100k` pool pushes spot price from `$1` to `$9`, allowing `30k` collateral to drain the entire `200k USDC` lending pool before unwinding the AMM swap.
- **Fix:** Enforce bounded spot-vs-TWAP deviation guards (`<= 5%`) and value collateral conservatively (`min(spot, twap)`).
