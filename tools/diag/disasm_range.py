#!/usr/bin/env python3
# -*- coding: ascii -*-
# Linear disassembler for xsk iw5_pc code blobs (.cache *.code files).
# Usage: python tools/diag/disasm_range.py <path.code> <startHex> [endHex] [codecurHex]
# Sizes mirror third_party/gsc-tool/src/gsc/disassembler.cpp for the iw5_pc feature set
# (farcall v2 on => far ops carry an i32 displacement in the code stream; tok4 off =>
# field ids are u16; strings u16). Function names resolve from a sidecar .imports file
# (F <off> <name> records); builtin names from xsk's iw5_pc_func/meth tables.
import re, sys, os

GSC_TOOL = os.path.join(os.path.dirname(__file__), "..", "..", "third_party", "gsc-tool",
                        "src", "gsc", "engine")

ops = {}
for line in open(os.path.join(GSC_TOOL, "iw5_pc_code.cpp"), encoding="cp1252", errors="replace"):
    m = re.match(r'\s*\{\s*(0x[0-9A-Fa-f]+),\s*opcode::(\w+)\s*\}', line)
    if m: ops[int(m.group(1), 16)] = m.group(2)

builtins = {}
for tbl in ("iw5_pc_func.cpp", "iw5_pc_meth.cpp"):
    p = os.path.join(GSC_TOOL, tbl)
    if os.path.exists(p):
        for line in open(p, encoding="cp1252", errors="replace"):
            m = re.match(r'\s*\{\s*(0x[0-9A-Fa-f]+|\d+),\s*"(\w+)"\s*\}', line)
            if m: builtins[int(m.group(1), 0)] = m.group(2)

SZ1_NO_OPERAND = ("OP_CastFieldObject OP_plus OP_GetGameRef OP_GetThisthread OP_greater "
    "OP_shift_right OP_dec OP_bit_or OP_equality OP_ClearLocalVariableFieldCached0 OP_notify "
    "OP_PreScriptCall OP_GetUndefined OP_SetLocalVariableFieldCached0 OP_GetLevel OP_size "
    "OP_AddArray OP_endon OP_shift_left OP_EvalLocalArrayRefCached0 OP_Return "
    "OP_SafeSetVariableFieldCached0 OP_GetSelfObject OP_GetGame OP_EvalArray OP_GetSelf OP_End "
    "OP_less_equal OP_EvalLocalVariableCached0 OP_EvalLocalVariableCached1 "
    "OP_EvalLocalVariableCached2 OP_EvalLocalVariableCached3 OP_EvalLocalVariableCached4 "
    "OP_EvalLocalVariableCached5 OP_ScriptMethodCallPointer OP_checkclearparams OP_waittillmatch2 "
    "OP_minus OP_greater_equal OP_vector OP_ClearArray OP_DecTop OP_CastBool OP_EvalArrayRef "
    "OP_GetZero OP_wait OP_waittill OP_GetAnimObject OP_mod OP_clearparams "
    "OP_ScriptFunctionCallPointer OP_EmptyArray OP_BoolComplement OP_less OP_BoolNot "
    "OP_waittillFrameEnd OP_waitframe OP_GetLevelObject OP_inc OP_GetAnim OP_SetVariableField "
    "OP_divide OP_multiply OP_EvalLocalVariableRefCached0 OP_bit_and OP_voidCodepos OP_inequality "
    "OP_bit_ex_or OP_BoolNotAfterAnd OP_IsDefined OP_IsTrue").split()
SZ2_U8 = ("OP_GetByte OP_GetNegByte OP_waittillmatch OP_ClearLocalVariableFieldCached "
    "OP_SetLocalVariableFieldCached OP_RemoveLocalVariables OP_EvalLocalVariableRefCached "
    "OP_EvalLocalArrayRefCached OP_SafeSetVariableFieldCached OP_EvalLocalVariableCached "
    "OP_SafeSetWaittillVariableFieldCached OP_EvalLocalVariableObjectCached OP_EvalLocalArrayCached "
    "OP_CreateLocalVariable OP_EvalNewLocalArrayRefCached0 OP_SafeCreateVariableFieldCached "
    "OP_SetNewLocalVariableFieldCached0 OP_CallBuiltinPointer OP_CallBuiltinMethodPointer "
    "OP_ScriptThreadCallPointer OP_ScriptChildThreadCallPointer OP_ScriptMethodThreadCallPointer "
    "OP_ScriptMethodChildThreadCallPointer OP_GetAnimTree").split()
SZ3_FIELD = ("OP_EvalSelfFieldVariable OP_SetLevelFieldVariableField OP_ClearFieldVariable "
    "OP_EvalFieldVariable OP_EvalFieldVariableRef OP_EvalLevelFieldVariable "
    "OP_SetAnimFieldVariableField OP_SetSelfFieldVariableField OP_EvalAnimFieldVariableRef "
    "OP_EvalLevelFieldVariableRef OP_EvalAnimFieldVariable OP_EvalSelfFieldVariableRef").split()
# xsk disassemble_jump: JumpOnFalse/JumpOnTrue (+Expr variants) = op + i16,
# target = index+3+i16; OP_jumpback = op + u16, target = index+3-u16;
# OP_jump = op + i32, target = index+5+i32. OP_GetAnimation carries a u32
# index; OP_switch an i32 displacement (both 5 bytes total).
SZ3_U16 = ("OP_GetUnsignedShort OP_GetNegUnsignedShort OP_GetString OP_GetIString "
    "OP_jumpback OP_JumpOnTrueExpr OP_JumpOnTrue OP_JumpOnFalseExpr OP_JumpOnFalse "
    "OP_CallBuiltin0 OP_CallBuiltin1 OP_CallBuiltin2 OP_CallBuiltin3 OP_CallBuiltin4 "
    "OP_CallBuiltin5 OP_GetBuiltinFunction OP_GetNegUnsignedShort OP_GetBuiltinMethod "
    "OP_endswitch_hint OP_CallBuiltinMethod0 OP_CallBuiltinMethod1 OP_CallBuiltinMethod2 "
    "OP_CallBuiltinMethod3 OP_CallBuiltinMethod4 OP_CallBuiltinMethod5 "
    "OP_GetLocalFunction OP_ScriptLocalFunctionCall2 OP_ScriptLocalFunctionCall "
    "OP_ScriptLocalMethodCall OP_ScriptLocalThreadCall OP_ScriptLocalChildThreadCall "
    "OP_ScriptLocalMethodThreadCall OP_ScriptLocalMethodChildThreadCall").split()
SZ4_U32 = ("OP_GetUnsignedInt OP_GetNegUnsignedInt OP_GetInteger OP_GetFloat OP_GetUnkxHash "
    "OP_GetAnimation OP_switch").split()
SZ5_FAR = ("OP_CallBuiltin OP_jump OP_ScriptFarFunctionCall2 "
    "OP_ScriptFarFunctionCall OP_ScriptFarMethodCall OP_GetFarFunction OP_CallBuiltinMethod "
    "OP_ScriptFarThreadCall OP_ScriptFarChildThreadCall OP_ScriptFarMethodThreadCall "
    "OP_ScriptFarMethodChildThreadCall").split()
SZ9 = ("OP_GetInteger64 OP_GetStatHash OP_GetEnumHash OP_GetDvarHash").split()

def size_of(name):
    if name in SZ1_NO_OPERAND: return 1
    if name in SZ2_U8: return 2
    if name in SZ3_U16 or name in SZ3_FIELD: return 3
    if name in SZ4_U32: return 4
    if name in SZ5_FAR: return 5
    if name in SZ9: return 9
    if name == "OP_GetVector": return 13
    return None

JUMPS = ("OP_jump OP_jumpback OP_JumpOnFalse OP_JumpOnTrue OP_JumpOnFalseExpr OP_JumpOnTrueExpr").split()
FAR_OPS = ("OP_ScriptFarFunctionCall2 OP_ScriptFarFunctionCall OP_ScriptFarMethodCall "
    "OP_GetFarFunction OP_ScriptFarThreadCall OP_ScriptFarChildThreadCall "
    "OP_ScriptFarMethodThreadCall OP_ScriptFarMethodChildThreadCall").split()

def load_funcs(codepath):
    scpath = codepath[:-len(".code")] + ".imports" if codepath.endswith(".code") else None
    funcs = []
    if scpath and os.path.exists(scpath):
        for line in open(scpath, encoding="cp1252", errors="replace"):
            if line.startswith("F "):
                parts = line.split()
                funcs.append((int(parts[1]), parts[2]))
        funcs.sort()
    return funcs

def main():
    path = sys.argv[1]
    start = int(sys.argv[2], 16)
    end = int(sys.argv[3], 16) if len(sys.argv) > 3 else None
    codecur = int(sys.argv[4], 16) if len(sys.argv) > 4 else None
    data = open(path, "rb").read()
    if end is None: end = len(data)
    funcs = load_funcs(path)
    def func_at(pc):
        cur = None
        for off, name in funcs:
            if off <= pc: cur = (off, name)
            else: break
        return cur
    # sidecar import sites: I <operandOff> <script> <func> -> annotate far calls
    imports = {}
    scpath = path[:-len(".code")] + ".imports" if path.endswith(".code") else None
    if scpath and os.path.exists(scpath):
        for line in open(scpath, encoding="cp1252", errors="replace"):
            if line.startswith("I "):
                parts = line.split()
                imports[int(parts[1])] = (parts[2], parts[3])
    pc = start
    curfn = func_at(pc)
    print("; func %s (0x%X)" % (curfn[1], curfn[0]) if curfn else "; no func record")
    while pc < end:
        fn = func_at(pc)
        if fn != curfn:
            curfn = fn
            print("---------- %s (0x%X) ----------" % (fn[1], fn[0]) if fn else "---------- ?? ----------")
        op = data[pc]; name = ops.get(op, "??0x%02X" % op); s = size_of(name)
        if s is None:
            print("%06X: %s  <SIZE UNKNOWN>" % (pc, name)); pc += 1; continue
        opnd = int.from_bytes(data[pc+1:pc+s], "little") if s >= 2 and pc+s <= len(data) else 0
        extra = ""
        if name in ("OP_CallBuiltin0","OP_CallBuiltin1","OP_CallBuiltin2","OP_CallBuiltin3",
                    "OP_CallBuiltin4","OP_CallBuiltin5","OP_GetBuiltinFunction","OP_GetBuiltinMethod",
                    "OP_CallBuiltinMethod0","OP_CallBuiltinMethod1","OP_CallBuiltinMethod2",
                    "OP_CallBuiltinMethod3","OP_CallBuiltinMethod4","OP_CallBuiltinMethod5"):
            extra = "  ; %s" % builtins.get(opnd, "b?%d" % opnd)
        elif name in ("OP_CallBuiltin", "OP_CallBuiltinMethod"):
            cnt = data[pc+1]; bid = int.from_bytes(data[pc+2:pc+4], "little")
            extra = "  ; %s (%d args)" % (builtins.get(bid, "b?%d" % bid), cnt)
        elif name in JUMPS:
            if name == "OP_jumpback":
                tgt = pc + 3 - opnd
            elif name == "OP_jump":
                tgt = pc + 5 + (opnd - (1 << 32) if opnd >= (1 << 31) else opnd)
            else:  # JumpOnFalse/JumpOnTrue (+Expr): op + i16
                o = opnd - (1 << 16) if opnd >= (1 << 15) else opnd
                tgt = pc + 3 + o
            extra = "  -> 0x%X" % tgt
        elif name in FAR_OPS:
            # v2: i32 displacement; 4th byte = thread flag for thread ops; linked => disp*4
            disp = opnd & 0xFFFFFF
            th = (opnd >> 24) & 0xFF
            if disp:
                tgt = ((pc + 1) + disp * 4) & 0xFFFFFFFF
                extra = "  ; disp=%06X th=%02X -> site 0x%08X" % (disp, th, tgt)
                imp = imports.get(pc + 1)
                if imp: extra += " [%s::%s]" % (imp[0], imp[1])
            else:
                extra = "  ; UNLINKED operand 0"
        elif name in SZ3_FIELD:
            extra = "  ; field id 0x%X" % opnd
        mark = ""
        if codecur is not None and pc <= codecur < pc + s + 1: mark = "   <<< CODECUR"
        print("%06X: %-38s 0x%0*X%s%s" % (pc, name, max(2, (s-1)*2), opnd, extra, mark))
        pc += s

if __name__ == "__main__":
    main()
