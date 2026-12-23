# TAG = mret
   .text
    lui   x31, 0xFF
    la   x1, return_point
    csrrw x0, mepc, x1
    mret

    ori   x31, x0, 0xAA        # must be skipped

return_point:
    lui   x31, 0x1C
    j     .                    # an ebreak would restart the program

    # max_cycle 10000
    # pout_start
    # 000FF000
    # 0001C000
    # pout_end
    