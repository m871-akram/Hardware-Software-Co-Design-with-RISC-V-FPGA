# TAG = csrrc
# x2 covers some set bits of x1 and some clear ones, so clear, set (CSRRS) and
# overwrite (CSRRW) give different values. Only rs1 = x0 skips the write (not
# rd = x0), but a rewrite of the same value would not show here.
# mtvec and mepc force bits 1:0 to 0: the values used are multiples of 4.
    .text
    li     x1, 0x12345678
    li     x2, 0x0F0F0F0C
    li     x3, 0x10000000
    li     x4, -4              # FFFFFFFC
    csrrw  x0,  mtvec, x1      # start value: mtvec = 12345678
    csrrc  x31, mtvec, x2      # old: 12345678, mtvec = 12345678 AND F0F0F0F3 = 10305070
    csrrc  x31, mtvec, x0      # rs1 = x0: still 10305070
    csrrc  x0,  mtvec, x3      # rd = x0 still writes: mtvec = 00305070
    csrrc  x31, mtvec, x0      # 00305070
    csrrc  x31, mtvec, x2      # bits of x2 already clear: old 00305070, mtvec unchanged
    csrrc  x31, mtvec, x0      # 00305070
    csrrw  x0,  mepc, x4       # mepc = FFFFFFFC
    csrrc  x31, mepc, x1       # old: FFFFFFFC, mepc = EDCBA984
    csrrc  x31, mepc, x2       # old: EDCBA984, mepc = E0C0A080
    csrrc  x31, mepc, x0       # E0C0A080
    csrrc  x31, mtvec, x0      # 00305070: the mepc writes left mtvec alone
done:
    j      done
    # max_cycle 300
    # pout_start
    # 12345678
    # 10305070
    # 00305070
    # 00305070
    # 00305070
    # FFFFFFFC
    # EDCBA984
    # E0C0A080
    # 00305070
    # pout_end
