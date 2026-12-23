# TAG = timer_cmp
# MTIP is set while mtime >= mtimecmp (RISC-V privileged spec, "Machine Timer
# Registers"), not only >. The one-cycle difference shows at the end of the
# 64-bit counter, where mtime wraps to 0 and MTIP falls: with
# mtimecmp = 2^64-1-c, MTIP is set for c+1 values of mtime (c with a strict >).
# Each sweep sets mtime = 2^64-1-k for k = 0..23 and counts the k that see MTIP
# set, always sampled d cycles after the store. The second sweep counts
# k = d..d+5, so it holds for any d <= 18 (d = 1 on this CPU).
# mie = 0: no trap is taken.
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
