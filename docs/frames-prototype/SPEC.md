# Spec pin and devnet facts

Checked on 15 Dec 2026 (16 Dec UTC). This file records what the prototype is built against.

## The chain

| | |
| --- | --- |
| Network | `hegota-devnet-0`, Ethereum's first joint Hegotá devnet (Bogota execution layer, Heze consensus layer) |
| Chain ID | `705632405` (`0x2a0f1895`) |
| RPC | `https://rpc.hegota-devnet-0.ethpandaops.io` (a load balancer over several clients) |
| Landing page | https://hegota-devnet-0.ethpandaops.io/ (faucet, explorer, client images) |
| Devnet spec notes | https://notes.ethereum.org/@ethpandaops/hegota-devnet-0 |
| Genesis | 14 Dec 2026 11:19 UTC; the Bogota fork activated at 13:28 UTC the same day |
| Gas | block gas limit 200,000,000; base fee 7 wei at block 11,707 |

## The spec

| EIP | Pinned at (`ethereum/EIPs`) | Copy |
| --- | --- | --- |
| EIP-8141 Frame Transaction | `2a8d5a46622e01fe04eb602965c33fdd1cc6d57f` (11 Dec 2026) | [`spec/eip-8141-at-2a8d5a4.md`](spec/eip-8141-at-2a8d5a4.md) |
| EIP-7851 Code-Controlled EOA Delegation | `3e077bf4a72708a04cf0afeb98eabf66eeabe190` (10 Dec 2026) | [`spec/eip-7851-at-3e077bf.md`](spec/eip-7851-at-3e077bf.md) |
| EIP-8151 Account Code Restricted `ecRecover` | `78597b809ff30dec636687e60885710b3d227972` (9 Dec 2026) | [`spec/eip-8151-at-78597b8.md`](spec/eip-8151-at-78597b8.md) |

The EIP-8141 hash test vectors at the same commit are in [`spec/transaction-hash-vectors-at-2a8d5a4.json`](spec/transaction-hash-vectors-at-2a8d5a4.json).

### Why EIP-8141 is pinned one commit later than the devnet notes say

The devnet notes pin EIP-8141 at `4ac9c0fd` and say the leanSPHINCS parameters were still to be aligned. The chain runs the next commit, `2a8d5a4`. Two checks agree:

- **On chain.** Every proof frame to `0x81a3` in the blocks sampled carries 5,746 bytes of data: a 64-byte claim, a 36-byte public key and a 5,646-byte signature. That is the `2a8d5a4` encoding. At `4ac9c0fd` the signature is 7,740 bytes and there is no public key in the proof.
- **In the executable spec.** The `devnets/hegota/0` branch of `ethereum/execution-specs` (head `e11f9175311b0889344d6abc3dfc9724dd815bca`) references EIP-8141 by the Git blob `a4688c54ca77b8189c0876ad53740409def40a38`, which is the blob hash of `eip-8141.md` at `2a8d5a4`.

What changed between the two commits:

- leanSPHINCS moved to an 18-byte hash: a 36-byte public key, a 5,646-byte signature, and a claim keyed by `keccak256(publicKey)`. The scheme is specified by `ethereum/lean-sphincs` at commit `e03316dff00781c6e11a9ddaba15d3f6b63a87d5`.
- The P-256 protocol verifier at `0x81a2` was removed. The protocol now verifies two schemes: secp256k1 at `0x81a1` and leanSPHINCS at `0x81a3`.

EIP-7851 and EIP-8151 are pinned where the devnet notes pin them. Both have later commits (11 Dec and 15 Dec). I have not checked which revision of those two the clients run.

### Parameters the prototype relies on

| Name | Value |
| --- | --- |
| Transaction type | `0x06` |
| Payload | `[chain_id, nonce_keys, nonce, sender, frames, fees, blob_versioned_hashes]`, with `nonce_keys` empty |
| Frame | `[mode, flags, target, [execution, state], value, data]` |
| Modes | `DEFAULT` 0, `VERIFY` 1, `SENDER` 2, `PROOF` 3 |
| Caller of `DEFAULT`, `VERIFY` and `PROOF` frames | `0x00000000000000000000000000000000000000aa` |
| secp256k1 verifier | `0x81a1`; key is the signer address; proof is `v ‖ r ‖ s` (65 bytes); 3,000 gas |
| leanSPHINCS verifier | `0x81a3`; key is `keccak256(pk)`; proof is `pk (36) ‖ signature (5,646)`; 21,200 gas |
| New opcodes | `APPROVE` `0xaa`, `TXPARAM` `0xb0`, `FRAMEDATALOAD` `0xb1`, `FRAMEDATACOPY` `0xb2`, `FRAMEPARAM` `0xb3`, `HASCLAIM` `0xb4` |
| Public mempool validation cap | 100,000 execution gas across proof frames and the validation frames |
| State gas | 1,530 gas per byte of new state (EIP-8037), budgeted per frame, separately from execution gas |

## What is already deployed on the devnet

Read at block 11,707. The raw responses are in [`evidence/00-devnet-preflight.json`](evidence/00-devnet-preflight.json).

| Contract | Address | Present? |
| --- | --- | --- |
| P-256 verify precompile | `0x0000000000000000000000000000000000000100` | Yes. A valid test vector returns 1; a tampered one returns empty. |
| Deterministic deployment proxy (CREATE2) | `0x4e59b44847b379578588920cA78FbF26c0B4956C` | Yes |
| EIP-8141 expiry verifier | `0x81413f0cF12e9b6a49B1D0439E081c577D57FfFf` | Yes |
| ERC-4337 EntryPoint v0.6 | `0x5FF137D4b0FDCD49DcA30c7CF57E578a026d2789` | No |
| ERC-4337 EntryPoint v0.7, v0.8, v0.9 | canonical addresses | No |
| Safe singleton factory | `0x914d7Fec6aaC8cd542e72Bca78B30650d45643d7` | No |
| Multicall3 | `0xcA11bde05977b3631167028862bE2a173976CA11` | No |
| Coinbase Smart Wallet factory v1.0 and v1.1 | canonical addresses | No |

Consequences:

- The prototype deploys its own EntryPoint v0.6. The CREATE2 proxy is present, so the original init code and salt reproduce the canonical address.
- The v1 factory and implementation were deployed through the Safe singleton factory on other chains. That factory is absent here, so their addresses on this devnet will differ from mainnet.
- A passkey can be verified cheaply on this devnet, in a contract, through the `0x100` precompile.

## Checks against the public devnet

- The prototype's encoder re-encodes a frame transaction that `hegota-devnet-0` mined and derives the transaction hash the network reported, and its gas arithmetic reproduces the gas the network charged (`frames-client/test/publicDevnet.test.ts`).
- The same encoder passes the five hash vectors published with EIP-8141 (`frames-client/test/vectors.test.ts`).
- The leanSPHINCS signer reproduces the known-answer public key and signature of the reference implementation the devnet's clients test against (leanVM `bindings-v0.23.0-beta.3`).

The prototype's own transactions have run on this devnet and on a local node: see [`../../PROTOTYPE.md`](../../PROTOTYPE.md) and [`evidence/hegota-devnet-0/`](evidence/hegota-devnet-0/).

## Tooling notes

- No released Solidity compiler emits the six new opcodes. The prototype emits them from Yul with `verbatim`.
- Foundry cannot execute a type `0x06` transaction. Frame behavior is exercised on the devnet; everything else is tested in Foundry.
- The RPC returns frame transactions and receipts with per-frame fields (`frames`, `frameReceipts`, `payer`).
