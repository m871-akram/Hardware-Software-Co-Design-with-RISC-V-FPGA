# TAG = mret_exact
# MRET is the exact word 0x30200073. sret, uret, mret with a non-zero rd or rs1
# field and SYSTEM funct3 = 100 are not implemented: each must restart the
# program at 0x1000 (course §3.1), so the decoder has to check every field.
# Registers survive a restart (S_Error/S_Init only reload PC), so x10 counts
# the passes: 0 to 4 try one near miss each (00BAD000 if it ran as MRET,
# E5C00000 if it did nothing), 5 tries the real mret (600D0000).
    .text
    addi  x31, x10, 0           # pass number: 0, 1, ...
    la    x1, ran_as_mret
    csrrw x0, mepc, x1
    addi  x11, x10, 0           # x11 = word to try in this pass
    addi  x10, x10, 1
    beq   x11, x0, try0
    addi  x11, x11, -1
    beq   x11, x0, try1
    addi  x11, x11, -1
    beq   x11, x0, try2
    addi  x11, x11, -1
    beq   x11, x0, try3
    addi  x11, x11, -1
    beq   x11, x0, try4
    la    x1, real_mret         # pass 5: all near-misses restarted
    csrrw x0, mepc, x1
    mret
    j     escaped

try0:
    .word 0x10200073            # sret
    j     escaped
try1:
    .word 0x00200073            # uret
    j     escaped
try2:
    .word 0x30200FF3            # mret with rd = x31
    j     escaped
try3:
    .word 0x30208073            # mret with rs1 = x1
    j     escaped
try4:
    .word 0x30204073            # mret with funct3 = 100: the CSR whitelist also
                                # restarts it (0x302 is not in its list)
    j     escaped
ran_as_mret:
    lui   x31, 0xBAD
    j     .
escaped:
    lui   x31, 0xE5C00
    j     .
real_mret:
    lui   x31, 0x600D0
    j     .

    # max_cycle 1500
    # pout_start
    # 00000000
    # 00000001
    # 00000002
    # 00000003
    # 00000004
    # 00000005
    # 600D0000
    # pout_end
