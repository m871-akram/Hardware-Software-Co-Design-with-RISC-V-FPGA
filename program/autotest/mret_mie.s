# TAG = mret_mie
# mret as the course defines it (CEP_cdc annex F.4, footnote 18: "On utilisera
# cette simplification"): pc <- mepc and mstatus.MIE (bit 3) <- 1, whatever
# bit 7 holds. Trap entry only clears MIE (section 5.4). RISC-V would instead
# copy MIE from MPIE (bit 7) on mret and save MIE into MPIE on trap entry:
# a RISC-V CPU would already fail step 1 (0x180) and never take the trap.
# Each x31 value is 0x100 * step + (mstatus & 0x88): 0x08 is MIE, 0x80 bit 7.
# The timer interrupt comes from the CLINT: mtimecmp = 0 makes it pending.
    .text
    # Step 1: mret with mstatus = 0 (cleared here: the course gives no reset
    # value): MIE must become 1
    csrrw x0, mstatus, x0
    la    x1, step1
    csrrw x0, mepc, x1
    mret                        # pc <- mepc, MIE <- 1
    j     fail                  # reached only if mret did not jump
step1:
    csrrs x5, mstatus, x0
    andi  x5, x5, 0x88
    ori   x31, x5, 0x100        # 00000108 (with RISC-V's MPIE: 00000180)

    # Step 2: a real trap. Entry clears MIE and leaves bit 7 alone
    la    x1, handler
    csrrw x0, mtvec, x1
    lui   x2, 0x02004           # CLINT mtimecmp: low word at +0, high at +4
    sw    x0, 0(x2)
    sw    x0, 4(x2)             # mtimecmp = 0 <= mtime: timer interrupt pending
    addi  x3, x0, 0
    addi  x1, x0, 0x80
    csrrs x0, mie, x1           # mie.MTIE = 1, MIE = 1 since step 1: trap taken
wait:
    beq   x3, x0, wait

    # Step 3: back from the handler, mret set MIE again; bit 7 is still 0
    csrrs x5, mstatus, x0
    andi  x5, x5, 0x88
    ori   x31, x5, 0x300        # 00000308 (with RISC-V's MPIE: 00000388)
    j     .

fail:
    lui   x31, 0xBAD00          # BAD00000: mret did not jump to mepc
    j     .

handler:
    csrrs x5, mstatus, x0
    andi  x5, x5, 0x88
    ori   x31, x5, 0x200        # 00000200 (with RISC-V's MPIE: 00000280)
    addi  x6, x0, -1
    sw    x6, 0(x2)
    sw    x6, 4(x2)             # mtimecmp = all ones: timer interrupt cleared
    addi  x3, x0, 1
    mret

    # max_cycle 1500
    # pout_start
    # 00000108
    # 00000200
    # 00000308
    # pout_end
