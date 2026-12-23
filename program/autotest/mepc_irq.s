# TAG = mepc_irq
# mepc must hold the address of the interrupted instruction, not that + 4. The
# CPU waits on a one-instruction loop, so it must equal spin. The handler adds 4
# to it to return past the loop.
    .text
    la    x1, handler
    csrrw x0, mtvec, x1
    lui   x2, 0x02004          # x2 = mtimecmp (low word at +0, high word at +4)
    addi  x3, x0, -1
    sw    x3, 4(x2)            # high = FFFFFFFF: no match while we program it
    sw    x0, 0(x2)            # low = 0: the timer is fully defined, not pending
    addi  x1, x0, 0x80
    csrrs x0, mie, x1          # mie.MTIE (bit 7): timer interrupt enabled
    csrrsi x0, mstatus, 8      # mstatus.MIE (bit 3): interrupts on
    lui   x31, 0x1             # 00001000: set up, no interrupt yet
    lui   x6, 0x0200C
    lw    x7, -8(x6)           # x7 = mtime low word (0x0200BFF8)
    addi  x7, x7, 100
    sw    x7, 0(x2)            # deadline = now + 100 cycles
    sw    x0, 4(x2)            # high = 0: the timer is armed
spin:
    j     spin                 # the interrupt is taken here
resume:
    lui   x31, 0x600D0         # 600D0000: back from the handler, past the spin
done:
    j     done
handler:
    addi  x3, x0, -1
    sw    x3, 4(x2)            # disarm the timer (high = FFFFFFFF)
    csrrs x5, mepc, x0
    la    x4, spin
    sub   x31, x5, x4          # 00000000: mepc == spin (00000004 if it saved pc + 4)
    addi  x5, x5, 4
    csrrw x0, mepc, x5         # return to the instruction after the spin
    mret
    # max_cycle 1000
    # pout_start
    # 00001000
    # 00000000
    # 600D0000
    # pout_end
