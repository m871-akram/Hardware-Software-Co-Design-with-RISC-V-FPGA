# TAG = p_plic_claim
# Listed in program/sequence_tag_local: needs this repo's vhd/IP_PLIC.vhd (acknowledge on a claim read only) and vhd/IP_CLINT.vhd (mtimecmp reset: with the kit's, MTIP is pending from boot and mip reads 0x880); fails with the course kit's.
# PLIC claim register (0x0C200004) rules, checked by polling (MIE = 0):
#  - a READ claims: it returns the source ID and clears that pending bit,
#    exactly once per read;
#  - a WRITE ("complete") is accepted and ignored;
#  - only enabled sources can be claimed, so the claim register is non-zero
#    exactly when MEIP (mip bit 11) is set.
    .text
    lui   x2, 0x0c002           # 0x0C002000 = enable register
    addi  x1, x0, 4
    sw    x1, 0(x2)             # enable source 2 (push buttons)
    lui   x8, 0x0c001           # 0x0C001000 = pending register
    lui   x5, 0x0c200
    addi  x5, x5, 4             # 0x0C200004 = claim/complete register
wait1:
    lw    x7, 0(x8)
    beq   x7, x0, wait1         # wait for press 1
    sw    x0, 0(x5)             # writes to claim/complete ...
    addi  x3, x0, 2
    sw    x3, 0(x5)             # ... must not acknowledge anything
    lw    x31, 0(x8)            # pout 00000004: still pending
    csrrs x31, mip, x0          # pout 00000800: MEIP still set
    lw    x31, 0(x5)            # pout 00000002: the read claims ID 2
    lw    x31, 0(x5)            # pout 00000000: claimed once only
    lw    x31, 0(x8)            # pout 00000000: pending bit cleared
    csrrs x31, mip, x0          # pout 00000000: MEIP dropped
    sw    x0, 0(x2)             # disable source 2
wait2:
    lw    x7, 0(x8)
    beq   x7, x0, wait2         # wait for press 2 (pending even if disabled)
    lw    x31, 0(x5)            # pout 00000000: a disabled source is not claimed
    lw    x31, 0(x8)            # pout 00000004: ... and stays pending
    csrrs x31, mip, x0          # pout 00000000: no MEIP for it either
    sw    x1, 0(x2)             # enable source 2 again
    csrrs x31, mip, x0          # pout 00000800: now it raises MEIP
    lw    x31, 0(x5)            # pout 00000002: and can be claimed
    lw    x31, 0(x8)            # pout 00000000
done:
    j     done
    # max_cycle 3000
    # irq_start
    # 100
    # 200
    # irq_end
    # pout_start
    # 00000004
    # 00000800
    # 00000002
    # 00000000
    # 00000000
    # 00000000
    # 00000000
    # 00000004
    # 00000000
    # 00000800
    # 00000002
    # 00000000
    # pout_end
