# TAG = store_negoff
# Store offsets are 12-bit SIGNED immediates (S-type: imm[11:5] in bits 31..25,
# imm[4:0] in bits 11..7, sign = bit 31). A negative offset must reach BELOW
# the base register. Every store below uses a negative offset; the loads that
# check them use offsets >= 0, so they do not depend on what is tested.
    .text
    la    x2, buf_end          # base register points just past the buffer
    li    x1, 0x12345678
    sw    x1, -4(x2)           # word at buf+12: 12345678
    sb    x1, -1(x2)           # byte at buf+15: 78, word becomes 78345678
    sh    x1, -6(x2)           # half at buf+10: 5678, word at buf+8 becomes 5678CCCC
    sb    x1, -7(x2)           # byte at buf+9: 78, word becomes 567878CC
    la    x3, buf
    addi  x4, x3, 1024
    addi  x4, x4, 1024         # x4 = buf + 2048
    li    x5, 0x5A5AA5A5
    sw    x5, -2048(x4)        # most negative offset: lands on buf+0
    lw    x31, 12(x3)          # 78345678
    lw    x31, 8(x3)           # 567878CC
    lw    x31, 4(x3)           # BBBBBBBB: untouched
    lw    x31, 0(x3)           # 5A5AA5A5
done:
    j     done
    .align 2
buf:
    .word 0xAAAAAAAA
    .word 0xBBBBBBBB
    .word 0xCCCCCCCC
    .word 0xDDDDDDDD
buf_end:
    # max_cycle 300
    # pout_start
    # 78345678
    # 567878CC
    # BBBBBBBB
    # 5A5AA5A5
    # pout_end
