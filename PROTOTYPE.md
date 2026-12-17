# Frames prototype (experimental, not for production)

This branch is an experiment. It asks what a Coinbase Smart Wallet looks like when it is driven by EIP-8141 frame transactions, while staying compatible with existing v1 accounts and with ERC-4337.

Nothing here is audited or intended for mainnet. It runs with throwaway keys and worthless test ETH.

- What it is built against: [`docs/frames-prototype/SPEC.md`](docs/frames-prototype/SPEC.md)
- Evidence (transaction hashes, receipts, command output): [`docs/frames-prototype/evidence/`](docs/frames-prototype/evidence/)

## What is here

| Path | What it is |
| --- | --- |
| `src/frames/CoinbaseSmartWalletFrames.sol` | The implementation a v1 account upgrades to. It inherits v1 and adds `approveFrameTransaction`, a leanSPHINCS owner type that signs frame transactions, UserOperations and ERC-1271 messages, and checks on later upgrades. |
| `src/frames/FrameOps.yul`, `FrameOps.sol` | The four EIP-8141 instructions the wallet needs (`HASCLAIM`, `TXPARAM`, `FRAMEPARAM`, `APPROVE`). Solidity cannot emit them, so they sit in a Yul helper. |
| `src/frames/WebAuthnProofVerifier.sol` | A stateless contract that verifies a passkey signature inside a proof frame. |
| `vendor/lean-sphincs/` | The leanSPHINCS verifier contract from `ethereum/lean-sphincs`, unchanged, with its own compiler settings and its compiled bytecode. The wallet calls it to check a leanSPHINCS signature on the ERC-4337 and ERC-1271 paths. |
| `script/frames/` | A minimal account and a gas meter used on the devnet, and checks of the helper's compiled bytecode and of the vendored verifier. |
| `test/frames/` | Foundry tests. The frame opcodes are mocked here, because Foundry cannot execute them. |
| `frames-client/` | TypeScript that builds, signs and sends frame transactions, and the four scripts that produced the evidence. |

## Status

| Piece | Foundry | Local node | Public devnet |
| --- | --- | --- | --- |
| Opcode helper and a first frame transaction | n/a | Done | Done |
| v1 account upgraded; calls, owner add and remove by frame transaction; ERC-4337 afterwards | Done (opcodes mocked) | Done | Done |
| Upgrade safety checks | Done | n/a | n/a |
| Passkey-only account gains a leanSPHINCS owner, which then sends frame transactions | Done (4337 route) | Done (both routes) | Done (both routes) |
| The leanSPHINCS owner signs UserOperations and an ERC-1271 message | Done (real verifier, real signature) | Done | Done |

"Local node" is `ethrex` built from its `hegota-devnet-0` branch (commit `0972f6a`), started in dev mode. "Public devnet" is `hegota-devnet-0`, a network of several execution clients behind one RPC endpoint; besu, erigon, nimbus and reth answered during this work.

## On the public devnet

Every step below is in [`docs/frames-prototype/evidence/hegota-devnet-0/`](docs/frames-prototype/evidence/hegota-devnet-0/) with its frames and receipt. Every frame used the same execution and state gas as on the local node. Totals differ by at most 39 gas, where the keys and hashes in a transaction's data have a different number of zero bytes.

The steps ran in two sessions. Scripts 01 to 03 ran on 16 December 2026 against the implementation at commit `4dcdcad`. Script 04, the last six rows, ran on 17 December against the current implementation, which differs only in checking leanSPHINCS signatures on the ERC-4337 and ERC-1271 paths. The frame-path code is the same in both.

| Step | Account | Transaction | Gas |
| --- | --- | --- | --- |
| First frame transaction, minimal account | `0x1d68c9bf55b3b551d4dd150c341e9ea88a616429` | [`0xb7357517…b9109483`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xb7357517f32e729876c3431fe8a66a4fd9e4aa0678011200e095e53fb9109483) | 214,890 |
| Created as a v1 account | `0x068AF24CfDEdD051F18b3b610dBa8dA629DD7993` | [`0xf8087bb0…1cfa011f`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xf8087bb00f48b872a4dedba46a876a43bffaf52ffd5c04c797224ccd1cfa011f) |  |
| Upgraded to the frames implementation by a UserOperation | `0x068AF24CfDEdD051F18b3b610dBa8dA629DD7993` | [`0x1d984354…c23a9189`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0x1d984354bd51d4130702b7fdd4ad0168b97cb2bb562c615483a661ffc23a9189) | 281,937 (UserOperation) |
| Called a contract through a frame transaction | `0x068AF24CfDEdD051F18b3b610dBa8dA629DD7993` | [`0xe32ee302…9b32fb7a`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xe32ee302cdeea55bba4d9163d32633aba7a158d39f041abf661ba8009b32fb7a) | 257,936 |
| Added owner B through a frame transaction signed by owner A | `0x068AF24CfDEdD051F18b3b610dBa8dA629DD7993` | [`0x33c9b448…d39e86a3`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0x33c9b44857960c8886a8775a5f62ecdcc257afa6939e209e8d32af0dd39e86a3) | 382,747 |
| Removed owner A through a frame transaction signed by owner B | `0x068AF24CfDEdD051F18b3b610dBa8dA629DD7993` | [`0x841e1f08…130d1a84`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0x841e1f08ab2a9d36f0471b1bdbb1f7d2cbda2935b422a084a0fa9a0b130d1a84) | 155,711 |
| Called a contract through a UserOperation signed by owner B | `0x068AF24CfDEdD051F18b3b610dBa8dA629DD7993` | [`0xee203fe1…58347d66`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xee203fe148ac404bbdde6ab91ee35d7f4e6e6782615590ebbfa6d76e58347d66) | 194,520 (UserOperation) |
| Created a v1 account whose only owner is a passkey | `0xb8855326dA0895224343d4161bdd8da2801255E1` | [`0xade8689b…ad1d8e77`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xade8689b0b8496d19dee6c35bad483ec44a980b28a78331b9121ae2bad1d8e77) |  |
| A frame transaction from the v1 account is refused | `0xb8855326dA0895224343d4161bdd8da2801255E1` | never included |  |
| One UserOperation signed by the passkey upgraded the account and added the leanSPHINCS owner | `0xb8855326dA0895224343d4161bdd8da2801255E1` | [`0xee6a2acc…9222d665`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xee6a2accbd7b2c6e8d38e1eb8b482c44e79c940e4b064c66b3ac65eb9222d665) | 752,567 (UserOperation) |
| The leanSPHINCS owner sent a frame transaction | `0xb8855326dA0895224343d4161bdd8da2801255E1` | [`0x4fc5e2ab…a4915834`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0x4fc5e2ab0b4f7234a521f800a8eb44cb2797ff7bb44eb5d0accb0377a4915834) | 589,600 |
| Created a v1 account whose only owner is a passkey | `0x274c705CadC4f6d0aC66DECd3B8593ea14Cf0Dd1` | [`0x96055ef6…3539ad13`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0x96055ef6770a2c72a19e29546daa069199c0cf39bb00b06e72cd69073539ad13) |  |
| A UserOperation signed by the passkey upgraded the account | `0x274c705CadC4f6d0aC66DECd3B8593ea14Cf0Dd1` | [`0xe9ec279a…970c6e3c`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xe9ec279a0dcfc29ccb49e715bef97e6d775fce754a88f0839dfa3fac970c6e3c) | 294,139 (UserOperation) |
| A frame transaction signed by the passkey, through the verifier contract, added the leanSPHINCS owner | `0x274c705CadC4f6d0aC66DECd3B8593ea14Cf0Dd1` | [`0x6d6d295a…e0f421be`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0x6d6d295a119e59f23b49134ec77b84f087b920736c145f8761b9b662e0f421be) | 529,828 |
| The leanSPHINCS owner removed the passkey through a frame transaction | `0x274c705CadC4f6d0aC66DECd3B8593ea14Cf0Dd1` | [`0xb65bd425…e6082a6c`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xb65bd42587b96763ebf0e0093b82050e23a7b8469a9876439648e209e6082a6c) | 494,496 |
| Created a v1 account whose only owner is a passkey | `0x3D369d16a5E1C11D17a1300E1add24D43D269f98` | [`0x6f18fdb8…27c0b793`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0x6f18fdb8ce74b64071ff18aae17fb794a47458076e9f0807e0ae76b827c0b793) |  |
| One UserOperation signed by the passkey upgraded the account and added the leanSPHINCS owner | `0x3D369d16a5E1C11D17a1300E1add24D43D269f98` | [`0x173c579c…7eb3ef13`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0x173c579cc8dfb839ce5d75419b32687a068494a6a776f002efc545127eb3ef13) | 798,794 (752,567 UserOperation) |
| The leanSPHINCS owner signed a UserOperation that called a contract | `0x3D369d16a5E1C11D17a1300E1add24D43D269f98` | [`0xa76ebaa7…19112299`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xa76ebaa7350b78edac9f44fbc2eaca64e86e7387596490e5e0d3e0c419112299) | 523,397 (490,979 UserOperation) |
| The leanSPHINCS owner signed a UserOperation that removed the passkey | `0x3D369d16a5E1C11D17a1300E1add24D43D269f98` | [`0xd79842f9…6e4bbd99`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xd79842f9ebabed3f9b14c57443449c796cd4f9e16859214d1ca03ed56e4bbd99) | 447,384 (435,962 UserOperation) |
| The leanSPHINCS owner, now the only owner, signed a UserOperation that called a contract | `0x3D369d16a5E1C11D17a1300E1add24D43D269f98` | [`0xaec6d435…f4342a92`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xaec6d435ba48455f9657a4654895998aa62e41a6b64ba94097c1db69f4342a92) | 443,288 (295,156 UserOperation) |
| The same key signed a frame transaction that made the same call | `0x3D369d16a5E1C11D17a1300E1add24D43D269f98` | [`0xe2b8e575…df96df77`](https://dora.hegota-devnet-0.ethpandaops.io/tx/0xe2b8e575594837fefd46c383525c7f91dcfc9370bf24fc222b387b59df96df77) | 393,760 |

For a UserOperation the first figure is the gas of the transaction that carried it. The figure in brackets is what the EntryPoint charged the account. For scripts 01 to 03 the table gives only the second.

## A leanSPHINCS owner outside frame transactions

A UserOperation or an ERC-1271 check has no proof frame, and the protocol's leanSPHINCS verifier answers only to a proof frame: EIP-8141 makes it a claim-only address on purpose, so that every such signature can later be replaced by an aggregate proof. On these two paths the wallet therefore checks the signature itself, by calling the verifier contract that `ethereum/lean-sphincs` publishes (`vendor/lean-sphincs`). The owner signs `hash || 0x00000000` on both paths, so one signer serves both.

On the public devnet (`04-leansphincs-userop.json`) an account whose only owner is a leanSPHINCS key sent UserOperations, passed an ERC-1271 check and sent a frame transaction. The same contract call cost:

| | UserOperation | Frame transaction |
| --- | --- | --- |
| Transaction gas | 443,288 | 393,760 |
| Signature check | 86,227 gas in the EVM (one cold call, measured) | 21,300 gas, by the protocol |
| Where the signature travels | Calldata that a contract reads | A proof frame |

Nothing on the UserOperation path uses a frame feature, so it should work on a chain without frame transactions. That was not run: both networks here have them.

## How a passkey authorizes a quantum-safe signer

A v1 account whose only owner is a passkey reached a leanSPHINCS owner by two routes. Both ran on the public devnet (`03-passkey-to-quantum-safe.json`).

| Route | Steps | Gas |
| --- | --- | --- |
| A | One UserOperation signed by the passkey upgrades the account and adds the leanSPHINCS owner as the upgrade's initializer. | 752,567 |
| B | A UserOperation signed by the passkey upgrades the account (294,139). A frame transaction then carries the passkey's assertion in a proof frame, checked by `WebAuthnProofVerifier`, and adds the owner (529,828). | 823,967 |

In both, the leanSPHINCS owner then sent a frame transaction: a contract call in route A (589,600 gas), removing the passkey in route B (494,496 gas).

- **Route A is the migration path.** It is the only first step open to a passkey-only v1 account, and it needs nothing from the chain beyond ERC-4337. A Foundry test shows one chain-agnostic signature can do it on every chain.
- **Ruled out: a frame transaction as the first step.** v1 code has no `APPROVE`, so nothing approves payment (step A2).
- **Ruled out: a protocol passkey verifier.** The pinned spec has none; the P-256 verifier was removed from the EIP before this devnet. Route B's verifier contract is the substitute, and its proof frame fits the public mempool's validation cap: 26,980 plus 40,000 of 100,000 gas.

What the public devnet added to the local run:

- **Receipts differ by client.** erigon, reth and nimbus returned the same gas for the same transactions, each under different field names, and nimbus reports a top-level `status` of 0 for a transaction whose frames all succeeded. `frameGasUsed` in `frames-client/src/devnet.ts` reads all of them; the shapes seen are in `05-receipt-shapes.json`. Read each frame's own status, not the top-level one.
- **An invalid frame transaction can vanish.** A v1 account's frame transaction (step A2) was rejected by the local node when submitted. The public RPC accepted it and returned its hash; it was never included, and the node no longer knows it.
- **Encoded size depends on the chain ID.** The same transactions are 4 bytes longer here than on the local node, whose chain ID is 9. Gas is unchanged, because the chain ID is not part of any frame.

## Reproduce

Foundry tests:

```bash
git submodule update --init --recursive
forge build
forge test
python3 script/frames/check-frameops-bytecode.py
python3 script/frames/check-leansphincs-verifier.py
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

Scripts 01 to 03, including deploying every contract, cost the funder about 0.33 ETH on the public devnet and 0.29 ETH on the local node, at a 1 gwei priority fee. Script 04 on its own, deploying every contract again, cost 0.15 ETH. The first leanSPHINCS key generation takes about two minutes in pure Python; the result is cached under `frames-client/.cache/`.

To run a local node instead, build `ethrex` from its `hegota-devnet-0` branch and start it with `ethrex --dev --network fixtures/genesis/l1-hegota.json`, with the genesis `gasLimit` raised to 200,000,000 to match the public devnet. Deploying a wallet implementation costs tens of millions of gas under EIP-8037's state pricing, more than that genesis file's 25 million block limit.

## What is real and what is not

- **Real.** The frame transactions, receipts and gas figures in `evidence/hegota-devnet-0/` come from the public devnet, and those in `evidence/local-ethrex/` from a local node executing the pinned spec. The leanSPHINCS signatures are produced by the reference implementation and accepted by the node's protocol verifier in frame transactions, and by the vendored verifier contract in UserOperations. That contract's source is byte-for-byte the upstream file (`script/frames/check-leansphincs-verifier.py`). The EntryPoint is the canonical v0.6 bytecode at its canonical address.
- **Mocked.** In Foundry, `MockFrameOps` answers the claim check and stands in for `APPROVE`.
- **Software keys.** The passkey is a P-256 key held by the script, producing WebAuthn assertions in the shape v1 verifies. No browser or authenticator is involved.
- **Bundler.** UserOperations are submitted by calling `handleOps` directly. No bundler or its simulation rules are involved.
- **Not built.** See "Not built, and limits of the design" below.

## Not built, and limits of the design

These are kept apart on purpose. The first list is work nobody has done; nothing known stands in its way. The second is what a finished wallet built this way would still have to live with.

### Not built or not run

- **Review.** Nobody has reviewed the prototype.
- **Gas estimation.** Gas limits for each frame are set by hand in the scripts.
- **Cross-chain owner changes on the frame path.** A frame transaction is bound to one chain. The spec lets a proof frame prove a signature over any message, so an account could accept an owner change signed over a chain-agnostic message. That is not designed here. v1's cross-chain replay still works on the ERC-4337 path, including an upgrade that adds a leanSPHINCS owner in its initializer.
- **Replaying `addOwnerLeanSphincs` across chains by UserOperation.** v1's list of replayable calls is not overridable, and the prototype left v1's source alone.
- **A proof frame for a UserOperation's signature.** On a chain with frame transactions, a bundler could carry a leanSPHINCS signature in a proof frame over the UserOperation hash, and the account could check the claim instead of the signature. The wallet verifies in the EVM on every chain instead.
- **Bundlers.** UserOperations are submitted by calling `handleOps` directly. A leanSPHINCS UserOperation carries a 5,646-byte signature and calls one more contract during validation. Whether bundlers accept and price that was not checked. The scripts use a flat `preVerificationGas`.
- **Accounts that are an EOA delegated to the wallet** (EIP-7702).
- **Not run:** paymaster-sponsored frame transactions, atomic batches, a real authenticator, a chain without frame transactions. Each public devnet step ran once.

### Limits of the design or of the pinned spec

- **A v1 account's first step cannot be a frame transaction.** Its code has no `APPROVE`. It upgrades by UserOperation or by a direct call from an address owner.
- **Passkeys need a verifier contract.** The pinned spec has no protocol verifier for P-256, and a WebAuthn proof has to be padded to a length fixed before signing.
- **Outside a proof frame, a leanSPHINCS signature is verified in the EVM.** The protocol verifier cannot be called from a contract. The check costs about four times as much, and the signature is calldata that an aggregate proof cannot replace.
- **Owners live in each account on each chain.** There is no shared key registry, so there is no single place to rotate or revoke a key.
- **Every owner is a full owner,** as in v1. Scoped keys would need a different upgrade model, because any signer that can approve execution can make the account call itself.
- **Limits are per frame and in two dimensions,** and the signer must know each proof's length before signing. Both come from the spec.
- **The spec is a draft** that changes weekly. Keyed nonces are reserved and unused at this revision.
