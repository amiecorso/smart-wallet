# leanSPHINCS EVM verifier (vendored)

`src/LeanSphincs.sol` is a byte-for-byte copy of `evm/src/LeanSphincs.sol` from
[`ethereum/lean-sphincs`](https://github.com/ethereum/lean-sphincs) at commit
`e03316dff00781c6e11a9ddaba15d3f6b63a87d5`, licensed MIT or Apache-2.0 (see the two license files here).
Its SHA-256 is `f12b0f0beafafae0b6d71f5877da4e96ccd5dbb5e083c8f817e3e257221bf50e`, the value that repository
records in `evm/gas.json` as `verifier_sha256`.

The wallet uses it to check a leanSPHINCS owner's signature on the ERC-4337 and ERC-1271 paths, where there is
no proof frame. The EIP-8141 protocol verifier cannot be called from a contract.

It is compiled on its own because it pins Solidity 0.8.39, while the wallet pins 0.8.23. `foundry.toml` here
holds the upstream compiler settings. `LeanSphincs.creation.hex` is the creation bytecode that build
produces, committed so the tests and the devnet scripts run without Solidity 0.8.39 installed.

To rebuild it and compare it with the committed bytecode:

```bash
python3 script/frames/check-leansphincs-verifier.py --build
```
