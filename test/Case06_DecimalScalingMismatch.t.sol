// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MiniTest} from "./utils/MiniTest.sol";
import {CollateralAdmissionEngine} from "../src/Case06_DecimalScalingMismatch.sol";

contract Case06_DecimalScalingMismatchTest is MiniTest {
    CollateralAdmissionEngine engine;

    function setUp() public {
        engine = new CollateralAdmissionEngine();
    }

    function test_Exploit_DecimalMismatchLetsOneDollarBackHugeDebt() public view {
        // Collateral: 1 unit of an 18-decimal token priced at $1.00 (1e18 WAD)
        uint256 collateralAmt = 1e18;
        uint8 collateralDecimals = 18;
        uint256 priceWad = 1e18; // $1.00

        // Attacker borrows 100,000 USDC (6 decimals -> 100_000e6 = 1e11) against $1 collateral!
        // Because vulnerable check compares 1e11 <= 0.8e18, it admits an uncollateralized $100k debt.
        uint256 debtAmtUsdc = 100_000e6;
        uint8 debtDecimals = 6;

        engine.borrowVulnerable(collateralAmt, collateralDecimals, priceWad, debtAmtUsdc, debtDecimals);
    }

    function test_Fix_NormalizedWadComparisonRejectsUnbackedBorrow() public {
        uint256 collateralAmt = 1e18; // $1.00
        uint8 collateralDecimals = 18;
        uint256 priceWad = 1e18;

        uint256 debtAmtUsdc = 100_000e6; // $100,000
        uint8 debtDecimals = 6;

        vm.expectRevert(CollateralAdmissionEngine.InsufficientCollateral.selector);
        engine.borrowFixed(collateralAmt, collateralDecimals, priceWad, debtAmtUsdc, debtDecimals);

        // Borrowing $0.80 USDC (800_000 wei) against $1.00 collateral succeeds cleanly at 80% LTV
        engine.borrowFixed(collateralAmt, collateralDecimals, priceWad, 800_000, debtDecimals);
    }
}
