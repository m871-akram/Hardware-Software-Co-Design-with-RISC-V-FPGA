# TAG = ori
# ORI rd, rs1, imm : rd <- rs1 OR sign_extend(imm12).
# The immediates overlap bits already set in x1 = 12345678, so OR, XOR and ADD
# give different results (the comment shows what XOR would give).
    .text
    li    x1, 0x12345678
    ori   x31, x1, 0x0F0       # 123456F8 (XOR: 12345688, ADD: 12345768)
    ori   x31, x1, 0x008       # bit 3 already set, unchanged: 12345678 (XOR: 12345670)
    ori   x31, x1, 0x7FF       # largest positive imm: 123457FF (XOR: 12345187)
    ori   x31, x1, -256        # imm = FFFFFF00, sign-extended: FFFFFF78 (XOR: EDCBA978)
    ori   x31, x1, -1          # FFFFFFFF (XOR: EDCBA987)
    ori   x31, x1, 0           # identity: 12345678
    addi  x31, x0, 0x70F       # one write only (li of a larger value would be lui + addi)
    ori   x31, x31, 0x0FF      # rd = rs1: 000007FF (XOR: 000007F0, ADD: 0000080E)
done:
    j     done
    # max_cycle 300
    # pout_start
    # 123456F8
    # 12345678
    # 123457FF
    # FFFFFF78
    # FFFFFFFF
    # 12345678
    # 0000070F
    # 000007FF
    # pout_end
