# TAG = fence
# Listed in program/sequence_tag_local: FENCE as a no-op is this repo's choice; a CPU that follows the course restarts on it (not in its instruction list).
# FENCE (MISC-MEM opcode 0001111, funct3 = 000) orders memory accesses.
# This CPU runs one instruction at a time, has a single memory port and no
# cache, so its accesses already happen in program order: FENCE is a no-op
# (PC + 4, nothing written). RISC-V says to decode it on opcode + funct3 only:
# pred, succ and fm can take any value, and rs1/rd are reserved fields that
# must be ignored (RISC-V unprivileged spec, "Memory Ordering Instructions").
# Old bug: MISC-MEM was not decoded at all, so FENCE restarted the program
# (the first x31 value 00001000 came back instead of 00002000).
    .text
    lui   x31, 0x1              # 00001000
    fence                       # fence iorw, iorw   (0x0FF0000F)
    lui   x31, 0x2              # 00002000: the program was not restarted
    fence rw, w                 # other pred/succ    (0x0310000F)
    .word 0x8330000F            # fence.tso, fm = 1000
    .word 0x0100000F            # pause (Zihintpause), a FENCE with pred = W
    .word 0x0FFF8F8F            # rs1 = x31 and rd = x31: reserved fields,
                                # ignored, so x31 must NOT be written here
    lui   x31, 0x3              # 00003000
    j     .

    # max_cycle 400
    # pout_start
    # 00001000
    # 00002000
    # 00003000
    # pout_end
