# TAG = mcause_ext
# An external (PLIC) interrupt is cause 11, so mcause = 8000000B (course §5.4),
# not the mip flag 80000800 that the course kit's IP_CLINT gives.
    .text
    la    x1, handler
    csrrw x0, mtvec, x1
    addi  x1, x0, 0x7ff
    addi  x1, x1, 1             # x1 = 0x800 = MEIE (mie bit 11)
    csrrs x0, mie, x1
    lui   x2, 0x0c002           # 0x0C002000 = PLIC enable register
    addi  x1, x0, 4             # source 2 = push buttons
    sw    x1, 0(x2)
    lui   x31, 0x1              # pout 00001000: setup done
    csrrsi x0, mstatus, 8       # MIE = 1
wait:
    j     wait
handler:
    csrrs x31, mcause, x0       # pout 8000000B
    lui   x5, 0x0c200
    addi  x5, x5, 4             # 0x0C200004 = claim register
    lw    x6, 0(x5)             # acknowledge (read claim)
done:
    j     done
    # max_cycle 3000
    # irq_start
    # 100
    # irq_end
    # pout_start
    # 00001000
    # 8000000B
    # pout_end
