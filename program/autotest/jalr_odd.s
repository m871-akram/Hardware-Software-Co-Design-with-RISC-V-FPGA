# TAG = jalr_odd
# JALR computes rs1 + imm and then CLEARS BIT 0 before jumping
# (RISC-V: target = (rs1 + imm) AND NOT 1).
# Both jumps below aim at an odd address. The memory ignores the two low
# address bits, so a CPU that forgets to clear bit 0 still fetches the right
# instruction, but its PC is off by one. AUIPC at the target reveals the PC.
# The expected addresses are computed BEFORE jumping (after a bad jump, every
# PC-relative value, including la, would be off by one too).
    .text
    la    x2, target1
    addi  x1, x2, 1            # odd address in rs1
    jalr  x5, 0(x1)            # must land exactly on target1
    lui   x31, 0xBAD           # skipped
target1:
    auipc x6, 0                # x6 = PC of this instruction
    sub   x31, x6, x2          # 00000000 (00000001 if bit 0 was kept)
    la    x3, target2
    jalr  x5, 1(x3)            # odd immediate this time
    lui   x31, 0xBAD           # skipped
target2:
    auipc x6, 0
    sub   x31, x6, x3          # 00000000
    lui   x31, 0x600D0         # 600D0000: end marker
done:
    j     done
    # max_cycle 300
    # pout_start
    # 00000000
    # 00000000
    # 600D0000
    # pout_end
