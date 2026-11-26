# Independent Security Review Sample — Cross-Chain Strategy Vault Architecture

> **Disclaimer:** This is a commercial-format sample security review prepared for portfolio demonstration, based strictly on **publicly available, post-fix protocol specifications and published audit disclosures** (*Makina Core* public repository & public audit PDFs). No undisclosed or live bounty vulnerabilities are included.

---

## 1. Review Summary

| Attribute | Value |
|---|---|
| **Reviewer** | Svyatoslav (`suslic21`) — Async / Deadline-Based Security Auditor |
| **Target Class** | Cross-Chain Hub-and-Spoke Strategy Vault (`Machine`, `Caliber`, `CaliberMailbox`, `BridgeAdapter`) |
| **Verification Stack** | Manual Code Review, Threat Modeling, Invariant Analysis, Foundry PoCs (`forge test`) |
| **Deliverables Demonstrated** | Architecture & Trust Boundary Map, Core Invariants, Verified Exploit PoCs + Patch Checks |

---

## 2. System Architecture & Trust Boundaries

```text
                       [ Depositors / Redeemers ]
                                   │
                                   ▼
 ┌───────────────────────────────────────────────────────────────────┐
 │                         HUB CHAIN (Machine)                       │
 │  • Share accounting (`convertToShares` / `convertToAssets`)       │
 │  • Global AUM aggregation (`MachineUtils._getTotalAum`)           │
 │  • CRE Snapshot consumer (`onReport` + `workflowId` auth)         │
 └──────────────┬───────────────────────────────────────┬────────────┘
                │ (Hub direct transfer)                 │ (Across / CCTP / LZ v2)
                ▼                                       ▼
      ┌──────────────────┐                    ┌──────────────────┐
      │   Hub Caliber    │                    │  BridgeAdapter   │
      │ • Weiroll VM     │                    │ • Expected msgs  │
      │ • Merkle root    │                    │ • Loss bps cap   │
      └──────────────────┘                    └────────┬─────────┘
                                                       │
 - - - - - - - - - - - - - Cross-Chain - - - - - - - - ┼ - - - - - - - - - -
                                                       ▼
      ┌──────────────────┐                    ┌──────────────────┐
      │  Spoke Caliber   │◄──────────────────►│  CaliberMailbox  │
      │ • Debt & LP pos  │                    │ • BridgesIn/Out  │
      └──────────────────┘                    └──────────────────┘
```

### Trust Assumptions Audited
- **SecurityCouncil / Timelock:** Fully trusted for emergency recovery (`setRecoveryMode`, `resetBridgingState`, proxy upgrades).
- **RiskManager:** Trusted to curate Merkle-whitelisted Weiroll instructions (`_allowedInstrRoot`).
- **Operator / Mechanic:** Semi-trusted execution bot — **must not** be able to bypass on-chain slippage bounds, inflate AUM/share price, or exfiltrate funds outside whitelisted strategies.
- **Permissionless Actors:** When `restrictedAccountingMode == false`, arbitrary callers may invoke `accountForPosition()` and `updateTotalAum()`, requiring strict reentrancy and monotonic snapshot invariants.

---

## 3. Core Protocol Invariants

1. **Invariant I1 (Conservation Across In-Flight Bridges):**  
   Every unit of liquidity moving between `Machine` and `CaliberMailbox` must be counted **once and only once** (`machineBridgesOut - caliberBridgesIn` on outbound; `caliberBridgesOut - machineBridgesIn` on inbound). An inbound bridge claim must never mask a swap or position loss.
2. **Invariant I2 (Bounded Operator Loss per Execution):**  
   `Caliber.managePosition()` and `Caliber.swap()` must strictly measure the net delta introduced by the operation itself; external callbacks may never mutate baseline storage mid-flight.
3. **Invariant I3 (Monotonic Cross-Chain Snapshot Progression):**  
   Accepted spoke snapshots must strictly advance `(blockTime, blockNumber)` so sub-second L2 timestamps cannot allow stale high-AUM state to overwrite real drawdowns.
4. **Invariant I4 (Vault Solvency & Virtual Offset Protection):**  
   `totalAssets` must cover redeemable user & fee shares across arbitrary sequences of deposits, withdrawals, yield accrual, and performance-fee dilution.

---

## 4. Sample Findings (Public Post-Fix Reproductions)

### [HIGH-01] Cross-Contract Reentrancy Masks Swap Slippage via Bridge Settlement
- **Pattern Reference:** Separate `ExecutionVault` (`swap`) and `BridgeMailbox` (`claim`) contracts holding independent `nonReentrant` locks (`CS-MACO-001` class).
- **Root Cause:** `swap()` measures slippage via `tokenOut.balanceOf(vault) - outBefore`. A rogue token/pool callback during execution calls `BridgeMailbox.claimToVault()`, transferring pre-bridged `tokenOut` into the vault and inflating the apparent swap output.
- **Impact:** A malicious or compromised operator can drain up to 50% of vault AUM in a single swap while passing `minOut` checks.
- **Remediation:** Enforce a shared cross-contract lock check (`if (vault.isLocked()) revert`) before settling bridged inflows into the execution vault.
- **Verified PoC:** [`test/Case01_CrossContractSlippageBypass.t.sol`](../test/Case01_CrossContractSlippageBypass.t.sol)

### [MEDIUM-01] Missing Reentrancy Guard on Position Accounting Zeroes State Delta
- **Pattern Reference:** Before/after state comparison in strategy management (`CS-MACO-005` class).
- **Root Cause:** `manageBorrow()` invokes `accountPosition()` before and after external protocol calls. Because `accountPosition()` lacks a reentrancy lock, an external callback reenters `accountPosition()` after debt increases, overwriting `recordedDebt` and forcing final `delta == 0`.
- **Impact:** Unbacked debt creation / arbitrary slippage bypass.
- **Remediation:** Block reentrant calls into `accountPosition()` while `manageBorrow()` is active and retain pre-execution values on stack.
- **Verified PoC:** [`test/Case02_AccountingReentrancyZeroDelta.t.sol`](../test/Case02_AccountingReentrancyZeroDelta.t.sol)

### [HIGH-02] Unscoped ERC-1271 Signature Delegation Exposes ERC-20 Permit Drain
- **Pattern Reference:** Vault ERC-1271 delegation directly to operator EOA (`CS-MACO-029` class).
- **Root Cause:** `isValidSignature(hash, sig)` accepts any ECDSA signature from the operator without validating EIP-712 domain or struct typehash.
- **Impact:** Operator signs an off-chain `EIP-2612` `permit()` digest for vault-held USDC, bypassing all on-chain Merkle instruction controls.
- **Remediation:** Remove unscoped operator ERC-1271 delegation or bind verification strictly to on-chain governance-approved digests.
- **Verified PoC:** [`test/Case03_Erc1271PermitDrain.t.sol`](../test/Case03_Erc1271PermitDrain.t.sol)

---

## 5. Verification Output

All sample findings and stateful invariants are backed by executable Foundry suites (`forge test -vv`) and a standalone Node.js EIP-712 domain validation test:
- Unit & Fix Verification: `Case01`–`Case06` (`12` tests)
- Stateful Invariant Fuzzing: `Case07_VaultStatefulInvariantTest` (`invariant_VaultAlwaysCoversTotalSharesAndBalances`)
- Multi-Stack JS/TS EIP-712 Scope Check: `multi-stack/eip712_domain_scope.test.mjs`
