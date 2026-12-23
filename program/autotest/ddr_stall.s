# TAG = ddr_stall
# Listed in program/sequence_tag_local: needs this repo's vhd/bench/tb_autotest.vhd (its DDR test device and ddr_busy); fails with the course kit's.
# Store back-pressure (CPU input mem_busy), as used by the DDR framebuffer
# store path: PROC_AXI raises busy while its 16-entry store FIFO is full.
# vhd/bench/tb_autotest.vhd has a DDR-like test device at 0x8000_0000
# (C_DDR_TEST): after each store it takes, it stays busy for a few cycles
# (pattern 5,2,9,4,13,0,7,20 cycles), and a store offered while it is busy
# is LOST, as in hardware, and counted in DROPS. In S_ecriture_Mem the CPU
# must hold the store (mem_ce = mem_we = 0) while mem_busy = 1, then issue
# it exactly once; loads must not wait for mem_busy.
# Checks: a load made while the device is busy is served at once (PROBE),
# then every one of the 17 stores arrived exactly once (COUNT, DROPS), in
# order, with its data and address (LOG_DATA(i), LOG_ADDR(i)).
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
    # burst of 16 back-to-back stores, offsets 0, 4, ..., 60: with the busy
    # pattern, about half of them find the device still busy and must wait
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
    lw    x31, 0x400(x20)      # LOG_DATA(0)
    lw    x31, 0x600(x20)      # LOG_ADDR(0)
    lw    x31, 0x404(x20)      # LOG_DATA(1)
    lw    x31, 0x604(x20)      # LOG_ADDR(1)
    lw    x31, 0x408(x20)      # LOG_DATA(2)
    lw    x31, 0x608(x20)      # LOG_ADDR(2)
    lw    x31, 0x40C(x20)      # LOG_DATA(3)
    lw    x31, 0x60C(x20)      # LOG_ADDR(3)
    lw    x31, 0x410(x20)      # LOG_DATA(4)
    lw    x31, 0x610(x20)      # LOG_ADDR(4)
    lw    x31, 0x414(x20)      # LOG_DATA(5)
    lw    x31, 0x614(x20)      # LOG_ADDR(5)
    lw    x31, 0x418(x20)      # LOG_DATA(6)
    lw    x31, 0x618(x20)      # LOG_ADDR(6)
    lw    x31, 0x41C(x20)      # LOG_DATA(7)
    lw    x31, 0x61C(x20)      # LOG_ADDR(7)
    lw    x31, 0x420(x20)      # LOG_DATA(8)
    lw    x31, 0x620(x20)      # LOG_ADDR(8)
    lw    x31, 0x424(x20)      # LOG_DATA(9)
    lw    x31, 0x624(x20)      # LOG_ADDR(9)
    lw    x31, 0x428(x20)      # LOG_DATA(10)
    lw    x31, 0x628(x20)      # LOG_ADDR(10)
    lw    x31, 0x42C(x20)      # LOG_DATA(11)
    lw    x31, 0x62C(x20)      # LOG_ADDR(11)
    lw    x31, 0x430(x20)      # LOG_DATA(12)
    lw    x31, 0x630(x20)      # LOG_ADDR(12)
    lw    x31, 0x434(x20)      # LOG_DATA(13)
    lw    x31, 0x634(x20)      # LOG_ADDR(13)
    lw    x31, 0x438(x20)      # LOG_DATA(14)
    lw    x31, 0x638(x20)      # LOG_ADDR(14)
    lw    x31, 0x43C(x20)      # LOG_DATA(15)
    lw    x31, 0x63C(x20)      # LOG_ADDR(15)
    lw    x31, 0x440(x20)      # LOG_DATA(16)
    lw    x31, 0x640(x20)      # LOG_ADDR(16)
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
