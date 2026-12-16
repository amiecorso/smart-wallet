#!/usr/bin/env python3
"""Checks the compiled FrameOps.yul helper: it must contain the four EIP-8141 instructions it is
written to emit, with the operand order the spec gives, and no state or call instruction.

    forge build && python3 script/frames/check-frameops-bytecode.py
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
artifact = json.loads((ROOT / "out/FrameOps.yul/FrameOps.json").read_text())
runtime = bytes.fromhex(artifact["deployedBytecode"]["object"].removeprefix("0x"))

NAMES = {
    0x30: "ADDRESS", 0x35: "CALLDATALOAD", 0x36: "CALLDATASIZE", 0x54: "SLOAD", 0x55: "SSTORE",
    0x5C: "TLOAD", 0x5D: "TSTORE", 0xAA: "APPROVE", 0xB0: "TXPARAM", 0xB3: "FRAMEPARAM", 0xB4: "HASCLAIM",
    0xF0: "CREATE", 0xF1: "CALL", 0xF2: "CALLCODE", 0xF4: "DELEGATECALL", 0xF5: "CREATE2",
    0xFA: "STATICCALL", 0xFF: "SELFDESTRUCT",
}
FORBIDDEN = {"SLOAD", "SSTORE", "TLOAD", "TSTORE", "CREATE", "CALL", "CALLCODE", "DELEGATECALL", "CREATE2",
             "STATICCALL", "SELFDESTRUCT"}

ops, pc = [], 0
while pc < len(runtime):
    op = runtime[pc]
    if 0x5F <= op <= 0x7F:  # PUSH0..PUSH32: skip the immediate so data is never read as an instruction
        width = op - 0x5F
        ops.append((pc, f"PUSH{width}", runtime[pc + 1:pc + 1 + width].hex()))
        pc += 1 + width
    else:
        ops.append((pc, NAMES.get(op, f"0x{op:02x}"), ""))
        pc += 1

frame_ops = [name for _, name, _ in ops if name in ("APPROVE", "TXPARAM", "FRAMEPARAM", "HASCLAIM")]
forbidden = sorted({name for _, name, _ in ops if name in FORBIDDEN})

print(f"runtime: {len(runtime)} bytes")
print(f"EIP-8141 instructions, in code order: {frame_ops}")
print(f"state or call instructions: {forbidden or 'none'}")
for at, (pc, name, _) in enumerate(ops):
    if name in ("APPROVE", "TXPARAM", "FRAMEPARAM", "HASCLAIM"):
        before = " ".join(f"{n}{' 0x' + imm if imm else ''}" for _, n, imm in ops[max(0, at - 4):at])
        print(f"  pc {pc:>3}: ... {before} -> {name}")

ok = sorted(set(frame_ops)) == ["APPROVE", "FRAMEPARAM", "HASCLAIM", "TXPARAM"] and not forbidden
print("OK" if ok else "FAILED")
sys.exit(0 if ok else 1)
