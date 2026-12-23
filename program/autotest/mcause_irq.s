# TAG = mcause_irq
# Only bit 31 of mcause (1 = interrupt) is checked: the low bits come from
# IP_CLINT, and the course kit's does not give the RISC-V cause code.
    .text
    la    x1, handler
    csrrw x0, mtvec, x1
    lui   x2, 0x02004          # x2 = mtimecmp (low word at +0, high word at +4)
    addi  x3, x0, -1
    sw    x3, 4(x2)            # high = FFFFFFFF: no match while we program it
    sw    x0, 0(x2)            # low = 0: the timer is fully defined, not pending
    addi  x1, x0, 0x80
    csrrs x0, mie, x1          # mie.MTIE (bit 7)
    csrrsi x0, mstatus, 8      # mstatus.MIE (bit 3)
    lui   x31, 0x1             # 00001000: set up, no interrupt yet
    lui   x6, 0x0200C
    lw    x7, -8(x6)           # x7 = mtime low word
    addi  x7, x7, 100
    sw    x7, 0(x2)            # deadline = now + 100 cycles
    sw    x0, 4(x2)            # armed
wait:
    j     wait
handler:
    # Read mcause before disarming the timer: mcause follows irq (course
    # 3.2.2), and a CPU that registers irq (course 5.4) but not the cause
    # writes it one cycle late, so a read after the disarm could see 0.
    csrrs x5, mcause, x0
    addi  x3, x0, -1
    sw    x3, 4(x2)            # disarm the timer
    srli  x31, x5, 31          # 00000001: mcause bit 31 = 1 (an interrupt)
done:
    j     done
    # max_cycle 1000
    # pout_start
    # 00001000
    # 00000001
    # pout_end
