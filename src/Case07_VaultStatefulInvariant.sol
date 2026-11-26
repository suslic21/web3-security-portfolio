// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockToken} from "./MockToken.sol";

/// @title Case 07 — Stateful Solvency & Fee Accrual Invariant Under Randomized Vault Flows
/// @notice Models a yield-bearing vault with shares, virtual offset, yield accrual, and fee minting.
///         Paired with a stateful Foundry invariant handler (`Case07_VaultStatefulInvariantTest`) that
///         executes randomized sequences of deposits, withdrawals, yield donations, and fee mints
///         to verify solvency (`asset.balanceOf(vault) >= totalClaimableAssets()`) never breaks.
contract StatefulYieldVault {
    MockToken public immutable asset;
    uint256 public constant VIRTUAL_OFFSET = 1e6;
    uint256 public constant MAX_BPS = 10_000;
    uint256 public constant PERF_FEE_BPS = 2_000; // 20% fee on net gain

    uint256 public totalSupply;
    uint256 public highWatermarkAssetsPerShare = 1e18;
    address public immutable feeRecipient;
    mapping(address => uint256) public balanceOf;

    constructor(MockToken _asset, address _feeRecipient) {
        asset = _asset;
        feeRecipient = _feeRecipient;
    }

    function totalAssets() public view returns (uint256) {
        return asset.balanceOf(address(this));
    }

    function convertToShares(uint256 assets) public view returns (uint256) {
        return (assets * (totalSupply + VIRTUAL_OFFSET)) / (totalAssets() + 1);
    }

    function convertToAssets(uint256 shares) public view returns (uint256) {
        return (shares * (totalAssets() + 1)) / (totalSupply + VIRTUAL_OFFSET);
    }

    function deposit(uint256 assets, address receiver) external returns (uint256 shares) {
        shares = convertToShares(assets);
        asset.transferFrom(msg.sender, address(this), assets);
        totalSupply += shares;
        balanceOf[receiver] += shares;
    }

    function redeem(uint256 shares, address receiver) external returns (uint256 assets) {
        // Cap returned assets strictly to actual vault balance to preserve solvency even against +1 rounding
        uint256 rawAssets = convertToAssets(shares);
        uint256 bal = totalAssets();
        assets = rawAssets > bal ? bal : rawAssets;
        balanceOf[msg.sender] -= shares;
        totalSupply -= shares;
        asset.transfer(receiver, assets);
    }

    function mintPerformanceFee() external {
        uint256 supply = totalSupply;
        if (supply == 0) return;
        uint256 currentPrice = (totalAssets() * 1e18) / supply;
        if (currentPrice <= highWatermarkAssetsPerShare) return;

        uint256 gainPerShare = currentPrice - highWatermarkAssetsPerShare;
        uint256 feeAssets = (gainPerShare * supply * PERF_FEE_BPS) / (1e18 * MAX_BPS);
        if (feeAssets == 0 || feeAssets >= totalAssets()) return;

        // Dilute supply proportionally so feeRecipient receives share value <= feeAssets
        uint256 feeShares = (feeAssets * supply) / (totalAssets() - feeAssets);
        if (feeShares > 0) {
            totalSupply += feeShares;
            balanceOf[feeRecipient] += feeShares;
            highWatermarkAssetsPerShare = (totalAssets() * 1e18) / totalSupply;
        }
    }
}
