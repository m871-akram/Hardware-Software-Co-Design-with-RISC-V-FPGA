# TAG = m_plic_two
# Listed in program/sequence_tag_local: needs this repo's vhd/IP_PLIC.vhd (acknowledge on a claim read only) and vhd/IP_CLINT.vhd (mtimecmp reset: with the kit's, MTIP is pending from boot and mip reads 0x880); fails with the course kit's.
# One claim READ acknowledges exactly one interrupt: the source it returns.
# With two sources pending and enabled, the first read returns the UART
# (ID 1: the lowest ID wins) and must leave the buttons (ID 2) pending for
# the second read. A PLIC that cleared every pending-and-enabled source on a
# claim read would return 1 and silently lose the button interrupt.
# tb_autotest does not drive the UART line, so both pending bits are set by
# software: this PLIC's pending register (0x0C001000) is writable (the unit
# bench tb_IP_PLIC checks the same rule with real UART and button edges).
# Polling only (mstatus.MIE = 0): no trap is taken.
    .text
    lui   x2, 0x0c002           # 0x0C002000 = enable register
    addi  x1, x0, 6
    sw    x1, 0(x2)             # enable sources 1 (UART) and 2 (buttons)
    lui   x8, 0x0c001           # 0x0C001000 = pending register
    sw    x1, 0(x8)             # pending = sources 1 and 2, set by software
    lui   x5, 0x0c200
    addi  x5, x5, 4             # 0x0C200004 = claim/complete register
    lw    x31, 0(x8)            # 00000006: both pending
    lw    x31, 0(x5)            # 00000001: the UART first (lowest ID)
    lw    x31, 0(x8)            # 00000004: the buttons are still pending
    csrrs x31, mip, x0          # 00000800: and still raise MEIP
    lw    x31, 0(x5)            # 00000002: the second read claims them
    lw    x31, 0(x8)            # 00000000: nothing pending any more
    lw    x31, 0(x5)            # 00000000: nothing left to claim
    csrrs x31, mip, x0          # 00000000: MEIP dropped
    j     .

    # max_cycle 400
    # pout_start
    # 00000006
    # 00000001
    # 00000004
    # 00000800
    # 00000002
    # 00000000
    # 00000000
    # 00000000
    # pout_end
