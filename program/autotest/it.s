# TAG = IT
# A push-button press (PLIC source 2) takes the CPU out of its wait loop into the
# handler, and mret brings it back.
    .text
    la x1, interrupt_handler
    csrrw x0, mtvec, x1
    addi x1, x0, 8              # mstatus.MIE (bit 3)
    csrrw x0, mstatus, x1
    addi x1, x0, 0x7ff
    addi x1, x1, 1              # 0x800 = mie.MEIE (bit 11)
    csrrs x0, mie, x1
    lui x2, 0x0c002             # 0x0C002000 = PLIC enable register
    addi x1, x0, 4              # source 2 = push buttons
    sw x1, 0(x2)

    lui x31, 0xBEF00
    addi x3, x0, 0              # set by the handler
wait_loop:
    beq x3, x0, wait_loop
    lui x31, 0x600D0
    j     .

interrupt_handler:
    addi x3, x0, 1
    lui x31, 0x15170
    lui x5, 0x0c200
    addi x5, x5, 4              # 0x0C200004 = PLIC claim/complete register
    lw x6, 0(x5)                # claim: acknowledges the press
    sw x6, 0(x5)                # complete
    mret

    # max_cycle 10000
    # irq_start
    # 100
    # irq_end
    # pout_start
    # BEF00000
    # 15170000
    # 600D0000
    # pout_end
