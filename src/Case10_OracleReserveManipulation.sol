// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockToken} from "./MockToken.sol";

/// @title Case 10 — AMM Spot Reserve Oracle Manipulation Draining Lending Market
/// @notice Minimal standalone model showing how reading `reserveQuote / reserveBase` directly
///         from a shallow constant-product AMM spot pool allows single-tx collateral price inflation
///         and full lending pool drainage, alongside an external/bounded TWAP oracle fix.
contract SpotAmmPool {
    MockToken public immutable baseToken;
    MockToken public immutable quoteToken;

    uint256 public reserveBase;
    uint256 public reserveQuote;

    constructor(MockToken _baseToken, MockToken _quoteToken) {
        baseToken = _baseToken;
        quoteToken = _quoteToken;
    }

    function seed(uint256 baseAmt, uint256 quoteAmt) external {
        baseToken.transferFrom(msg.sender, address(this), baseAmt);
        quoteToken.transferFrom(msg.sender, address(this), quoteAmt);
        reserveBase += baseAmt;
        reserveQuote += quoteAmt;
    }

    function swapQuoteForBase(uint256 quoteIn) external returns (uint256 baseOut) {
        quoteToken.transferFrom(msg.sender, address(this), quoteIn);
        // Constant product x * y = k (no fee for clarity)
        uint256 newQuote = reserveQuote + quoteIn;
        uint256 newBase = (reserveBase * reserveQuote) / newQuote;
        baseOut = reserveBase - newBase;
        reserveQuote = newQuote;
        reserveBase = newBase;
        baseToken.transfer(msg.sender, baseOut);
    }

    function swapBaseForQuote(uint256 baseIn) external returns (uint256 quoteOut) {
        baseToken.transferFrom(msg.sender, address(this), baseIn);
        uint256 newBase = reserveBase + baseIn;
        uint256 newQuote = (reserveBase * reserveQuote) / newBase;
        quoteOut = reserveQuote - newQuote;
        reserveBase = newBase;
        reserveQuote = newQuote;
        quoteToken.transfer(msg.sender, quoteOut);
    }

    function spotPrice18() external view returns (uint256) {
        return (reserveQuote * 1e18) / reserveBase;
    }
}

contract VulnerableSpotLending {
    MockToken public immutable collateral;
    MockToken public immutable borrowToken;
    SpotAmmPool public immutable amm;

    uint256 public constant LTV_BPS = 8_000; // 80% max borrow
    mapping(address => uint256) public collBalance;
    mapping(address => uint256) public debtBalance;

    constructor(MockToken _collateral, MockToken _borrowToken, SpotAmmPool _amm) {
        collateral = _collateral;
        borrowToken = _borrowToken;
        amm = _amm;
    }

    function depositCollateral(uint256 amount) external {
        collateral.transferFrom(msg.sender, address(this), amount);
        collBalance[msg.sender] += amount;
    }

    function borrow(uint256 amount) external {
        // BUG: Reads instant manipulable spot reserve ratio directly inside borrow check
        uint256 price18 = amm.spotPrice18();
        uint256 maxBorrow = (((collBalance[msg.sender] * price18) / 1e18) * LTV_BPS) / 10_000;
        require(debtBalance[msg.sender] + amount <= maxBorrow, "Insufficient collateral");

        debtBalance[msg.sender] += amount;
        borrowToken.transfer(msg.sender, amount);
    }
}

contract FixedTwapLending {
    MockToken public immutable collateral;
    MockToken public immutable borrowToken;
    SpotAmmPool public immutable amm;

    uint256 public constant LTV_BPS = 8_000;
    uint256 public constant MAX_DEVIATION_BPS = 500; // Max 5% deviation vs anchored TWAP

    uint256 public immutable twapPrice18;
    mapping(address => uint256) public collBalance;
    mapping(address => uint256) public debtBalance;

    error SpotDeviationExceedsGuard();

    constructor(MockToken _collateral, MockToken _borrowToken, SpotAmmPool _amm, uint256 _twapPrice18) {
        collateral = _collateral;
        borrowToken = _borrowToken;
        amm = _amm;
        twapPrice18 = _twapPrice18;
    }

    function depositCollateral(uint256 amount) external {
        collateral.transferFrom(msg.sender, address(this), amount);
        collBalance[msg.sender] += amount;
    }

    function borrow(uint256 amount) external {
        uint256 spot = amm.spotPrice18();
        uint256 diff = spot > twapPrice18 ? spot - twapPrice18 : twapPrice18 - spot;
        if (diff * 10_000 > twapPrice18 * MAX_DEVIATION_BPS) revert SpotDeviationExceedsGuard();

        // Conservative valuation: min(spot, twap)
        uint256 safePrice = spot < twapPrice18 ? spot : twapPrice18;
        uint256 maxBorrow = (((collBalance[msg.sender] * safePrice) / 1e18) * LTV_BPS) / 10_000;
        require(debtBalance[msg.sender] + amount <= maxBorrow, "Insufficient collateral");

        debtBalance[msg.sender] += amount;
        borrowToken.transfer(msg.sender, amount);
    }
}
