# TAG = plic_lost
# Listed in program/sequence_tag_local: needs this repo's vhd/IP_PLIC.vhd (acknowledge on a claim read only); fails with the course kit's.
# An interrupt that arrives while the handler runs must not be lost.
# The handler uses the standard RISC-V sequence: read the claim register,
# do the work, then write the ID back to the same address ("complete").
# Only the read may acknowledge: if the write also acted as a claim, it
# would silently acknowledge the second press (it arrives during the
# long handler) and that interrupt would never be serviced.
# Expected: exactly two interrupts (x31 = 1, 2), then the main program
# reports 600D0000 after both have been serviced.
    .text
    la    x1, handler
    csrrw x0, mtvec, x1
    addi  x1, x0, 0x7ff
    addi  x1, x1, 1             # x1 = 0x800 = MEIE (mie bit 11)
    csrrs x0, mie, x1
    lui   x2, 0x0c002           # 0x0C002000 = PLIC enable register
    addi  x1, x0, 4             # source 2 = push buttons
    sw    x1, 0(x2)
    lui   x31, 0                # pout 00000000: no interrupt yet
    lui   x8, 0x0200c           # mtime low is at 0x0200BFF8 = x8 - 8
    li    x10, 3000             # deadline, well after both interrupts
    csrrsi x0, mstatus, 8       # MIE = 1
wait:
    lw    x9, -8(x8)
    bltu  x9, x10, wait
    lui   x31, 0x600D0          # pout 600D0000: no interrupt lost, none extra
done:
    j     done
handler:
    lui   x5, 0x0c200
    addi  x5, x5, 4             # 0x0C200004 = claim/complete register
    lw    x6, 0(x5)             # claim (read): acknowledges this interrupt
    addi  x7, x0, 100
delay:                          # the second press arrives during this loop
    addi  x7, x7, -1
    bne   x7, x0, delay
    sw    x6, 0(x5)             # complete (write): must not acknowledge
    addi  x31, x31, 1           # pout 1, then 2
    mret
    # max_cycle 6000
    # irq_start
    # 100
    # 150
    # irq_end
    # pout_start
    # 00000000
    # 00000001
    # 00000002
    # 600D0000
    # pout_end
