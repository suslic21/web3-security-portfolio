// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {MockToken} from "./MockToken.sol";

interface IERC1271 {
    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4);
}

/// @title Case 03 — Unscoped ERC-1271 Signature Delegation Enables Off-Chain Permit Drain
/// @notice Minimal standalone reproduction of unscoped `isValidSignature()` delegation:
///         a Strategy Vault exposes ERC-1271 `isValidSignature` backed directly by an `operator`
///         EOA signature. EIP-2612 `permit()` on tokens held by the Vault calls `ERC1271.isValidSignature()`,
///         allowing a compromised or rogue operator to sign an off-chain Permit granting unlimited
///         allowance to an attacker and draining funds outside on-chain Merkle-whitelisted strategy rules.
contract PermitERC20 is MockToken {
    bytes32 public constant PERMIT_TYPEHASH =
        keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)");
    bytes32 public immutable DOMAIN_SEPARATOR;
    mapping(address => uint256) public nonces;

    error InvalidSignature();
    error Expired();

    constructor() MockToken("USD Coin", "USDC") {
        DOMAIN_SEPARATOR = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes("USD Coin")),
                keccak256(bytes("1")),
                block.chainid,
                address(this)
            )
        );
    }

    function permit(address owner, address spender, uint256 value, uint256 deadline, bytes calldata signature)
        external
    {
        if (block.timestamp > deadline) revert Expired();
        bytes32 structHash = keccak256(abi.encode(PERMIT_TYPEHASH, owner, spender, value, nonces[owner]++, deadline));
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR, structHash));

        if (owner.code.length > 0) {
            if (IERC1271(owner).isValidSignature(digest, signature) != IERC1271.isValidSignature.selector) {
                revert InvalidSignature();
            }
        } else {
            revert InvalidSignature();
        }

        allowance[owner][spender] = value;
    }
}

contract StrategyVaultERC1271Vulnerable is IERC1271 {
    address public immutable operator;

    constructor(address _operator) {
        operator = _operator;
    }

    /// @dev Vulnerable: accepts ANY hash signed by `operator` EOA, including EIP-2612 Permits!
    function isValidSignature(bytes32 hash, bytes calldata signature) external view override returns (bytes4) {
        if (signature.length != 65) return 0xffffffff;
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := calldataload(signature.offset)
            s := calldataload(add(signature.offset, 32))
            v := byte(0, calldataload(add(signature.offset, 64)))
        }
        address recovered = ecrecover(hash, v, r, s);
        return (recovered == operator && recovered != address(0)) ? IERC1271.isValidSignature.selector : bytes4(0xffffffff);
    }
}

contract StrategyVaultERC1271Fixed is IERC1271 {
    mapping(bytes32 => bool) public approvedDigests;

    /// @dev Fixed: unscoped operator delegation removed; only governance/instruction-approved digests verify.
    function isValidSignature(bytes32 hash, bytes calldata) external view override returns (bytes4) {
        return approvedDigests[hash] ? IERC1271.isValidSignature.selector : bytes4(0xffffffff);
    }
}
