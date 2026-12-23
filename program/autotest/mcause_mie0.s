# TAG = mcause_mie0
# mcause as the course defines it (CEP_cdc §3.2.2 and figure 5): the
# peripherals update it on every cycle where an interrupt request arrives
# (irq = 1), whether mstatus.MIE lets a trap happen or not. Here a timer
# interrupt is pending and enabled in mie, but MIE = 0: no trap may be taken,
# yet mcause must already say "interrupt" (bit 31). RISC-V would leave mcause
# alone until a trap. Only bit 31 is checked: the cause code itself comes
# from the CLINT.
    .text
    csrrw x0, mstatus, x0       # MIE = 0 (the course gives no reset value)
    la    x1, fail
    csrrw x0, mtvec, x1         # a trap would go to fail: MIE = 0 must prevent it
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
    csrrs x5, mcause, x0
    srli  x31, x5, 31           # 00000001: mcause was written, with no trap
    addi  x6, x0, -1
    sw    x6, 0(x2)
    sw    x6, 4(x2)             # mtimecmp = all ones: nothing pending any more
    j     .

fail:
    lui   x31, 0xBAD00          # BAD00000: a trap was taken although MIE = 0
    j     .

    # max_cycle 1000
    # pout_start
    # 00000080
    # 00000001
    # pout_end
