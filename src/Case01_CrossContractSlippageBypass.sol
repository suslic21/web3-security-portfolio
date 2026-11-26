// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockToken} from "./MockToken.sol";

interface ICallbackRouter {
    function executeSwap(address routerTarget, bytes calldata payload, uint256 expectedMinOut) external;
}

/// @title Case 01 — Cross-Contract Reentrancy During Swap / Bridge Settlement
/// @notice Minimal standalone reproduction of cross-contract balance-delta slippage bypass:
///         a Vault (`Caliber` pattern) checks `tokenOut.balanceOf(vault) - balBefore >= minOut`,
///         while a separate `BridgeMailbox` contract holds incoming bridged `tokenOut` and transfers
///         it into the Vault via `claimToVault()`. Even if both contracts use independent `nonReentrant`
///         locks, a rogue callback during `swap()` can trigger `BridgeMailbox.claimToVault()` so the
///         bridged inflow masks swap slippage (up to 50% AUM stolen per swap).
contract BridgeMailbox {
    MockToken public immutable tokenOut;
    address public vault;
    uint256 public pendingBridgeAmount;
    bool private _locked;

    error Reentrant();
    error NothingPending();
    error VaultIsBusy();

    modifier nonReentrant() {
        if (_locked) revert Reentrant();
        _locked = true;
        _;
        _locked = false;
    }

    constructor(MockToken _tokenOut) {
        tokenOut = _tokenOut;
    }

    function setVault(address _vault) external {
        vault = _vault;
    }

    function stageIncomingBridge(uint256 amount) external {
        pendingBridgeAmount += amount;
    }

    /// @dev Vulnerable: uses its own lock, does NOT check whether Vault is mid-execution.
    function claimToVaultVulnerable() external nonReentrant {
        uint256 amt = pendingBridgeAmount;
        if (amt == 0) revert NothingPending();
        pendingBridgeAmount = 0;
        tokenOut.transfer(vault, amt);
    }

    /// @dev Fixed: blocks bridge inflows while the Vault execution lock is active.
    function claimToVaultFixed() external nonReentrant {
        if (ExecutionVault(vault).isLocked()) revert VaultIsBusy();
        uint256 amt = pendingBridgeAmount;
        if (amt == 0) revert NothingPending();
        pendingBridgeAmount = 0;
        tokenOut.transfer(vault, amt);
    }
}

contract ExecutionVault {
    MockToken public immutable tokenIn;
    MockToken public immutable tokenOut;
    address public operator;
    bool public isLocked;

    error Unauthorized();
    error SlippageExceeded();
    error Reentrant();

    modifier nonReentrant() {
        if (isLocked) revert Reentrant();
        isLocked = true;
        _;
        isLocked = false;
    }

    constructor(MockToken _tokenIn, MockToken _tokenOut, address _operator) {
        tokenIn = _tokenIn;
        tokenOut = _tokenOut;
        operator = _operator;
    }

    function swapWithBalanceDeltaCheck(address pool, bytes calldata data, uint256 amountIn, uint256 minOut)
        external
        nonReentrant
    {
        if (msg.sender != operator) revert Unauthorized();

        uint256 outBefore = tokenOut.balanceOf(address(this));
        tokenIn.transfer(pool, amountIn);
        (bool ok,) = pool.call(data);
        require(ok, "pool call failed");
        uint256 received = tokenOut.balanceOf(address(this)) - outBefore;

        if (received < minOut) revert SlippageExceeded();
    }
}
