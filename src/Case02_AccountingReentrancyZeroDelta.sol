// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockToken} from "./MockToken.sol";

/// @title Case 02 — Reentrancy on Accounting Helper Resets Before/After Position Delta to Zero
/// @notice Minimal standalone reproduction of a missing reentrancy guard on `accountForPosition()`:
///         `managePosition()` records `lastValue = accountForPosition()`, invokes strategy execution,
///         then computes `change = accountForPosition() - lastValue`. If external execution reenters
///         `accountForPosition()` after mutating the position, the second `accountForPosition()`
///         overwrites `lastValue` to the post-mutation debt/value, yielding `change == 0` at exit and
///         bypassing `maxDelta` / unbacked-debt checks.
interface IPositionProtocol {
    function borrow(uint256 amount, address callbackTarget, bytes calldata callbackData) external;
    function debtOf(address account) external view returns (uint256);
}

contract StrategyVaultAccounting {
    MockToken public immutable asset;
    IPositionProtocol public immutable protocol;
    address public operator;
    uint256 public maxDebtGainBps = 100; // 1% tolerance
    uint256 public recordedDebt;
    bool private _managingLocked;

    error Unauthorized();
    error Reentrant();
    error UnbackedDebtIncrease();

    constructor(MockToken _asset, IPositionProtocol _protocol, address _operator) {
        asset = _asset;
        protocol = _protocol;
        operator = _operator;
    }

    /// @dev Vulnerable: missing `nonReentrant` / `_managingLocked` check!
    function accountPositionVulnerable() public returns (uint256 currentDebt, int256 delta) {
        currentDebt = protocol.debtOf(address(this));
        delta = int256(currentDebt) - int256(recordedDebt);
        recordedDebt = currentDebt;
    }

    /// @dev Fixed: prevents reentering accounting while `managePosition` is active.
    function accountPositionFixed() public returns (uint256 currentDebt, int256 delta) {
        if (_managingLocked) revert Reentrant();
        currentDebt = protocol.debtOf(address(this));
        delta = int256(currentDebt) - int256(recordedDebt);
        recordedDebt = currentDebt;
    }

    function manageBorrowVulnerable(uint256 borrowAmount, address callbackTarget, bytes calldata callbackData) external {
        if (msg.sender != operator) revert Unauthorized();
        _managingLocked = true;

        accountPositionVulnerable();
        uint256 balBefore = asset.balanceOf(address(this));

        protocol.borrow(borrowAmount, callbackTarget, callbackData);

        (, int256 delta) = accountPositionVulnerable();
        uint256 balAfter = asset.balanceOf(address(this));
        uint256 tokensReceived = balAfter > balBefore ? balAfter - balBefore : 0;

        // Enforces debt growth <= received tokens * (1 + maxDebtGainBps)
        if (delta > 0 && uint256(delta) > tokensReceived * (10_000 + maxDebtGainBps) / 10_000) {
            revert UnbackedDebtIncrease();
        }
        _managingLocked = false;
    }

    function manageBorrowFixed(uint256 borrowAmount, address callbackTarget, bytes calldata callbackData) external {
        if (msg.sender != operator) revert Unauthorized();
        _managingLocked = true;

        uint256 debtBefore = protocol.debtOf(address(this));
        recordedDebt = debtBefore;
        uint256 balBefore = asset.balanceOf(address(this));

        protocol.borrow(borrowAmount, callbackTarget, callbackData);

        uint256 debtAfter = protocol.debtOf(address(this));
        int256 delta = int256(debtAfter) - int256(debtBefore);
        recordedDebt = debtAfter;

        uint256 balAfter = asset.balanceOf(address(this));
        uint256 tokensReceived = balAfter > balBefore ? balAfter - balBefore : 0;

        if (delta > 0 && uint256(delta) > tokensReceived * (10_000 + maxDebtGainBps) / 10_000) {
            revert UnbackedDebtIncrease();
        }
        _managingLocked = false;
    }
}
