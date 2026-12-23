# TAG = mcause_ext
# Listed in program/sequence_tag_local: needs this repo's vhd/IP_CLINT.vhd (cause codes 7 and 11, mtimecmp reset); fails with the course kit's.
# mcause after an external (PLIC) interrupt.
# Course spec 5.4: bit 31 = 1 for an interrupt, the other bits hold the
# RISC-V cause code. Machine external interrupt = cause 11, so the handler
# must read 0x8000000B (not 0x80000800, which is bit 11 set as a flag).
# mcause is read first thing in the handler, before the claim.
    .text
    la    x1, handler
    csrrw x0, mtvec, x1
    addi  x1, x0, 0x7ff
    addi  x1, x1, 1             # x1 = 0x800 = MEIE (mie bit 11)
    csrrs x0, mie, x1
    lui   x2, 0x0c002           # 0x0C002000 = PLIC enable register
    addi  x1, x0, 4             # source 2 = push buttons
    sw    x1, 0(x2)
    lui   x31, 0x1              # pout 00001000: setup done
    csrrsi x0, mstatus, 8       # MIE = 1
wait:
    j     wait
handler:
    csrrs x31, mcause, x0       # pout 8000000B
    lui   x5, 0x0c200
    addi  x5, x5, 4             # 0x0C200004 = claim register
    lw    x6, 0(x5)             # acknowledge (read claim)
done:
    j     done
    # max_cycle 3000
    # irq_start
    # 100
    # irq_end
    # pout_start
    # 00001000
    # 8000000B
    # pout_end
