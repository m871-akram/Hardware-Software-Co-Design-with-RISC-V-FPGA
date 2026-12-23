# TAG = xori
# XORI rd, rs1, imm : rd <- rs1 XOR sign_extend(imm12).
# The immediates overlap bits already set in x1 = 12345678, so XOR, OR and ADD
# give different results (the comment shows what OR would give).
    .text
    li    x1, 0x12345678
    xori  x31, x1, 0x0FF       # 12345687 (OR: 123456FF, ADD: 12345777)
    xori  x31, x1, 0x008       # bit 3 already set, so it flips to 0: 12345670 (OR: 12345678)
    xori  x31, x1, 0x7FF       # largest positive imm: 12345187 (OR: 123457FF)
    xori  x31, x1, -1          # imm = FFFFFFFF: bitwise NOT, EDCBA987 (OR: FFFFFFFF)
    xori  x31, x1, -256        # imm = FFFFFF00, sign-extended: EDCBA978 (OR: FFFFFF78)
    xori  x31, x31, 0x7FF      # rd = rs1: EDCBAE87 (OR: EDCBAFFF)
    xori  x31, x1, 0           # identity: 12345678
done:
    j     done
    # max_cycle 300
    # pout_start
    # 12345687
    # 12345670
    # 12345187
    # EDCBA987
    # EDCBA978
    # EDCBAE87
    # 12345678
    # pout_end
