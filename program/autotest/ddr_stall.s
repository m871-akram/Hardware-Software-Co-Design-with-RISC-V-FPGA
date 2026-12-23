# TAG = ddr_stall
# Store back-pressure: while mem_busy = 1 (on the board, PROC_AXI's store FIFO is
# full) the CPU must hold the store, then issue it exactly once; loads never wait.
# The DDR test device of tb_autotest stays busy 0 to 20 cycles after each store it
# takes. A store offered meanwhile is lost, as in hardware, and counted in DROPS;
# the others are counted in COUNT and logged in order.
    .text
    lui   x1, 0x80000          # x1  = 0x8000_0000: store sink
    lui   x20, 0x80001
    addi  x20, x20, -2048      # x20 = 0x8000_0800: device registers
    # 16 values, prepared first so that the 16 stores are back to back
    li    x2, 0xD5000011
    li    x3, 0xD5000022
    li    x4, 0xD5000033
    li    x5, 0xD5000044
    li    x6, 0xD5000055
    li    x7, 0xD5000066
    li    x8, 0xD5000077
    li    x9, 0xD5000088
    li    x10, 0xD5000099
    li    x11, 0xD50000AA
    li    x12, 0xD50000BB
    li    x13, 0xD50000CC
    li    x14, 0xD50000DD
    li    x15, 0xD50000EE
    li    x16, 0xD50000FF
    li    x17, 0xD5000110
    # with the busy pattern, about half of these stores must wait
    sw    x2, 0(x1)
    sw    x3, 4(x1)
    sw    x4, 8(x1)
    sw    x5, 12(x1)
    sw    x6, 16(x1)
    sw    x7, 20(x1)
    sw    x8, 24(x1)
    sw    x9, 28(x1)
    sw    x10, 32(x1)
    sw    x11, 36(x1)
    sw    x12, 40(x1)
    sw    x13, 44(x1)
    sw    x14, 48(x1)
    sw    x15, 52(x1)
    sw    x16, 56(x1)
    sw    x17, 60(x1)
    # loads must not wait for busy: keep the device busy 40 cycles after
    # the next store, and read PROBE right after it
    li    x18, 40
    sw    x18, 12(x20)         # CTRL = 40 busy cycles per store
    li    x19, 0xD5000777
    sw    x19, 64(x1)          # 17th store: device busy for 40 cycles
    lw    x31, 8(x20)          # PROBE = 1: the load did not wait
    li    x21, 12              # let the 40 busy cycles pass
wait_idle:
    addi  x21, x21, -1
    bnez  x21, wait_idle
    lw    x31, 8(x20)          # PROBE = 0: no longer busy
    lw    x31, 0(x20)          # COUNT = 17 stores taken
    lw    x31, 4(x20)          # DROPS = 0 stores lost
    # the log: each store once, in program order, with its data and offset
    .set  i, 0
    .rept 17
    lw    x31, 0x400+4*i(x20)  # LOG_DATA(i)
    lw    x31, 0x600+4*i(x20)  # LOG_ADDR(i)
    .set  i, i + 1
    .endr
    j     .

    # max_cycle 3000
    # pout_start
    # 00000001
    # 00000000
    # 00000011
    # 00000000
    # D5000011
    # 00000000
    # D5000022
    # 00000004
    # D5000033
    # 00000008
    # D5000044
    # 0000000C
    # D5000055
    # 00000010
    # D5000066
    # 00000014
    # D5000077
    # 00000018
    # D5000088
    # 0000001C
    # D5000099
    # 00000020
    # D50000AA
    # 00000024
    # D50000BB
    # 00000028
    # D50000CC
    # 0000002C
    # D50000DD
    # 00000030
    # D50000EE
    # 00000034
    # D50000FF
    # 00000038
    # D5000110
    # 0000003C
    # D5000777
    # 00000040
    # pout_end
