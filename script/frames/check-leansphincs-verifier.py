#!/usr/bin/env python3
"""Checks the vendored leanSPHINCS EVM verifier: its source must be the file ethereum/lean-sphincs
publishes, and the committed creation bytecode must be what that source compiles to.

    python3 script/frames/check-leansphincs-verifier.py            # source hash and bytecode shape
    python3 script/frames/check-leansphincs-verifier.py --build    # also rebuild and compare (needs Solidity 0.8.39)
"""
import hashlib
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
VENDOR = ROOT / "vendor/lean-sphincs"

# `verifier_sha256` in evm/gas.json of ethereum/lean-sphincs at e03316dff00781c6e11a9ddaba15d3f6b63a87d5.
UPSTREAM_SOURCE_SHA256 = "f12b0f0beafafae0b6d71f5877da4e96ccd5dbb5e083c8f817e3e257221bf50e"
# Selector of verify(bytes32,bytes32,bytes32,bytes32,bytes), which ILeanSphincsVerifier declares.
VERIFY_SELECTOR = "f2fd7e98"

source_sha256 = hashlib.sha256((VENDOR / "src/LeanSphincs.sol").read_bytes()).hexdigest()
creation = bytes.fromhex((VENDOR / "LeanSphincs.creation.hex").read_text().strip().removeprefix("0x"))

failures = []
if source_sha256 != UPSTREAM_SOURCE_SHA256:
    failures.append(f"source SHA-256 is {source_sha256}, expected {UPSTREAM_SOURCE_SHA256}")
if bytes.fromhex(VERIFY_SELECTOR) not in creation:
    failures.append(f"creation bytecode does not contain the selector {VERIFY_SELECTOR}")

print(f"source SHA-256          {source_sha256}")
print(f"matches upstream        {source_sha256 == UPSTREAM_SOURCE_SHA256}")
print(f"creation bytecode       {len(creation)} bytes, SHA-256 {hashlib.sha256(creation).hexdigest()}")
print(f"verify() selector       0x{VERIFY_SELECTOR}, present: {bytes.fromhex(VERIFY_SELECTOR) in creation}")

if "--build" in sys.argv:
    subprocess.run(["forge", "build", "--root", str(VENDOR), "--force"], check=True, stdout=subprocess.DEVNULL)
    artifact = json.loads((VENDOR / "out/LeanSphincs.sol/LeanSphincs.json").read_text())
    rebuilt = bytes.fromhex(artifact["bytecode"]["object"].removeprefix("0x"))
    compiler = artifact["metadata"]["compiler"]["version"]
    settings = artifact["metadata"]["settings"]
    print(f"rebuilt with            solc {compiler}, optimizer runs {settings['optimizer']['runs']}, "
          f"via IR {settings.get('viaIR', False)}, EVM {settings['evmVersion']}")
    print(f"rebuilt bytecode equal  {rebuilt == creation}")
    if rebuilt != creation:
        failures.append("the rebuilt creation bytecode differs from LeanSphincs.creation.hex")

for failure in failures:
    print(f"FAIL: {failure}")
sys.exit(1 if failures else 0)
