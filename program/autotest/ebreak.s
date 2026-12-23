# TAG = ebreak
# ebreak (0x00100073) is not implemented by this CPU. Course rule (CEP_cdc §3.1):
# an unimplemented instruction sends the FSM to S_Error, which restarts the
# program at 0x1000 (the CPU raises no exceptions, §5.4).
# A restart shows up as the marker 00001000 being written again. The marker is
# written just before ebreak, after the setup, so a restart caused by the
# setup itself writes nothing and cannot pass the test by accident.
# Old bug: every SYSTEM word with funct3 = 000 ran as MRET (a jump to mepc).
# Every wrong behaviour writes its own x31 value:
#   ran as MRET -> 00BAD000   ran as a NOP -> 00002000
#   trapped to mtvec (RISC-V style) -> 00E00000   hung -> TIMEOUT
    .text
    la    x1, trapped
    csrrw x0, mtvec, x1
    la    x1, ran_as_mret
    csrrw x0, mepc, x1
    lui   x31, 0x1              # marker 00001000, written again after the restart
    ebreak
    lui   x31, 0x2              # only reached if ebreak ran as a NOP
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
