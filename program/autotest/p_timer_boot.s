# TAG = p_timer_boot
# Listed in program/sequence_tag_local: needs this repo's vhd/IP_CLINT.vhd (cause codes 7 and 11, mtimecmp reset); fails with the course kit's.
# The CLINT must not request a timer interrupt before software programs it.
# mtimecmp resets to FFFFFFFF_FFFFFFFF ("never"): mtime starts at 0 and can
# never reach it. An unreset mtimecmp is U in simulation and 0 on the board,
# so MTIP was set from the first cycle: a spurious timer interrupt at boot.
    .text
    csrrs x31, mip, x0          # pout 00000000: MTIP (bit 7) clear at boot
    lui   x2, 0x02004           # 0x02004000 = mtimecmp low, +4 = high
    lw    x31, 0(x2)            # pout FFFFFFFF
    lw    x31, 4(x2)            # pout FFFFFFFF
    la    x1, handler
    csrrw x0, mtvec, x1
    addi  x1, x0, 0x80          # MTIE (mie bit 7)
    csrrs x0, mie, x1
    csrrsi x0, mstatus, 8       # MIE = 1: a pending timer IRQ would trap now
    addi  x3, x0, 100
spin:
    addi  x3, x3, -1
    bne   x3, x0, spin
    lui   x31, 0x600D0          # pout 600D0000: no interrupt was taken
done:
    j     done
handler:
    lui   x31, 0xBAD00          # spurious timer interrupt
    j     done
    # max_cycle 3000
    # pout_start
    # 00000000
    # FFFFFFFF
    # FFFFFFFF
    # 600D0000
    # pout_end
