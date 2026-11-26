# Web3 Security Research & Foundry PoC Portfolio

**Researcher:** Svyatoslav (`suslic21`)  
**Availability:** Async / Task-based Contractor, Junior/Associate Security Auditor, Triage & Contest Reviewer (text-only / GitHub / Telegram)  
**Contact:** Telegram [@Suslic210311](https://t.me/Suslic210311)

---

## Focus Areas
- **DeFi Strategy Vaults & Accounting:** Cross-chain AUM synchronization, ERC-4626 share pricing, fee/slippage delta checks, bad debt handling.
- **DEX Routing, AMM Hooks & Bridges:** Arbitrage/reentrancy vectors across decoupled router/bridge contracts (`Across`, `CCTP`, `LayerZero`), Uniswap v4 hooks.
- **Signatures & Access Control:** EIP-712 / EIP-2612 / ERC-1271 signature scoping, Merkle-verified instruction execution, privilege separation.
- **Reproducible Verification:** Self-contained `Foundry` (`forge test`) exploit + remediation test suites.

---

## Live Bug Bounty Track Record (NDA-Compliant)
- **Cantina:** 2 active submissions currently in triage (`OKX Labs`), plus a validated `Duplicate` on a live bounty (details withheld per coordinated disclosure rules).

---

## Public Foundry PoC Reproductions (`0` Live Disclosures)
All reproductions below are standalone minimal models of **publicly disclosed and already-patched** DeFi vulnerability patterns (inspired by public post-fix audit disclosures such as *ChainSecurity / Makina Core* public reports), written to demonstrate end-to-end exploit reproduction and remediation verification.

| # | Pattern / Vulnerability Class | Impact | PoC Contract | Test Suite |
|---|---|---|---|---|
| 01 | **Cross-Contract Reentrancy During Swap / Bridge Settlement** | Up to 50% AUM swap slippage masked by mid-tx bridged inflow | [Case01_CrossContractSlippageBypass.sol](src/Case01_CrossContractSlippageBypass.sol) | [Case01_CrossContractSlippageBypass.t.sol](test/Case01_CrossContractSlippageBypass.t.sol) |
| 02 | **Accounting Reentrancy Resets Before/After Delta to Zero** | Unbacked debt / slippage check bypassed completely | [Case02_AccountingReentrancyZeroDelta.sol](src/Case02_AccountingReentrancyZeroDelta.sol) | [Case02_AccountingReentrancyZeroDelta.t.sol](test/Case02_AccountingReentrancyZeroDelta.t.sol) |
| 03 | **Unscoped ERC-1271 Signature Delegation (`EIP-2612` Permit Drain)** | Off-chain permit bypasses on-chain strategy instruction bounds | [Case03_Erc1271PermitDrain.sol](src/Case03_Erc1271PermitDrain.sol) | [Case03_Erc1271PermitDrain.t.sol](test/Case03_Erc1271PermitDrain.t.sol) |

---

## Quick Start

Zero external dependencies are required — run directly with Foundry:

```bash
git clone https://github.com/suslic21/web3-security-portfolio.git
cd web3-security-portfolio
forge test -vv
```

Each case includes both:
- `test_Exploit_*`: reproduces the vulnerability against the unpatched logic.
- `test_Fix_*`: verifies the remediation blocks the exploit path.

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
