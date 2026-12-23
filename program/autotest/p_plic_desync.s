# TAG = p_plic_desync
# Listed in program/sequence_tag_local: needs this repo's vhd/IP_PLIC.vhd (claim computed from pending AND enable, one pending set per press: BUGBUSTER Bug 17) and vhd/IP_CLINT.vhd (mtimecmp reset: with the kit's, MTIP is pending from boot and the final mip read gives 0x80 instead of 0); fails with the course kit's.
# The claim register must never disagree with the pending bits.
# With interrupts off (MIE = 0) the program polls the PLIC while the
# testbench presses the button 40 times. Each loop pass reads the pending
# register, THEN the claim register:
#  - "pending set but claim = 0" must never happen (the old PLIC kept a
#    separate claim register; a claim read in the same cycle as a new button
#    edge cleared it while the edge set pending again: MEIP stuck at 1 with
#    nothing to claim, i.e. an endless trap storm when interrupts are on);
#  - each press must be claimed exactly once (a press is one event, even
#    though the testbench holds the line high for 15 cycles).
# The loop has no data-dependent branch, so every pass takes the same time
# (37 cycles here). Presses are 101 cycles apart (101 is prime), so over
# 40 presses the claim read lands on every cycle of the press pulse.
    .text
    lui   x2, 0x0c002           # 0x0C002000 = enable register
    addi  x1, x0, 4
    sw    x1, 0(x2)             # enable source 2 (MIE stays 0: we poll)
    lui   x8, 0x0c001           # 0x0C001000 = pending register
    lui   x5, 0x0c200
    addi  x5, x5, 4             # 0x0C200004 = claim register
    lui   x11, 0x0200c          # mtime low is at 0x0200BFF8 = x11 - 8
    li    x12, 4500             # deadline, after the last press
    addi  x10, x0, 0            # number of successful claims
    addi  x15, x0, 0            # sticky "pending but nothing to claim" flag
poll:
    lw    x7, 0(x8)             # pending, read BEFORE the claim
    lw    x6, 0(x5)             # claim
    sltu  x13, x0, x6           # x13 = 1 if the claim returned an ID
    add   x10, x10, x13
    sltu  x14, x0, x7           # x14 = 1 if something was pending
    sub   x14, x14, x13         # = 1 only if pending but nothing claimed
    slt   x14, x0, x14          # (-1 is fine: an edge between the 2 reads)
    or    x15, x15, x14
    lw    x9, -8(x11)           # mtime
    bltu  x9, x12, poll
    addi  x31, x15, 0           # pout 00000000: never pending without a claim
    addi  x31, x10, 0           # pout 00000028: 40 presses, 40 claims
    lw    x31, 0(x8)            # pout 00000000: nothing left pending
    lw    x31, 0(x5)            # pout 00000000: nothing left to claim
    csrrs x31, mip, x0          # pout 00000000: MEIP clear
done:
    j     done
    # max_cycle 6000
    # irq_start
    # 300
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # 100
    # irq_end
    # pout_start
    # 00000000
    # 00000028
    # 00000000
    # 00000000
    # 00000000
    # pout_end
