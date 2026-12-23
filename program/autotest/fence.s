# TAG = fence
# This CPU does its memory accesses one at a time, in program order, so FENCE is
# a no-op. The decoder must look at opcode and funct3 only: pred, succ and fm can
# take any value, and rs1 and rd are ignored (RISC-V unprivileged spec, "Memory
# Ordering Instructions"). A CPU that restarts on it writes 00001000 again.
    .text
    lui   x31, 0x1              # 00001000
    fence                       # fence iorw, iorw   (0x0FF0000F)
    lui   x31, 0x2              # 00002000: the program was not restarted
    fence rw, w                 # other pred/succ    (0x0310000F)
    .word 0x8330000F            # fence.tso, fm = 1000
    .word 0x0100000F            # pause (Zihintpause), a FENCE with pred = W
    .word 0x0FFF8F8F            # rs1 = rd = x31: x31 must not be written
    lui   x31, 0x3              # 00003000
    j     .

    # max_cycle 400
    # pout_start
    # 00001000
    # 00002000
    # 00003000
    # pout_end
