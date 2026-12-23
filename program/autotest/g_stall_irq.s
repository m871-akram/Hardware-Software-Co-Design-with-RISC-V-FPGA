# TAG = g_stall_irq
# Listed in program/sequence_tag_local: needs this repo's vhd/bench/tb_autotest.vhd (its DDR test device and ddr_busy); fails with the course kit's.
# An interrupt that becomes pending while the CPU waits on a store to the
# DDR (mem_busy = '1', CPU_PC state S_ecriture_Mem) is taken only once that
# store is done: the store is made exactly once, and mepc is the instruction
# after it. The DDR test device of tb_autotest stands in for PROC_AXI:
# registers at 0x8000_0800 (COUNT +0, DROPS +4, CTRL +0xC), log of the
# stores taken at 0x8000_0C00 (data) and 0x8000_0E00 (byte offset).
# CTRL = 300 makes the device busy for 300 cycles after each store taken,
# so the second store waits about 280 cycles; the CLINT timer fires about
# 100 cycles after the first store, in the middle of that wait (a wide margin
# on both sides, so small changes in CPU timing cannot move it out).
    .text
    la    x1, handler
    csrrw x0, mtvec, x1        # trap vector
    lui   x2, 0x02004          # x2 = mtimecmp (low word at +0, high word at +4)
    addi  x3, x0, -1
    sw    x3, 4(x2)            # high = FFFFFFFF: no match while we program it
    sw    x0, 0(x2)
    addi  x1, x0, 0x80
    csrrs x0, mie, x1          # mie.MTIE (bit 7)
    csrrsi x0, mstatus, 8      # mstatus.MIE (bit 3)
    li    x1, 0x80000000       # x1 = DDR test device, store sink
    li    x20, 0x80000800      # x20 = its registers
    li    x18, 300
    sw    x18, 12(x20)         # CTRL = 300 busy cycles after each store
    li    x8, 0xA1
    sw    x8, 0(x1)            # store 1: taken at once, device busy 300 cycles
    lui   x6, 0x0200C
    lw    x7, -8(x6)           # x7 = mtime low word (0x0200BFF8)
    addi  x7, x7, 100
    sw    x7, 0(x2)            # deadline = now + 100 cycles
    sw    x0, 4(x2)            # high = 0: the timer is armed
    li    x9, 0xB2
    sw    x9, 4(x1)            # store 2: waits for the device; the timer fires
after:
    lui   x31, 0x600D0         # 600D0000: back from the handler
    lw    x31, 0(x20)          # 00000002: COUNT, both stores made, once each
    lw    x31, 4(x20)          # 00000000: DROPS, no store offered while busy
    lw    x31, 0x404(x20)      # 000000B2: LOG_DATA(1), data of store 2
    lw    x31, 0x604(x20)      # 00000004: LOG_ADDR(1), its byte offset
done:
    j     done
handler:
    addi  x3, x0, -1
    sw    x3, 4(x2)            # disarm the timer (high = FFFFFFFF)
    csrrs x5, mepc, x0         # x5 = mepc
    la    x4, after
    sub   x31, x5, x4          # 00000000: mepc == after (the store is done)
    lw    x11, -8(x6)          # x11 = mtime now
    sub   x12, x11, x7         # cycles since the deadline
    sltiu x13, x12, 101
    xori  x31, x13, 1          # 00000001: taken > 100 cycles after the deadline,
                               # i.e. the interrupt waited for the store
    mret
    # max_cycle 3000
    # pout_start
    # 00000000
    # 00000001
    # 600D0000
    # 00000002
    # 00000000
    # 000000B2
    # 00000004
    # pout_end
