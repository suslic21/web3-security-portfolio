// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockToken} from "./MockToken.sol";

/// @title Case 09 — Uncapped Liquidation Bonus & Bad-Debt Insolvency Drain
/// @notice Minimal standalone model of a margin/lending pool where an underwater position
///         (`collateralValue < debt`) pays an uncapped liquidation bonus directly out of pooled liquidity
///         and leaves unbacked debt without bad-debt realization, allowing risk-free LP extraction.
contract MarginPoolBase {
    MockToken public immutable collateralToken;
    MockToken public immutable debtToken;

    uint256 public constant PRICE_PRECISION = 1e18;
    uint256 public constant MAX_BPS = 10_000;
    uint256 public constant LIQ_BONUS_BPS = 1_000; // 10% liquidation bonus
    uint256 public constant LIQ_THRESHOLD_BPS = 8_500; // 85% LTV liquidation threshold

    uint256 public collateralPrice = 1e18; // 1 collateral = 1 debt initially
    uint256 public totalBadDebt;

    mapping(address => uint256) public userCollateral;
    mapping(address => uint256) public userDebt;
    mapping(address => uint256) public lpDebtDeposits;
    uint256 public totalLpDebt;

    constructor(MockToken _collateralToken, MockToken _debtToken) {
        collateralToken = _collateralToken;
        debtToken = _debtToken;
    }

    function setCollateralPrice(uint256 newPrice) external {
        collateralPrice = newPrice;
    }

    function provideLiquidity(uint256 amount) external {
        debtToken.transferFrom(msg.sender, address(this), amount);
        lpDebtDeposits[msg.sender] += amount;
        totalLpDebt += amount;
    }

    function depositAndBorrow(uint256 collAmount, uint256 borrowAmount) external {
        collateralToken.transferFrom(msg.sender, address(this), collAmount);
        userCollateral[msg.sender] += collAmount;
        userDebt[msg.sender] += borrowAmount;

        // Allow up to 90% initial borrow for deterministic test setup
        uint256 collValue = (userCollateral[msg.sender] * collateralPrice) / PRICE_PRECISION;
        require(userDebt[msg.sender] * MAX_BPS <= collValue * 9_000, "Exceeds initial LTV");

        debtToken.transfer(msg.sender, borrowAmount);
    }

    function isLiquidatable(address user) public view returns (bool) {
        uint256 collValue = (userCollateral[user] * collateralPrice) / PRICE_PRECISION;
        return userDebt[user] * MAX_BPS > collValue * LIQ_THRESHOLD_BPS;
    }
}

contract VulnerableMarginPool is MarginPoolBase {
    constructor(MockToken _collateralToken, MockToken _debtToken) MarginPoolBase(_collateralToken, _debtToken) {}

    /// @notice BUG: Computes seize = repay * (1 + bonus) / price without capping against `userCollateral[user]`
    ///         and transfers from shared pool collateral reserves (other users' collateral) when underwater.
    function liquidate(address user, uint256 repayAmount) external {
        require(isLiquidatable(user), "Healthy position");
        require(repayAmount > 0 && repayAmount <= userDebt[user], "Invalid repay");

        debtToken.transferFrom(msg.sender, address(this), repayAmount);
        userDebt[user] -= repayAmount;

        uint256 seizeValueWithBonus = (repayAmount * (MAX_BPS + LIQ_BONUS_BPS)) / MAX_BPS;
        uint256 seizeCollateral = (seizeValueWithBonus * PRICE_PRECISION) / collateralPrice;

        // BUG: Clamps stored userCollateral to 0 if insufficient, yet transfers full `seizeCollateral`
        //      from pooled reserves — letting an underwater self-liquidator extract other users' tokens!
        uint256 existing = userCollateral[user];
        userCollateral[user] = existing >= seizeCollateral ? existing - seizeCollateral : 0;

        collateralToken.transfer(msg.sender, seizeCollateral);
    }
}

contract FixedMarginPool is MarginPoolBase {
    constructor(MockToken _collateralToken, MockToken _debtToken) MarginPoolBase(_collateralToken, _debtToken) {}

    /// @notice FIX: Caps seized collateral strictly to `userCollateral[user]`, scales effective repaid debt
    ///         if collateral is exhausted, and accounts for residual bad debt explicitly.
    function liquidate(address user, uint256 repayAmount) external {
        require(isLiquidatable(user), "Healthy position");
        uint256 debt = userDebt[user];
        uint256 availableColl = userCollateral[user];
        require(repayAmount > 0 && repayAmount <= debt, "Invalid repay");

        uint256 rawSeize = (((repayAmount * (MAX_BPS + LIQ_BONUS_BPS)) / MAX_BPS) * PRICE_PRECISION) / collateralPrice;
        uint256 seizeCollateral;
        uint256 actualRepay;

        if (rawSeize > availableColl) {
            seizeCollateral = availableColl;
            // Pro-rate repay so liquidator only covers collateral backed at bonus ratio
            uint256 maxBackedValue = (availableColl * collateralPrice) / PRICE_PRECISION;
            actualRepay = (maxBackedValue * MAX_BPS) / (MAX_BPS + LIQ_BONUS_BPS);
            if (actualRepay > debt) actualRepay = debt;
        } else {
            seizeCollateral = rawSeize;
            actualRepay = repayAmount;
        }

        if (actualRepay > 0) {
            debtToken.transferFrom(msg.sender, address(this), actualRepay);
        }
        userDebt[user] = debt - actualRepay;
        userCollateral[user] = availableColl - seizeCollateral;

        if (seizeCollateral > 0) {
            collateralToken.transfer(msg.sender, seizeCollateral);
        }

        // Realize bad debt once all collateral is depleted
        if (userCollateral[user] == 0 && userDebt[user] > 0) {
            totalBadDebt += userDebt[user];
            userDebt[user] = 0;
        }
    }
}
