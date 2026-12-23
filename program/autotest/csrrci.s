# TAG = csrrci
# uimm sits in the rs1 field, so the registers it names (x20, x12, x16, x28, x4)
# hold other values: a CPU that uses rs1 instead of the immediate is caught. Only
# uimm = 0 skips the write (not rd = x0), but a rewrite of the same value would
# not show.
# mtvec and mepc force bits 1:0 to 0: the values used are multiples of 4.
    .text
    li     x1, 0x1234567C      # low byte 0111 1100: bits 2..6 set
    li     x4, -4              # FFFFFFFC
    li     x20, 0x0000ABC0
    li     x12, 0x00000F00
    li     x16, 0x0000DE00
    li     x28, 0x0000DEF0
    csrrw  x0,  mtvec, x1      # start value: mtvec = 1234567C
    csrrci x31, mtvec, 0x14    # old: 1234567C, mtvec = 12345668
    csrrci x31, mtvec, 0x0C    # old: 12345668, mtvec = 12345660 (bit 2 was already clear)
    csrrci x31, mtvec, 0       # uimm = 0: reads 12345660
    csrrci x31, mtvec, 0       # still 12345660
    csrrw  x0,  mtvec, x1      # back to 1234567C
    csrrci x0,  mtvec, 0x10    # rd = x0 still writes: mtvec = 1234566C
    csrrci x31, mtvec, 0       # 1234566C
    csrrw  x0,  mepc, x4       # mepc = FFFFFFFC
    csrrci x31, mepc, 0x1C     # old: FFFFFFFC, mepc = FFFFFFE0
    csrrci x31, mepc, 0x04     # old: FFFFFFE0, bit 2 already clear: mepc unchanged
    csrrci x31, mepc, 0        # FFFFFFE0
    csrrci x31, mtvec, 0       # 1234566C: the mepc writes left mtvec alone
done:
    j      done
    # max_cycle 300
    # pout_start
    # 1234567C
    # 12345668
    # 12345660
    # 12345660
    # 1234566C
    # FFFFFFFC
    # FFFFFFE0
    # FFFFFFE0
    # 1234566C
    # pout_end
