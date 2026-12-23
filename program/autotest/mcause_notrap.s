# TAG = mcause_notrap
# RISC-V privileged spec (mcause): mcause is written when a trap is taken,
# and never otherwise. Here a timer interrupt is pending and enabled in mie,
# but mstatus.MIE = 0, so no trap is taken: mcause must keep its reset
# value, 0. Then MIE is set, the trap is taken and mcause must say
# "interrupt" (bit 31). Only bit 31 is checked: the cause code itself is the
# CLINT's business.
# Old bug: mcause copied the CLINT's cause on every cycle where irq = 1,
# even with MIE = 0 (it read 80000080 here instead of 00000000).
    .text
    lui   x2, 0x02004           # CLINT mtimecmp: low word at +0, high at +4
    sw    x0, 0(x2)
    sw    x0, 4(x2)             # mtimecmp = 0 <= mtime: timer interrupt pending
    addi  x1, x0, 0x80
    csrrs x0, mie, x1           # mie.MTIE = 1: irq = 1, but mstatus.MIE = 0
    addi  x4, x0, 20
spin:                           # leave the interrupt pending for a while
    addi  x4, x4, -1
    bne   x4, x0, spin
    csrrs x31, mip, x0          # 00000080: the setup works, MTIP is pending
    csrrs x31, mcause, x0       # 00000000: no trap taken, mcause untouched

    la    x1, handler
    csrrw x0, mtvec, x1
    addi  x3, x0, 0
    csrrsi x0, mstatus, 8       # MIE = 1: the trap is taken now
wait:
    beq   x3, x0, wait
    j     .

handler:
    csrrs x5, mcause, x0
    srli  x31, x5, 31           # 00000001: mcause was written at trap entry
    addi  x6, x0, -1
    sw    x6, 0(x2)
    sw    x6, 4(x2)             # mtimecmp = all ones: timer interrupt cleared
    addi  x3, x0, 1
    mret

    # max_cycle 1000
    # pout_start
    # 00000080
    # 00000000
    # 00000001
    # pout_end
