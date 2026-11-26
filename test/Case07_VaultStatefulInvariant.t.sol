// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MiniTest} from "./utils/MiniTest.sol";
import {MockToken} from "../src/MockToken.sol";
import {StatefulYieldVault} from "../src/Case07_VaultStatefulInvariant.sol";

contract VaultHandler {
    MockToken public immutable asset;
    StatefulYieldVault public immutable vault;

    address[3] public actors = [address(0x1111), address(0x2222), address(0x3333)];
    uint256 public ghostTotalDeposited;
    uint256 public ghostTotalWithdrawn;

    constructor(MockToken _asset, StatefulYieldVault _vault) {
        asset = _asset;
        vault = _vault;
    }

    function _bound(uint256 x, uint256 minVal, uint256 maxVal) internal pure returns (uint256) {
        if (minVal >= maxVal) return minVal;
        return minVal + (x % (maxVal - minVal + 1));
    }

    function actorDeposit(uint256 actorSeed, uint256 amount) external {
        address actor = actors[actorSeed % actors.length];
        amount = _bound(amount, 1e6, 50_000e6);

        asset.mint(actor, amount);
        Vm(address(uint160(uint256(keccak256("hevm cheat code"))))).startPrank(actor);
        asset.approve(address(vault), amount);
        vault.deposit(amount, actor);
        Vm(address(uint160(uint256(keccak256("hevm cheat code"))))).stopPrank();

        ghostTotalDeposited += amount;
    }

    function actorRedeem(uint256 actorSeed, uint256 shareFraction) external {
        address actor = actors[actorSeed % actors.length];
        uint256 bal = vault.balanceOf(actor);
        if (bal == 0) return;

        uint256 shares = _bound(shareFraction, 1, bal);
        Vm(address(uint160(uint256(keccak256("hevm cheat code"))))).prank(actor);
        uint256 assetsOut = vault.redeem(shares, actor);

        ghostTotalWithdrawn += assetsOut;
    }

    function accrueYield(uint256 yieldAmount) external {
        yieldAmount = _bound(yieldAmount, 1e6, 5_000e6);
        asset.mint(address(vault), yieldAmount);
    }

    function triggerFeeMint() external {
        vault.mintPerformanceFee();
    }
}

interface Vm {
    function prank(address) external;
    function startPrank(address) external;
    function stopPrank() external;
}

contract Case07_VaultStatefulInvariantTest is MiniTest {
    MockToken asset;
    StatefulYieldVault vault;
    VaultHandler handler;
    address feeRecipient = address(0xFEE);
    address[] internal _targets;

    function setUp() public {
        asset = new MockToken("USD Coin", "USDC");
        vault = new StatefulYieldVault(asset, feeRecipient);
        handler = new VaultHandler(asset, vault);
        _targets.push(address(handler));
    }

    function targetContracts() external view returns (address[] memory) {
        return _targets;
    }

    /// @notice Stateful invariant: vault must always stay solvent across all user & fee shares combined
    function invariant_VaultAlwaysCoversTotalSharesAndBalances() public view {
        uint256 sumBalances = vault.balanceOf(address(0x1111)) + vault.balanceOf(address(0x2222))
            + vault.balanceOf(address(0x3333)) + vault.balanceOf(feeRecipient);

        assertEq(vault.totalSupply(), sumBalances, "share supply conservation broken");

        uint256 redeemableByAll = vault.convertToAssets(vault.totalSupply());
        assertTrue(redeemableByAll <= vault.totalAssets() + 1, "vault insolvent vs totalSupply");
    }
}
