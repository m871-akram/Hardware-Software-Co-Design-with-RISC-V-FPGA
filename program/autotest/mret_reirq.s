# TAG = mret_reirq
# Taking an interrupt clears mstatus.MIE (bit 3), so the handler cannot be
# interrupted. MRET must set MIE back to 1, otherwise the CPU never takes a
# second interrupt. Two timer interrupts are raised one after the other; both
# must be serviced, and MIE is checked inside and after the handler.
    .text
    la    x1, handler
    csrrw x0, mtvec, x1        # trap vector
    lui   x2, 0x02004          # x2 = mtimecmp (low word at +0, high word at +4)
    lui   x6, 0x0200C          # mtime low word is at x6 - 8
    addi  x3, x0, -1
    sw    x3, 4(x2)            # high = FFFFFFFF: no match while we program it
    sw    x0, 0(x2)            # low = 0: the timer is fully defined, not pending
    addi  x10, x0, 0           # x10 counts the interrupts serviced
    addi  x1, x0, 0x80
    csrrs x0, mie, x1          # mie.MTIE (bit 7)
    csrrsi x0, mstatus, 8      # mstatus.MIE (bit 3)
    jal   x9, arm              # first interrupt in about 100 cycles
wait1:
    beq   x10, x0, wait1       # wait for the first interrupt
    csrrs x5, mstatus, x0
    andi  x31, x5, 8           # 00000008: MRET turned MIE back on
    jal   x9, arm              # second interrupt in about 100 cycles
wait2:
    j     wait2

handler:
    addi  x3, x0, -1
    sw    x3, 4(x2)            # disarm the timer (this also acknowledges it)
    csrrs x5, mstatus, x0
    andi  x31, x5, 8           # 00000000: MIE is off inside the handler
    addi  x10, x10, 1
    addi  x31, x10, 0          # 00000001, then 00000002: interrupts serviced
    mret

arm:                           # mtimecmp = mtime + 100, return through x9
    lw    x7, -8(x6)
    addi  x7, x7, 100
    sw    x7, 0(x2)
    sw    x0, 4(x2)            # high = 0: armed
    jalr  x0, 0(x9)
    # max_cycle 1500
    # pout_start
    # 00000000
    # 00000001
    # 00000008
    # 00000000
    # 00000002
    # pout_end
