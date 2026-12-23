# TAG = csrrw
# CSRRW writes the CSR even when rs1 = x0. Each read returns what the previous
# instruction wrote, so every value checks one read and one write.
# mtvec and mepc force bits 1:0 to 0: the values used are multiples of 4.
    .text
    li     x1, 0x12345678
    li     x2, 0x0ABCDEF0
    li     x3, 0x00FF00FC
    csrrw  x0,  mtvec, x1      # rd = x0: write only, mtvec = 12345678
    csrrw  x31, mtvec, x2      # old: 12345678, mtvec = 0ABCDEF0
    csrrw  x31, mtvec, x0      # old: 0ABCDEF0, mtvec = 0 (rs1 = x0 still writes)
    csrrw  x31, mtvec, x1      # old: 00000000 (proves the zero write), mtvec = 12345678
    csrrw  x3,  mtvec, x3      # rd = rs1 (swap): x3 = 12345678, mtvec = 00FF00FC
    csrrw  x31, mtvec, x3      # old: 00FF00FC, mtvec = 12345678 (the value x3 received)
    csrrw  x31, mtvec, x0      # old: 12345678, mtvec = 0
    csrrw  x0,  mepc, x2       # mepc = 0ABCDEF0
    csrrw  x0,  mtvec, x1      # mtvec = 12345678
    csrrw  x31, mepc, x1       # old: 0ABCDEF0 (writing mtvec left mepc alone), mepc = 12345678
    csrrw  x31, mtvec, x0      # old: 12345678 (writing mepc left mtvec alone), mtvec = 0
    csrrw  x31, mepc, x0       # old: 12345678, mepc = 0
    csrrw  x31, mepc, x0       # old: 00000000
done:
    j      done
    # max_cycle 300
    # pout_start
    # 12345678
    # 0ABCDEF0
    # 00000000
    # 00FF00FC
    # 12345678
    # 0ABCDEF0
    # 12345678
    # 12345678
    # 00000000
    # pout_end
