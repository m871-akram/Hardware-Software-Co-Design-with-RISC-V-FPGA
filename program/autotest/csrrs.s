# TAG = csrrs
# CSRRS rd, csr, rs1 : rd <- old value of csr, then csr <- csr OR rs1.
# The write is skipped only when rs1 = x0 ("csrr rd, csr" is CSRRS rd, csr, x0);
# rd = x0 does NOT skip it. x2 overlaps some bits of x1 and adds others, so
# set (OR) differs from overwrite (CSRRW) and from clear (CSRRC).
# Only mtvec and mepc are used, with values whose two low bits are 0.
    .text
    li     x1, 0x12345678
    li     x2, 0x0F0F0F0C
    li     x3, 0xF0000000
    csrrw  x0,  mtvec, x1      # start value: mtvec = 12345678
    csrrs  x31, mtvec, x2      # old: 12345678, mtvec = 12345678 OR 0F0F0F0C = 1F3F5F7C
    csrrs  x31, mtvec, x0      # rs1 = x0 leaves mtvec unchanged: 1F3F5F7C (here a write of
                               # the same value would be invisible; the no-write rule matters
                               # for CSRs with side effects or read-only CSRs)
    csrrs  x0,  mtvec, x3      # rd = x0 still writes: mtvec = FF3F5F7C
    csrrs  x31, mtvec, x0      # FF3F5F7C
    csrrs  x31, mtvec, x2      # bits of x2 already set: old FF3F5F7C, mtvec unchanged
    csrrs  x31, mtvec, x0      # FF3F5F7C
    # mepc
    csrrw  x0,  mepc, x0       # mepc = 0
    csrrs  x31, mepc, x1       # old: 00000000, mepc = 12345678
    csrrs  x31, mepc, x2       # old: 12345678, mepc = 1F3F5F7C
    csrrs  x31, mepc, x0       # 1F3F5F7C
    csrrs  x31, mtvec, x0      # FF3F5F7C: the mepc writes left mtvec alone
done:
    j      done
    # max_cycle 300
    # pout_start
    # 12345678
    # 1F3F5F7C
    # FF3F5F7C
    # FF3F5F7C
    # FF3F5F7C
    # 00000000
    # 12345678
    # 1F3F5F7C
    # FF3F5F7C
    # pout_end
