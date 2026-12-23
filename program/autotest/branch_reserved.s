# TAG = branch_reserved
# The BRANCH opcode (1100011) with funct3 = 010 or 011 is a reserved encoding:
# RV32I has no such branch. Like any unimplemented instruction it must
# restart the program at 0x1000 (§3.1).
# Old bug: the branch decode had no 'else' for these two values, so the FSM
# stayed in S_Decode forever and the CPU hung (TIMEOUT).
#
# Registers survive a restart (S_Error/S_Init only reload PC), so x10 counts
# the passes: pass 0 tries funct3 = 010, pass 1 tries funct3 = 011, pass 2
# writes 600D0000. A reserved branch that does not restart falls into
# 'escaped' (E5C00000); one that is taken loops on itself (TIMEOUT).
    .text
    addi  x31, x10, 0           # pass number: 0, 1, 2
    addi  x11, x10, 0           # x11 = check to run in this pass
    addi  x10, x10, 1
    beq   x11, x0, try010
    addi  x11, x11, -1
    beq   x11, x0, try011
    lui   x31, 0x600D0          # both reserved branches restarted
    j     .
try010:
    .word 0x00002063            # BRANCH funct3 = 010, rs1 = rs2 = x0, offset 0
    j     escaped
try011:
    .word 0x00003063            # BRANCH funct3 = 011, rs1 = rs2 = x0, offset 0
    j     escaped
escaped:
    lui   x31, 0xE5C00
    j     .

    # max_cycle 600
    # pout_start
    # 00000000
    # 00000001
    # 00000002
    # 600D0000
    # pout_end
