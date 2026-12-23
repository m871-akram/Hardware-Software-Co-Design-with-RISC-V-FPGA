# TAG = mcause_window
# mcause must hold the cause of the trap that was taken, even if the interrupt
# drops right after the trap decision. The timer interrupt is enabled while the
# program keeps writing mtime = 0 in a loop. mtimecmp = K goes from 20 to 55: for
# each K up to 29 (no trap is taken beyond) the timer fires at a slightly
# different moment of the loop, sometimes just before a store to mtime makes
# MTIP fall again: an mcause copied one cycle after the decision reads 0 there.
# The course leaves that timing open: a CPU that registers irq (§5.4) but not
# the cause (figure 5) is late, and fails.
# The handler counts the traps that read mcause = 0 (x21, must stay 0), bit 31
# set (x22, at least 1) and anything else (x23, must stay 0).
    .text
    lui   x7, 0x0200C
    addi  x7, x7, -8            # x7 = 0x0200BFF8: mtime low (high at +4)
    lui   x2, 0x02004           # x2 = 0x02004000: mtimecmp low (high at +4)
    la    x1, handler
    csrrw x0, mtvec, x1
    addi  x20, x0, 20           # K = 20
    addi  x21, x0, 0
    addi  x22, x0, 0
    addi  x23, x0, 0
    addi  x25, x0, 56           # stop when K reaches 56
next_pass:
    bge   x20, x25, done
    sw    x0, 4(x2)             # mtimecmp high = 0
    sw    x20, 0(x2)            # mtimecmp low = K
    sw    x0, 4(x7)             # mtime high = 0
    sw    x0, 0(x7)             # mtime low = 0
    addi  x1, x0, 0x80
    csrrs x0, mie, x1           # MTIE = 1
    addi  x9, x0, 30            # loop bound
    csrrsi x0, mstatus, 8       # MIE = 1
loop:
    sw    x0, 0(x7)             # mtime low = 0: keeps the timer from firing,
    addi  x9, x9, -1            # except when the trap is decided in the few
    nop                         # cycles before this store lands
    nop
    nop
    nop
    nop
    nop
    bne   x9, x0, loop
    csrrci x0, mstatus, 8       # no trap during this pass: MIE = 0
    addi  x20, x20, 1
    j     next_pass
handler:
    csrrs x5, mcause, x0
    beq   x5, x0, h_zero
    blt   x5, x0, h_irq         # bit 31 set: an interrupt cause
    addi  x23, x23, 1
    j     h_next
h_zero:
    addi  x21, x21, 1
    j     h_next
h_irq:
    addi  x22, x22, 1
h_next:
    addi  x20, x20, 1           # MIE is 0 in the handler; next K
    j     next_pass
done:
    addi  x31, x21, 0           # 00000000: no handler read mcause = 0
    addi  x31, x23, 0           # 00000000: no handler read a cause without bit 31
    sltu  x31, x0, x22          # 00000001: the timer trap did happen
    j     .

    # max_cycle 200000
    # pout_start
    # 00000000
    # 00000000
    # 00000001
    # pout_end
