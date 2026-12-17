#!/usr/bin/env bash
# Runs the four devnet scripts in order and saves evidence under docs/frames-prototype/evidence/<network>/.
#
#   RPC_URL=... FUNDER_PRIVATE_KEY=... NETWORK_NAME=... LEANSPHINCS_SEED=0x... LEAN_SPHINCS_EVM_DIR=.../lean-sphincs/evm ./run.sh
set -euo pipefail
cd "$(dirname "$0")"

# The optimized build, with the settings v1 ships with. It takes a few minutes the first time.
(cd .. && FOUNDRY_PROFILE=deploy forge build --out out-optimized --cache-path cache-optimized >/dev/null)
bun install --frozen-lockfile >/dev/null
bun test
for script in 01-first-frame-tx 02-wallet-lifecycle 03-passkey-to-quantum-safe 04-leansphincs-userop; do
  bun run "scripts/$script.ts"
done
