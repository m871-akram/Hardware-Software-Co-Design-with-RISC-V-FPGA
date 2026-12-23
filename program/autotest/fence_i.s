# TAG = fence_i
# FENCE.I (Zifencei) is not implemented: it must restart the program at 0x1000
# (course §3.1), so 00001000 comes twice. A decoder that ignores funct3 runs it
# as FENCE and writes 00002000. It is a .word because -march=rv32i_zicsr does
# not accept fence.i.
    .text
    lui   x31, 0x1
    .word 0x0000100F            # fence.i
    lui   x31, 0x2
    j     .

    # max_cycle 250
    # pout_start
    # 00001000
    # 00001000
    # pout_end
