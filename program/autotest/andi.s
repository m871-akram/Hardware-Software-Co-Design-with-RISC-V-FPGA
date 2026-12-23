# TAG = andi
# ANDI rd, rs1, imm : rd <- rs1 AND sign_extend(imm12).
# x1 = 12345678 shares set bits with each non-zero immediate used below, so ANDI, ORI,
# XORI and ADDI all give different results (the comment shows what OR would
# give); with imm = 0 only ANDI gives 0.
    .text
    li    x1, 0x12345678
    andi  x31, x1, 0x0FF       # keep the low byte: 00000078 (OR: 123456FF)
    andi  x31, x1, 0x7F0       # a large positive immediate (bit 11 = 0): 00000670 (OR: 123457F8)
    andi  x31, x1, -16         # imm = FFFFFFF0, sign-extended: 12345670 (OR: FFFFFFF8)
    andi  x31, x1, -1          # all ones: identity, 12345678 (OR: FFFFFFFF)
    andi  x31, x1, 0           # all zeros: 00000000 (OR: 12345678)
    li    x2, -1
    andi  x31, x2, 0x555       # 00000555 (XOR: FFFFFAAA, ADD: 00000554)
    andi  x31, x31, 0x0F0      # rd = rs1: 00000050
done:
    j     done
    # max_cycle 300
    # pout_start
    # 00000078
    # 00000670
    # 12345670
    # 12345678
    # 00000000
    # 00000555
    # 00000050
    # pout_end
