# Frames prototype (experimental, not for production)

This branch is an experiment. It asks what a Coinbase Smart Wallet looks like when it is driven by EIP-8141 frame transactions, while staying compatible with existing v1 accounts and with ERC-4337.

Nothing here is audited or intended for mainnet. It runs against `hegota-devnet-0`, a short-lived Ethereum devnet, with throwaway keys and worthless test ETH.

- What it is built against: [`docs/frames-prototype/SPEC.md`](docs/frames-prototype/SPEC.md)
- Devnet evidence (transaction hashes, receipts, command output): [`docs/frames-prototype/evidence/`](docs/frames-prototype/evidence/)

## Status

| Piece | Status |
| --- | --- |
| Spec pin and devnet facts | Done |
| Emitting the frame opcodes; a first frame transaction | Not started |
| Frames-capable implementation that a v1 account can upgrade to | Not started |
| Upgrade safety checks | Not started |
| Devnet run: frame transactions, owner changes, ERC-4337 | Not started |
| Passkey-only account authorizing a quantum-safe signer | Not started |

This table is updated as the work lands.
