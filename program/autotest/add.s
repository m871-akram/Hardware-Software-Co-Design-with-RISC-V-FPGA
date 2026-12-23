# TAG = add
# Every sum carries, so SUB, OR or XOR in place of ADD gives another value.
    .text
    li    x1, 0x0000FFFF
    li    x2, 1
    add   x31, x1, x2          # carry ripples through 16 bits: 00010000
    li    x3, 0x7FFFFFFF
    add   x31, x3, x2          # signed overflow wraps to the sign bit: 80000000
    li    x4, -1
    add   x31, x4, x2          # carry out of bit 31 is dropped: 00000000
    li    x5, 0x12345678
    li    x6, 0x0FEDCBA9
    add   x31, x5, x6          # mixed carries: 22222221
    li    x7, -5
    li    x8, 3
    add   x31, x7, x8          # negative + positive: FFFFFFFE (-2)
    add   x31, x31, x31        # rd = rs1 = rs2, FFFFFFFE doubled: FFFFFFFC
    add   x31, x6, x5          # operand order does not matter: 22222221
done:
    j     done
    # max_cycle 300
    # pout_start
    # 00010000
    # 80000000
    # 00000000
    # 22222221
    # FFFFFFFE
    # FFFFFFFC
    # 22222221
    # pout_end
