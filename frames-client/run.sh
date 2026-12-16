#!/usr/bin/env bash
# Runs the three devnet scripts in order and saves evidence under docs/frames-prototype/evidence/<network>/.
#
#   RPC_URL=... FUNDER_PRIVATE_KEY=... NETWORK_NAME=... LEANSPHINCS_SEED=0x... LEAN_SPHINCS_EVM_DIR=.../lean-sphincs/evm ./run.sh
set -euo pipefail
cd "$(dirname "$0")"

(cd .. && forge build >/dev/null)
bun install --frozen-lockfile >/dev/null
bun test
for script in 01-first-frame-tx 02-wallet-lifecycle 03-passkey-to-quantum-safe; do
  bun run "scripts/$script.ts"
done
