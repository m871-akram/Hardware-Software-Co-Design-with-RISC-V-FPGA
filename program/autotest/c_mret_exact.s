# TAG = c_mret_exact
# MRET is one exact word, 0x30200073. Other SYSTEM words with funct3 = 000
# (sret, uret, or mret with a non-zero rd or rs1 field) and SYSTEM funct3 = 100
# (reserved) are not implemented: each must restart the program at 0x1000
# (§3.1). This catches a decoder that only looks at some of the fields
# (the funct3 = 100 word is restarted by the CSR whitelist as well).
# Old bug: every SYSTEM word with funct3 = 000 ran as MRET (jump to mepc).
#
# Registers survive a restart (S_Error/S_Init only reload PC), so x10 counts
# the passes. Pass k writes k to x31, then tries word k:
#   pass 0-4 : a near-miss word, must restart. If it runs as MRET it jumps to
#              mepc ('ran_as_mret', 00BAD000); if it does nothing it falls into
#              'escaped' (E5C00000)
#   pass 5   : the real mret must jump to mepc, here 'real_mret' (600D0000)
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
    .word 0x30204073            # mret with funct3 = 100 (reserved); its CSR field
                                # 0x302 is not implemented either, so the CSR
                                # whitelist alone already restarts it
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
