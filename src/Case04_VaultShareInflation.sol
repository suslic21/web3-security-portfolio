// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockToken} from "./MockToken.sol";

/// @title Case 04 — ERC-4626 First-Depositor Share Inflation via Direct Asset Donation
/// @notice Demonstrates classic vault share price manipulation when `convertToShares` lacks
///         virtual shares/assets offset (`OpenZeppelin ERC-4626` virtual offset mitigation):
///         an attacker deposits 1 wei, donates a large amount directly via `ERC20.transfer()`,
///         and causes a subsequent victim's deposit to round down, stealing ~50% of victim funds.
contract VulnerableVault4626 {
    MockToken public immutable asset;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;

    constructor(MockToken _asset) {
        asset = _asset;
    }

    function convertToShares(uint256 assets) public view returns (uint256) {
        uint256 supply = totalSupply;
        uint256 totalAssets = asset.balanceOf(address(this));
        return supply == 0 ? assets : (assets * supply) / totalAssets;
    }

    function convertToAssets(uint256 shares) public view returns (uint256) {
        uint256 supply = totalSupply;
        uint256 totalAssets = asset.balanceOf(address(this));
        return supply == 0 ? shares : (shares * totalAssets) / supply;
    }

    function deposit(uint256 assets, address receiver) external returns (uint256 shares) {
        shares = convertToShares(assets);
        asset.transferFrom(msg.sender, address(this), assets);
        totalSupply += shares;
        balanceOf[receiver] += shares;
    }

    function redeem(uint256 shares, address receiver) external returns (uint256 assets) {
        assets = convertToAssets(shares);
        balanceOf[msg.sender] -= shares;
        totalSupply -= shares;
        asset.transfer(receiver, assets);
    }
}

contract FixedVault4626 {
    MockToken public immutable asset;
    uint256 public constant VIRTUAL_SHARES_OFFSET = 1e6;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;

    constructor(MockToken _asset) {
        asset = _asset;
    }

    function convertToShares(uint256 assets) public view returns (uint256) {
        return (assets * (totalSupply + VIRTUAL_SHARES_OFFSET)) / (asset.balanceOf(address(this)) + 1);
    }

    function convertToAssets(uint256 shares) public view returns (uint256) {
        return (shares * (asset.balanceOf(address(this)) + 1)) / (totalSupply + VIRTUAL_SHARES_OFFSET);
    }

    function deposit(uint256 assets, address receiver) external returns (uint256 shares) {
        shares = convertToShares(assets);
        asset.transferFrom(msg.sender, address(this), assets);
        totalSupply += shares;
        balanceOf[receiver] += shares;
    }

    function redeem(uint256 shares, address receiver) external returns (uint256 assets) {
        assets = convertToAssets(shares);
        balanceOf[msg.sender] -= shares;
        totalSupply -= shares;
        asset.transfer(receiver, assets);
    }
}
