#!/usr/bin/env python3
"""leanSPHINCS keys and signatures for the frames prototype, using the reference Python implementation
from ethereum/lean-sphincs (evm/sphincs.py at commit e03316dff00781c6e11a9ddaba15d3f6b63a87d5, the
revision EIP-8141 names). That file is not copied here: point LEAN_SPHINCS_EVM_DIR at a checkout's evm/.

    leansphincs.py pubkey <seed-hex>             prints the 36-byte public key
    leansphincs.py sign <seed-hex> <message-hex> prints the 5,646-byte signature of a 36-byte message

Key generation takes about two minutes in pure Python, so the expanded key is cached under .cache/.
For test keys only: the seed is passed on the command line and the cache holds the secret key.
"""
import hashlib
import os
import pathlib
import pickle
import sys

sys.path.insert(0, os.environ["LEAN_SPHINCS_EVM_DIR"])
import sphincs  # noqa: E402

CACHE = pathlib.Path(__file__).resolve().parents[1] / ".cache"


def expanded_key(seed: bytes):
    path = CACHE / f"leansphincs-{hashlib.sha256(seed).hexdigest()[:16]}.pkl"
    if path.exists():
        return pickle.loads(path.read_bytes())
    key = sphincs.keygen(seed, sphincs.STANDARD)
    CACHE.mkdir(exist_ok=True)
    path.write_bytes(pickle.dumps(key))
    return key


def main():
    command, seed = sys.argv[1], bytes.fromhex(sys.argv[2].removeprefix("0x"))
    assert len(seed) == 32, "the seed is 32 bytes"
    public_key, secret_key = expanded_key(seed)
    if command == "pubkey":
        print("0x" + public_key.hex())
    elif command == "sign":
        message = bytes.fromhex(sys.argv[3].removeprefix("0x"))
        signature = sphincs.sign(secret_key, message)
        assert sphincs.verify(public_key, message, signature)
        print("0x" + signature.hex())
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
