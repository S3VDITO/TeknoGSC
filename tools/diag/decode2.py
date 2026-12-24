import re, sys
ops = {}
for line in open(r"C:\Users\evgen\TeknoGSC-ref\third_party\gsc-tool\src\gsc\engine\iw5_pc_code.cpp", encoding="cp1252", errors="replace"):
    m = re.match(r'\s*\{\s*(0x[0-9A-Fa-f]+),\s*opcode::(\w+)\s*\}', line)
    if m: ops[int(m.group(1), 16)] = m.group(2)
def opsize(op):
    if op in (0x1C,0x0B,0x0A,0x08,0x07,0x06,0x05,0x04): return 4   # CallBuiltin, ScriptLocalMethodCall, GetLocalFunction, GetUnsignedInt? no...
    return {0:1}.get(0,0)
# manual size per context.cpp
S1 = set("OP_CastFieldObject OP_plus OP_GetGameRef OP_GetThisthread OP_greater OP_shift_right OP_dec OP_bit_or OP_equality OP_ClearLocalVariableFieldCached0 OP_notify OP_PreScriptCall OP_GetUndefined OP_SetLocalVariableFieldCached0 OP_GetLevel OP_size OP_AddArray OP_endon OP_shift_left OP_EvalLocalArrayRefCached0 OP_Return OP_SafeSetVariableFieldCached0 OP_GetSelfObject OP_GetGame OP_EvalArray OP_GetSelf OP_End OP_less_equal OP_EvalLocalVariableCached0 OP_EvalLocalVariableCached1 OP_EvalLocalVariableCached2 OP_EvalLocalVariableCached3 OP_EvalLocalVariableCached4 OP_EvalLocalVariableCached5 OP_ScriptMethodCallPointer OP_checkclearparams OP_waittillmatch2 OP_minus OP_greater_equal OP_vector OP_ClearArray OP_DecTop OP_CastBool OP_EvalArrayRef OP_GetZero OP_wait OP_waittill OP_GetAnimObject OP_mod OP_clearparams OP_ScriptFunctionCallPointer OP_EmptyArray OP_BoolComplement OP_less OP_BoolNot OP_waittillFrameEnd OP_waitframe OP_GetLevelObject OP_inc OP_GetAnim OP_SetVariableField OP_divide OP_multiply OP_EvalLocalVariableRefCached0 OP_bit_and OP_voidCodepos OP_inequality OP_bit_ex_or OP_BoolNotAfterAnd OP_IsDefined OP_IsTrue".split())
S2 = set("OP_SetLocalVariableFieldCached OP_RemoveLocalVariables OP_waittillmatch OP_ScriptMethodChildThreadCallPointer OP_GetByte OP_SafeSetWaittillVariableFieldCached OP_CallBuiltinMethodPointer OP_EvalLocalVariableCached OP_ScriptChildThreadCallPointer OP_EvalLocalVariableObjectCached OP_GetNegByte OP_GetAnimTree OP_EvalLocalArrayCached OP_ScriptMethodThreadCallPointer OP_SafeSetVariableFieldCached OP_EvalLocalVariableRefCached OP_ScriptThreadCallPointer OP_ClearLocalVariableFieldCached OP_EvalLocalArrayRefCached OP_CallBuiltinPointer OP_FormalParams".split())
S3 = set("OP_jumpback OP_JumpOnTrueExpr OP_CallBuiltin0 OP_CallBuiltin1 OP_CallBuiltin2 OP_CallBuiltin3 OP_CallBuiltin4 OP_CallBuiltin5 OP_GetBuiltinFunction OP_GetNegUnsignedShort OP_GetBuiltinMethod OP_endswitch OP_GetUnsignedShort OP_JumpOnFalse OP_CallBuiltinMethod0 OP_CallBuiltinMethod1 OP_CallBuiltinMethod2 OP_CallBuiltinMethod3 OP_CallBuiltinMethod4 OP_CallBuiltinMethod5".split())
S4 = set("OP_CallBuiltin OP_ScriptLocalMethodCall OP_ScriptLocalFunctionCall2 OP_ScriptFarFunctionCall2 OP_CallBuiltinMethod OP_GetLocalFunction OP_ScriptLocalFunctionCall".split())
S5 = set("OP_ScriptLocalMethodThreadCall OP_ScriptLocalChildThreadCall OP_ScriptLocalThreadCall OP_GetInteger OP_ScriptLocalMethodChildThreadCall OP_GetFloat OP_switch OP_jump OP_GetUnkxHash OP_GetUnsignedInt OP_GetNegUnsignedInt".split())
S9 = set("OP_GetStatHash OP_GetEnumHash OP_GetDvarHash OP_GetInteger64".split())
def sz(op):
    name = ops.get(op)
    if name in S1: return 1
    if name in S2: return 2
    if name in S3: return 3
    if name in S4: return 4
    if name in S5: return 5
    if name in S9: return 9
    return None
data = {}
for line in open(sys.argv[1], encoding="cp1252"):
    m = re.match(r'([0-9A-F]{8}): ((?:[0-9A-F]{2} )+)', line)
    if m: data[int(m.group(1), 16)] = [int(x,16) for x in m.group(2).split()]
addrs = sorted(data)
blob = []
for a in addrs: blob += data[a]
start = addrs[0]
cur = int(sys.argv[2], 16) if len(sys.argv) > 2 else None
def walk(pc, end):
    lines = []
    while pc < end:
        op = blob[pc]; name = ops.get(op, "??0x%02X" % op); s = sz(op)
        if s is None: return lines, pc
        operand = 0
        if s >= 1 and pc+1 < len(blob): operand = blob[pc+1]
        if s >= 2 and pc+2 < len(blob): operand |= blob[pc+2] << 8
        if s == 4: operand = operand | (blob[pc+3] << 16) if pc+3 < len(blob) else operand
        if s == 5 and pc+4 < len(blob): operand |= blob[pc+3] << 16 | blob[pc+4] << 24
        tag = ""
        if "Jump" in name or name == "OP_jumpback": tag = "   <<"
        if "Builtin" in name and "Pointer" not in name: tag = "   <<BUILTIN"
        if cur and start + pc <= cur < start + pc + 1 + s: tag += "   <<< CODECUR"
        lines.append("%06X: %-38s %s%s" % (start + pc, name + ((" 0x%X" % operand) if s >= 2 and s <= 3 else ((" %d" % operand) if s >= 4 else "")), "", tag))
        pc += 1 + s
    return lines, pc
for align in range(6):
    lines, last = walk(align, len(blob))
    if last >= len(blob) - 6 and any("BUILTIN" in l for l in lines):
        print("=== align %d, walked to %X ===" % (align, start + last))
        for l in lines: print(l)
        break
