/// EIP-8141 frame-transaction instructions for Solidity accounts.
///
/// Solidity cannot emit HASCLAIM, TXPARAM, FRAMEPARAM or APPROVE, so an account calls this helper
/// for them. The helper holds no state. `FrameOps.sol` is the Solidity side.
///
/// Calldata is `op || args`, one 32-byte word each:
///
///   1  HAS_SIG_HASH_CLAIM(verifier, key) -> bool
///      Whether a proof frame of this transaction proves the claim
///      (verifier, key, canonical signature hash). Call with STATICCALL.
///
///   2  APPROVE()
///      APPROVE with every scope the current frame's flags allow. Must be reached by
///      DELEGATECALL, because APPROVE requires ADDRESS to be the frame's target. It ends the
///      DELEGATECALL like RETURN, with no data.
///
/// Outside a frame transaction each instruction halts, so both operations fail.
/// Spec: EIP-8141 at ethereum/EIPs 2a8d5a46622e01fe04eb602965c33fdd1cc6d57f.
object "FrameOps" {
    code {
        let size := datasize("runtime")
        datacopy(0, dataoffset("runtime"), size)
        setimmutable(0, "self", address())
        return(0, size)
    }

    object "runtime" {
        code {
            switch calldataload(0)
            case 1 {
                if iszero(eq(calldatasize(), 96)) { revert(0, 0) }
                mstore(0, hasClaim(calldataload(32), calldataload(64), txParam(0x08)))
                return(0, 32)
            }
            case 2 {
                if iszero(eq(calldatasize(), 32)) { revert(0, 0) }
                // A direct call would make the helper itself the approving account.
                if eq(address(), loadimmutable("self")) { revert(0, 0) }
                approve(frameParam(txParam(0x0a), 0x06))
            }
            default { revert(0, 0) }

            // ---- EIP-8141 instructions. `verbatim` pushes its last argument first, so the first
            //      argument listed ends up on top of the stack.

            // TXPARAM (0xb0): 0x08 is the canonical signature hash, 0x0a the current frame index.
            function txParam(param) -> value {
                value := verbatim_1i_1o(hex"b0", param)
            }

            // FRAMEPARAM (0xb3): frameIndex on top, then param. 0x06 is the frame's allowed scope.
            function frameParam(frameIndex, param) -> value {
                value := verbatim_2i_1o(hex"b3", frameIndex, param)
            }

            // HASCLAIM (0xb4): verifier on top, then key, then msg.
            function hasClaim(verifier, key, msg) -> holds {
                holds := verbatim_3i_1o(hex"b4", verifier, key, msg)
            }

            // APPROVE (0xaa): offset on top, then length, then scope. Returns no data.
            function approve(scope) {
                verbatim_3i_0o(hex"aa", 0, 0, scope)
            }
        }
    }
}
