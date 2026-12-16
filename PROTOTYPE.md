# Frames prototype (experimental, not for production)

This branch is an experiment. It asks what a Coinbase Smart Wallet looks like when it is driven by EIP-8141 frame transactions, while staying compatible with existing v1 accounts and with ERC-4337.

Nothing here is audited or intended for mainnet. It runs with throwaway keys and worthless test ETH.

- What it is built against: [`docs/frames-prototype/SPEC.md`](docs/frames-prototype/SPEC.md)
- Evidence (transaction hashes, receipts, command output): [`docs/frames-prototype/evidence/`](docs/frames-prototype/evidence/)

## What is here

| Path | What it is |
| --- | --- |
| `src/frames/CoinbaseSmartWalletFrames.sol` | The implementation a v1 account upgrades to. It inherits v1 and adds `approveFrameTransaction`, a leanSPHINCS owner type and checks on later upgrades. |
| `src/frames/FrameOps.yul`, `FrameOps.sol` | The four EIP-8141 instructions the wallet needs (`HASCLAIM`, `TXPARAM`, `FRAMEPARAM`, `APPROVE`). Solidity cannot emit them, so they sit in a Yul helper. |
| `src/frames/WebAuthnProofVerifier.sol` | A stateless contract that verifies a passkey signature inside a proof frame. |
| `script/frames/` | A minimal account and a gas meter used on the devnet, and a check of the helper's compiled bytecode. |
| `test/frames/` | Foundry tests. The frame opcodes are mocked here, because Foundry cannot execute them. |
| `frames-client/` | TypeScript that builds, signs and sends frame transactions, and the three scripts that produced the evidence. |

## Status

| Piece | Foundry | Local node | Public devnet |
| --- | --- | --- | --- |
| Opcode helper and a first frame transaction | n/a | Done | Not run: needs a funded key |
| v1 account upgraded; calls, owner add and remove by frame transaction; ERC-4337 afterwards | Done (opcodes mocked) | Done | Not run |
| Upgrade safety checks | Done | n/a | n/a |
| Passkey-only account gains a leanSPHINCS owner, which then sends frame transactions | Done (4337 route) | Done (both routes) | Not run |

"Local node" is `ethrex` built from its `hegota-devnet-0` branch (commit `0972f6a`), the same client code the public devnet runs, started in dev mode. "Public devnet" is `hegota-devnet-0`.

## Reproduce

Foundry tests:

```bash
git submodule update --init --recursive
forge build
forge test
python3 script/frames/check-frameops-bytecode.py
```

Devnet scripts need [Bun](https://bun.sh), Python 3, an RPC endpoint of a chain with EIP-8141 active, a funded key on it, and a checkout of [`ethereum/lean-sphincs`](https://github.com/ethereum/lean-sphincs) at commit `e03316dff00781c6e11a9ddaba15d3f6b63a87d5` for the leanSPHINCS signer:

```bash
cd frames-client
RPC_URL=https://rpc.hegota-devnet-0.ethpandaops.io \
FUNDER_PRIVATE_KEY=0x... \
NETWORK_NAME=hegota-devnet-0 \
LEANSPHINCS_SEED=0x... \
LEAN_SPHINCS_EVM_DIR=/path/to/lean-sphincs/evm \
./run.sh
```

A full run, including deploying every contract, cost the funder about 0.29 ETH on the local node at a 1 gwei priority fee. The first leanSPHINCS key generation takes about two minutes in pure Python; the result is cached under `frames-client/.cache/`.

To run a local node instead, build `ethrex` from its `hegota-devnet-0` branch and start it with `ethrex --dev --network fixtures/genesis/l1-hegota.json`, with the genesis `gasLimit` raised to 200,000,000 to match the public devnet. Deploying a wallet implementation costs tens of millions of gas under EIP-8037's state pricing, more than that genesis file's 25 million block limit.

## What is real and what is not

- **Real.** The frame transactions, receipts and gas figures in `evidence/local-ethrex/` come from a node executing the pinned spec. The leanSPHINCS signatures are produced by the reference implementation and accepted by the node's protocol verifier. The EntryPoint is the canonical v0.6 bytecode at its canonical address.
- **Mocked.** In Foundry, `MockFrameOps` answers the claim check and stands in for `APPROVE`.
- **Software keys.** The passkey is a P-256 key held by the script, producing WebAuthn assertions in the shape v1 verifies. No browser or authenticator is involved.
- **Bundler.** UserOperations are submitted by calling `handleOps` directly. No bundler or its simulation rules are involved.
- **Not built.** See "Limits" below.

## Limits

- The prototype has been reviewed by nobody. It follows a draft EIP that changes weekly.
- A leanSPHINCS owner cannot sign an ERC-4337 UserOperation or an ERC-1271 message in this prototype. An account whose only owner is leanSPHINCS works only where frame transactions exist.
- Owner changes made by frame transaction are bound to one chain. v1's cross-chain replay of owner changes is available only on the ERC-4337 path, and not for adding a leanSPHINCS owner.
- Accounts that are an EOA delegated to the wallet (EIP-7702) are out of scope.
- Gas limits for each frame are set by hand in the scripts. Nothing estimates them.
- Not run: the public mempool with more than one client, paymaster-sponsored frame transactions, atomic batches.
