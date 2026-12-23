# TAG = x0
# x0 is hardwired to zero: every write to it is thrown away and every read
# gives 0. Each block writes x0 through a different path (ALU immediate, LUI,
# ALU register, JAL link, load), then reads it back through rs1 and rs2.
    .text
    addi  x0, x0, 5            # ALU-immediate write
    addi  x31, x0, 1           # 0 + 1: 00000001
    lui   x0, 0x12345          # LUI write
    add   x31, x0, x0          # x0 on both source ports: 00000000
    li    x1, 0x00000ABC
    sub   x0, x0, x1           # ALU register write (would be FFFFF544)
    sub   x31, x1, x0          # x0 on the rs2 port: 00000ABC
    jal   x0, 1f               # JAL writes its link (pc + 4) into rd = x0
1:  addi  x31, x0, 2           # 00000002
    la    x2, word
    lw    x0, 0(x2)            # load write (word = DEADBEEF)
    addi  x31, x0, 3           # 00000003
    sw    x0, 0(x2)            # storing x0 stores zero
    lw    x31, 0(x2)           # 00000000
done:
    j     done
    .align 2
word:
    .word 0xDEADBEEF
    # max_cycle 300
    # pout_start
    # 00000001
    # 00000000
    # 00000ABC
    # 00000002
    # 00000003
    # 00000000
    # pout_end
