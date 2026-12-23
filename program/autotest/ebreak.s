# TAG = ebreak
# ebreak is not implemented: like any unimplemented instruction it must restart
# the program at 0x1000 (course §3.1), so 00001000 comes twice. It is written
# after the setup, so a restart caused by the setup cannot pass the test.
# Otherwise x31 tells what ebreak did: 00BAD000 ran as MRET, 00E00000 trapped to
# mtvec, 00002000 ran as a NOP.
    .text
    la    x1, trapped
    csrrw x0, mtvec, x1
    la    x1, ran_as_mret
    csrrw x0, mepc, x1
    lui   x31, 0x1
    ebreak
    lui   x31, 0x2
    j     .
ran_as_mret:
    lui   x31, 0xBAD
    j     .
trapped:
    lui   x31, 0xE00
    j     .

    # max_cycle 300
    # pout_start
    # 00001000
    # 00001000
    # pout_end
