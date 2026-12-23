# TAG = fence_i
# FENCE.I (0x0000100F: MISC-MEM opcode with funct3 = 001) belongs to the
# Zifencei extension, which this CPU does not implement. Like any
# unimplemented instruction it must restart the program at 0x1000 (§3.1), so
# the first x31 value (00001000) is written again.
# This test guards the FENCE decode: a decoder that ignored funct3 would run
# FENCE.I as a FENCE no-op and write 00002000 instead.
# FENCE.I is written as a .word because -march=rv32i_zicsr has no Zifencei.
    .text
    lui   x31, 0x1              # 00001000, written again after the restart
    .word 0x0000100F            # fence.i
    lui   x31, 0x2              # only reached if FENCE.I ran as a no-op
    j     .

    # max_cycle 250
    # pout_start
    # 00001000
    # 00001000
    # pout_end
