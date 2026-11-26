// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title Case 06 — Token Decimal / Unit Scaling Mismatch in Collateral Admission
/// @notice Standalone educational model showing how mixing raw token units (18-decimal collateral
///         vs 6-decimal debt without normalizing both sides to a common WAD unit) allows `$1` of
///         collateral (`1e18`) to back up to `$800,000,000,000` of 6-decimal USDC debt (`8e17`).
contract CollateralAdmissionEngine {
    uint256 public constant WAD = 1e18;
    uint256 public constant LTV_BPS = 8_000; // 80% max LTV
    uint256 public constant MAX_BPS = 10_000;

    error InsufficientCollateral();

    /// @dev Vulnerable: compares WAD-scaled collateral value (`1e18`) directly against raw
    ///      `debtAmount` (6 decimals) without scaling debt up by `10 ** (18 - debtDecimals)`.
    function isHealthyVulnerable(
        uint256 collateralAmount,
        uint8 collateralDecimals,
        uint256 priceWad,
        uint256 debtAmount,
        uint8 /*debtDecimals*/
    ) external pure returns (bool) {
        uint256 collateralValueWad = (collateralAmount * priceWad) / (10 ** collateralDecimals);
        return debtAmount <= (collateralValueWad * LTV_BPS) / MAX_BPS;
    }

    /// @dev Fixed: normalizes both collateral value and debt value to 18-decimal WAD before LTV check.
    function isHealthyFixed(
        uint256 collateralAmount,
        uint8 collateralDecimals,
        uint256 priceWad,
        uint256 debtAmount,
        uint8 debtDecimals
    ) external pure returns (bool) {
        uint256 collateralValueWad = (collateralAmount * priceWad) / (10 ** collateralDecimals);
        uint256 debtValueWad = debtAmount * (10 ** (18 - debtDecimals));
        return debtValueWad <= (collateralValueWad * LTV_BPS) / MAX_BPS;
    }

    function borrowVulnerable(
        uint256 collateralAmount,
        uint8 collateralDecimals,
        uint256 priceWad,
        uint256 debtAmount,
        uint8 debtDecimals
    ) external view {
        if (!this.isHealthyVulnerable(collateralAmount, collateralDecimals, priceWad, debtAmount, debtDecimals)) {
            revert InsufficientCollateral();
        }
    }

    function borrowFixed(
        uint256 collateralAmount,
        uint8 collateralDecimals,
        uint256 priceWad,
        uint256 debtAmount,
        uint8 debtDecimals
    ) external view {
        if (!this.isHealthyFixed(collateralAmount, collateralDecimals, priceWad, debtAmount, debtDecimals)) {
            revert InsufficientCollateral();
        }
    }
}
