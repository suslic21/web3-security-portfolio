// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MiniTest} from "./utils/MiniTest.sol";
import {HubAccountingConsumer} from "../src/Case05_StaleSnapshotOverwrite.sol";

contract Case05_StaleSnapshotOverwriteTest is MiniTest {
    HubAccountingConsumer consumer;
    uint256 constant ARBITRUM_CHAIN_ID = 42161;

    function setUp() public {
        consumer = new HubAccountingConsumer();
    }

    function test_Exploit_OlderBlockWithSameTimestampOverwritesDrawdown() public {
        // Block 1000 @ ts=1700000000: Spoke AUM = 1_000_000e6
        HubAccountingConsumer.Snapshot memory olderHigh = HubAccountingConsumer.Snapshot({
            chainId: ARBITRUM_CHAIN_ID,
            blockNumber: 1000,
            timestamp: 1_700_000_000,
            reportedAum: 1_000_000e6
        });
        // Block 1001 @ same ts=1700000000 (sub-second L2): Spoke suffered drawdown -> AUM = 600_000e6
        HubAccountingConsumer.Snapshot memory newerDrawdown = HubAccountingConsumer.Snapshot({
            chainId: ARBITRUM_CHAIN_ID,
            blockNumber: 1001,
            timestamp: 1_700_000_000,
            reportedAum: 600_000e6
        });

        consumer.submitSnapshotVulnerable(newerDrawdown);
        assertEq(consumer.chainAum(ARBITRUM_CHAIN_ID), 600_000e6, "newer drawdown recorded");

        // Replaying older block 1000 overwrites real drawdown back to 1_000_000e6
        consumer.submitSnapshotVulnerable(olderHigh);
        assertEq(consumer.chainAum(ARBITRUM_CHAIN_ID), 1_000_000e6, "stale AUM overwrote newer state");
    }

    function test_Fix_StrictTimestampAndBlockMonotonicityRejectsReplay() public {
        HubAccountingConsumer.Snapshot memory olderHigh = HubAccountingConsumer.Snapshot({
            chainId: ARBITRUM_CHAIN_ID,
            blockNumber: 1000,
            timestamp: 1_700_000_000,
            reportedAum: 1_000_000e6
        });
        HubAccountingConsumer.Snapshot memory newerDrawdown = HubAccountingConsumer.Snapshot({
            chainId: ARBITRUM_CHAIN_ID,
            blockNumber: 1001,
            timestamp: 1_700_000_000,
            reportedAum: 600_000e6
        });

        consumer.submitSnapshotFixed(newerDrawdown);

        vm.expectRevert(HubAccountingConsumer.StaleSnapshot.selector);
        consumer.submitSnapshotFixed(olderHigh);

        assertEq(consumer.chainAum(ARBITRUM_CHAIN_ID), 600_000e6, "latest AUM preserved");
    }
}
