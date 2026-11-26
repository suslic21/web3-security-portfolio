// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// @title Case 05 — Cross-Chain Snapshot Overwrite on Same-Timestamp L2 Blocks
/// @notice Minimal standalone reproduction of a public cross-chain accounting finding:
///         on high-throughput chains (e.g. Arbitrum / Base), multiple sequential blocks share the
///         exact same `block.timestamp`. Accepting `snapshot.timestamp >= lastTimestamp` lets a
///         relayer/agent replay an older block's higher AUM snapshot after a real drawdown within
///         the same second, inflating reported AUM and overpricing vault shares.
contract HubAccountingConsumer {
    struct Snapshot {
        uint256 chainId;
        uint256 blockNumber;
        uint256 timestamp;
        uint256 reportedAum;
    }

    mapping(uint256 chainId => uint256 aum) public chainAum;
    mapping(uint256 chainId => uint256 ts) public lastTimestamp;
    mapping(uint256 chainId => uint256 blk) public lastBlockNumber;

    error StaleSnapshot();

    /// @dev Vulnerable: `>=` allows an older block within the same `block.timestamp` to overwrite newer AUM.
    function submitSnapshotVulnerable(Snapshot calldata s) external {
        if (s.timestamp < lastTimestamp[s.chainId]) revert StaleSnapshot();
        lastTimestamp[s.chainId] = s.timestamp;
        lastBlockNumber[s.chainId] = s.blockNumber;
        chainAum[s.chainId] = s.reportedAum;
    }

    /// @dev Fixed: requires strictly increasing timestamp (or strictly increasing blockNumber on equal timestamp).
    function submitSnapshotFixed(Snapshot calldata s) external {
        uint256 prevTs = lastTimestamp[s.chainId];
        uint256 prevBlk = lastBlockNumber[s.chainId];
        if (s.timestamp < prevTs || (s.timestamp == prevTs && s.blockNumber <= prevBlk)) {
            revert StaleSnapshot();
        }
        lastTimestamp[s.chainId] = s.timestamp;
        lastBlockNumber[s.chainId] = s.blockNumber;
        chainAum[s.chainId] = s.reportedAum;
    }
}
