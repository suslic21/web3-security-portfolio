// Multi-stack Security PoC (Node.js native test runner — zero external dependencies)
// Pattern: Cross-Chain EIP-712 Blind Signing / Missing `domain.chainId` Enforcement
// Demonstrates how a signer wrapper configured for Arbitrum (`eip155:42161`) signs an
// Ethereum Mainnet (`chainId: 1`) ERC-2612 Permit payload when domain validation is omitted,
// and verifies the domain-scoped fix.

import test from "node:test";
import assert from "node:assert/strict";
import crypto from "node:crypto";

function parseEvmChainId(networkId) {
  const m = /^eip155:(\d+)$/.exec(networkId);
  if (!m) throw new Error(`Unsupported networkId: ${networkId}`);
  return Number(m[1]);
}

function signTypedDataVulnerable(configuredNetworkId, typedData) {
  // BUG: completely ignores typedData.domain.chainId & typedData.primaryType
  void configuredNetworkId;
  const payloadHash = crypto
    .createHash("sha256")
    .update(JSON.stringify(typedData))
    .digest("hex");
  return { signed: true, digest: `0x${payloadHash}` };
}

function signTypedDataFixed(configuredNetworkId, typedData, allowedPrimaryTypes) {
  const expectedChainId = parseEvmChainId(configuredNetworkId);
  const actualChainId = Number(typedData?.domain?.chainId);
  if (!Number.isInteger(actualChainId) || actualChainId !== expectedChainId) {
    throw new Error(
      `ChainIdMismatch: expected ${expectedChainId}, got ${typedData?.domain?.chainId}`
    );
  }
  if (!allowedPrimaryTypes.includes(typedData?.primaryType)) {
    throw new Error(`DisallowedPrimaryType: ${typedData?.primaryType}`);
  }
  const payloadHash = crypto
    .createHash("sha256")
    .update(JSON.stringify(typedData))
    .digest("hex");
  return { signed: true, digest: `0x${payloadHash}` };
}

const spoofedMainnetPermitPayload = {
  domain: {
    name: "USD Coin",
    version: "2",
    chainId: 1, // Ethereum Mainnet instead of Arbitrum 42161!
    verifyingContract: "0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48",
  },
  primaryType: "Permit",
  message: {
    owner: "0x1111111111111111111111111111111111111111",
    spender: "0xbad000000000000000000000000000000000bad0",
    value: "115792089237316195423570985008687907853269984665640564039457584007913129639935",
  },
};

test("Exploit: Arbitrum-configured signer blindly signs Mainnet ERC-2612 Permit", () => {
  const res = signTypedDataVulnerable("eip155:42161", spoofedMainnetPermitPayload);
  assert.equal(res.signed, true);
});

test("Fix: domain-scoped signer rejects mismatched chainId and disallowed primaryType", () => {
  assert.throws(
    () =>
      signTypedDataFixed("eip155:42161", spoofedMainnetPermitPayload, [
        "BridgeOrder",
      ]),
    /ChainIdMismatch/
  );

  const validArbitrumOrder = {
    domain: { chainId: 42161, verifyingContract: "0x2222222222222222222222222222222222222222" },
    primaryType: "BridgeOrder",
    message: { amount: "1000000" },
  };
  const ok = signTypedDataFixed("eip155:42161", validArbitrumOrder, ["BridgeOrder"]);
  assert.equal(ok.signed, true);
});
