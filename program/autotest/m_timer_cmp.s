# TAG = m_timer_cmp
# Listed in program/sequence_tag_local: needs this repo's vhd/IP_CLINT.vhd (cause codes 7 and 11, mtimecmp reset); fails with the course kit's.
# The timer interrupt is pending while mtime >= mtimecmp (RISC-V privileged
# spec, "Machine Timer Registers"): greater OR EQUAL, not just greater.
# A one-cycle difference is hard to see from a program, so the test uses the
# end of the 64-bit counter: mtime wraps from 2^64-1 to 0, which clears MTIP
# again. With mtimecmp = 2^64-1-c, MTIP is set for exactly c+1 values of
# mtime (2^64-1-c ... 2^64-1); with a strict ">" it would be set for c.
# Each sweep sets mtime = 2^64-1-k for k = 0..23 and samples mip.MTIP once,
# always at the same time after the store; it counts the samples that saw
# MTIP set. If mtime has advanced by d cycles when MTIP is sampled, the
# second sweep counts k = d..d+5, so the count holds for any d <= 18
# (today d = 1); a slower path from the store to mip would need a longer
# sweep.
# Polling only (mie = 0): no trap is taken.
    .text
    lui   x7, 0x0200C
    addi  x7, x7, -8            # x7 = 0x0200BFF8: mtime low (high at +4)
    lui   x2, 0x02004           # x2 = 0x02004000: mtimecmp low (high at +4)
    addi  x9, x0, -1            # x9 = FFFFFFFF
    jal   x1, sweep             # mtimecmp = its reset value, 2^64-1 (c = 0)
    addi  x31, x21, 0           # 00000001: set only when mtime = 2^64-1
    addi  x10, x0, -6
    sw    x10, 0(x2)            # mtimecmp = FFFFFFFF_FFFFFFFA = 2^64-1-5
    jal   x1, sweep
    addi  x31, x21, 0           # 00000006: mtime = 2^64-1-5 ... 2^64-1
    j     .

# x21 = number of k in 0..23 for which MTIP was seen set
sweep:
    addi  x20, x0, 0            # k
    addi  x21, x0, 0            # samples with MTIP set
    addi  x25, x0, 24
s_loop:
    sw    x9, 4(x7)             # mtime high = FFFFFFFF
    sub   x10, x9, x20
    sw    x10, 0(x7)            # mtime low = FFFFFFFF-k: mtime = 2^64-1-k
    csrrs x11, mip, x0          # sample MTIP (mip bit 7)
    srli  x11, x11, 7
    andi  x11, x11, 1
    add   x21, x21, x11
    addi  x20, x20, 1
    blt   x20, x25, s_loop
    jalr  x0, 0(x1)

    # max_cycle 5000
    # pout_start
    # 00000001
    # 00000006
    # pout_end
