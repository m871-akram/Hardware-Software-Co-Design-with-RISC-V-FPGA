# TAG = sltiu
# SLTIU rd, rs1, imm : rd <- 1 if rs1 < sign_extend(imm12) as UNSIGNED numbers.
# The immediate is first sign-extended (so -1 becomes FFFFFFFF, the largest
# unsigned number), THEN compared unsigned. A CPU that compares signed (like
# SLTI) gets the opposite answer on the marked lines.
    .text
    li    x1, 0xFFFFF000
    li    x2, 1
    li    x3, -1
    li    x4, 0x7FFFFFFF
    sltiu x31, x2, -1          # 1 < FFFFFFFF: 00000001 (SLTI: 0)
    sltiu x31, x1, 1           # FFFFF000 < 1 ? no: 00000000 (SLTI: 1)
    sltiu x31, x4, -2048       # 7FFFFFFF < FFFFF800: 00000001 (SLTI: 0)
    sltiu x31, x1, -2048       # FFFFF000 < FFFFF800: 00000001
    sltiu x31, x3, -1          # equal: 00000000
    sltiu x31, x4, 0x7FF       # 7FFFFFFF < 000007FF ? no: 00000000
    sltiu x31, x0, 1           # "seqz x0": 00000001
    sltiu x31, x2, 1           # "seqz x2": 00000000
done:
    j     done
    # max_cycle 300
    # pout_start
    # 00000001
    # 00000000
    # 00000001
    # 00000001
    # 00000000
    # 00000000
    # 00000001
    # 00000000
    # pout_end
