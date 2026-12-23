# TAG = mcause_timer
# Listed in program/sequence_tag_local: needs this repo's vhd/IP_CLINT.vhd (cause codes 7 and 11, mtimecmp reset); fails with the course kit's.
# mcause after a timer (CLINT) interrupt.
# Course spec 5.4: bit 31 = 1 for an interrupt, the other bits hold the
# RISC-V cause code. Machine timer interrupt = cause 7, so the handler
# must read 0x80000007 (not 0x80000080, which is bit 7 set as a flag).
    .text
    la    x1, handler
    csrrw x0, mtvec, x1
    lui   x2, 0x02004           # 0x02004000 = mtimecmp low, +4 = high
    addi  x3, x0, -1
    sw    x3, 4(x2)             # high = FFFFFFFF first: no early match
    addi  x3, x0, 300
    sw    x3, 0(x2)             # low  = 300
    sw    x0, 4(x2)             # high = 0  -> mtimecmp = 300
    addi  x1, x0, 0x80          # MTIE (mie bit 7)
    csrrs x0, mie, x1
    lui   x31, 0x1              # pout 00001000: setup done
    csrrsi x0, mstatus, 8       # MIE = 1
wait:
    j     wait
handler:
    csrrs x31, mcause, x0       # pout 80000007
    addi  x3, x0, -1
    sw    x3, 4(x2)             # mtimecmp high = FFFFFFFF: clears MTIP
done:
    j     done
    # max_cycle 3000
    # pout_start
    # 00001000
    # 80000007
    # pout_end
