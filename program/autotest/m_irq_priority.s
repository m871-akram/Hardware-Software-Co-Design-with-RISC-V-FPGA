# TAG = m_irq_priority
# Listed in program/sequence_tag_local: needs this repo's vhd/IP_CLINT.vhd (cause codes 7 and 11, mtimecmp reset); fails with the course kit's.
# When the external (PLIC) and the timer (CLINT) interrupts are both pending
# and enabled, the external one is taken first (RISC-V priority order
# MEI > MSI > MTI; IP_CLINT picks the cause). Here both are made pending
# with mstatus.MIE = 0, then MIE is set: the first trap must report
# mcause = 8000000B (external), the second one 80000007 (timer).
    .text
    la    x1, handler
    csrrw x0, mtvec, x1
    lui   x2, 0x02004           # x2 = 0x02004000: mtimecmp low (high at +4)
    lui   x4, 0x0c002           # 0x0C002000 = PLIC enable register
    addi  x1, x0, 4
    sw    x1, 0(x4)             # enable source 2 (push buttons)
    lui   x8, 0x0c001           # 0x0C001000 = PLIC pending register
    lui   x5, 0x0c200
    addi  x5, x5, 4             # 0x0C200004 = claim/complete register
wait_press:
    lw    x6, 0(x8)
    beq   x6, x0, wait_press    # the press (cycle 100) is pending
    sw    x0, 0(x2)
    sw    x0, 4(x2)             # mtimecmp = 0 <= mtime: timer pending too
    addi  x1, x0, 0x7ff
    addi  x1, x1, 0x81          # x1 = 0x880 = MEIE | MTIE
    csrrs x0, mie, x1
    addi  x3, x0, 0
    csrrs x31, mip, x0          # 00000880: MEIP and MTIP both pending
    csrrsi x0, mstatus, 8       # MIE = 1: the traps are taken now
wait:
    beq   x3, x0, wait
    lui   x31, 0x600D0          # 600D0000: both interrupts serviced
    j     .

handler:
    csrrs x31, mcause, x0       # 8000000B first, then 80000007
    andi  x6, x31, 0x7ff        # cause code
    addi  x7, x0, 11
    bne   x6, x7, h_timer
    lw    x6, 0(x5)             # external: claim the button
    mret
h_timer:
    addi  x6, x0, -1
    sw    x6, 4(x2)
    sw    x6, 0(x2)             # timer: mtimecmp = all ones clears MTIP
    addi  x3, x0, 1
    mret

    # max_cycle 3000
    # irq_start
    # 100
    # irq_end
    # pout_start
    # 00000880
    # 8000000B
    # 80000007
    # 600D0000
    # pout_end
