# TAG = lb_sign
# Each byte lane has its own hardware path, so every address offset (0 to 3) is
# read once with bit 7 set and once with bit 7 clear.
    .text
    la    x1, data
    lb    x31, 0(x1)           # lane 0 = 80: FFFFFF80
    lb    x31, 1(x1)           # lane 1 = 7F: 0000007F
    lb    x31, 2(x1)           # lane 2 = FE: FFFFFFFE
    lb    x31, 3(x1)           # lane 3 = 01: 00000001
    lb    x31, 4(x1)           # lane 0 = 7F: 0000007F
    lb    x31, 5(x1)           # lane 1 = 80: FFFFFF80
    lb    x31, 6(x1)           # lane 2 = 01: 00000001
    lb    x31, 7(x1)           # lane 3 = FF: FFFFFFFF
    lbu   x31, 0(x1)           # LBU never sign-extends: 00000080
    lbu   x31, 7(x1)           # 000000FF
    addi  x2, x1, 8
    lb    x31, -8(x2)          # negative load offset, lane 0 again: FFFFFF80
done:
    j     done
    .align 2
data:
    .word 0x01FE7F80           # bytes in address order: 80 7F FE 01
    .word 0xFF01807F           # bytes in address order: 7F 80 01 FF
    # max_cycle 300
    # pout_start
    # FFFFFF80
    # 0000007F
    # FFFFFFFE
    # 00000001
    # 0000007F
    # FFFFFF80
    # 00000001
    # FFFFFFFF
    # 00000080
    # 000000FF
    # FFFFFF80
    # pout_end
