# TAG = sltu
# SLTU rd, rs1, rs2 : rd <- 1 if rs1 < rs2 as UNSIGNED numbers, else 0.
# The operands are chosen so that the signed order differs from the unsigned
# one: a CPU that compares signed (like SLT) gets the opposite answer.
    .text
    li    x1, 0xFFFFF000       # huge unsigned, but negative when signed
    li    x2, 1
    sltu  x31, x1, x2          # FFFFF000 < 1 ? no: 00000000 (SLT: 1)
    sltu  x31, x2, x1          # 1 < FFFFF000 ? yes: 00000001 (SLT: 0)
    li    x3, 0x7FFFFFFF
    li    x4, 0x80000000
    sltu  x31, x3, x4          # around the sign boundary: 00000001 (SLT: 0)
    sltu  x31, x4, x3          # 00000000 (SLT: 1)
    sltu  x31, x1, x1          # equal values are not "less than": 00000000
    sltu  x31, x0, x1          # 0 < FFFFF000: 00000001 (SLT: 0)
    sltu  x31, x2, x0          # 1 < 0 ? no: 00000000
    sltu  x31, x0, x2          # "snez x2": 00000001
done:
    j     done
    # max_cycle 300
    # pout_start
    # 00000000
    # 00000001
    # 00000001
    # 00000000
    # 00000000
    # 00000001
    # 00000000
    # 00000001
    # pout_end
