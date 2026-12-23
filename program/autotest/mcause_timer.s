# TAG = mcause_timer
# A timer (CLINT) interrupt is cause 7, so mcause = 80000007 (course §5.4), not
# the mip flag 80000080 that the course kit's IP_CLINT gives.
    .text
    la    x1, handler
    csrrw x0, mtvec, x1
    lui   x2, 0x02004           # 0x02004000 = mtimecmp low, +4 = high
    addi  x3, x0, -1
    sw    x3, 4(x2)             # high = FFFFFFFF first: no early match
    addi  x3, x0, 300
    sw    x3, 0(x2)             # low  = 300
    sw    x0, 4(x2)             # high = 0  -> mtimecmp = 300
    addi  x1, x0, 0x80          # MTIE (mie bit 7)
    csrrs x0, mie, x1
    lui   x31, 0x1              # pout 00001000: setup done
    csrrsi x0, mstatus, 8       # MIE = 1
wait:
    j     wait
handler:
    csrrs x31, mcause, x0       # pout 80000007
    addi  x3, x0, -1
    sw    x3, 4(x2)             # mtimecmp high = FFFFFFFF: clears MTIP
done:
    j     done
    # max_cycle 3000
    # pout_start
    # 00001000
    # 80000007
    # pout_end
