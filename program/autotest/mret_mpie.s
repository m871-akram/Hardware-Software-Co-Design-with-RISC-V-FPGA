# TAG = mret_mpie
# mstatus.MPIE (bit 7) remembers MIE (bit 3) across a trap
# (RISC-V privileged spec, mstatus "Privilege and Global Interrupt-Enable Stack"):
#   trap entry : MPIE <- MIE, then MIE <- 0
#   mret       : MIE <- MPIE, then MPIE <- 1
# The course (CEP_cdc §F.4, footnote 18) simplifies mret to "MIE <- 1"; this
# CPU now follows RISC-V. Each x31 value is 0x100 * step + (mstatus & 0x88),
# where 0x80 is MPIE and 0x08 is MIE.
# The timer interrupt comes from the CLINT: mtimecmp = 0 makes it pending.
    .text
    # Step 1: software clears MPIE, then mret outside a trap: MIE must be 0
    addi  x1, x0, 0x88
    csrrw x0, mstatus, x1       # MPIE = 1, MIE = 1
    addi  x1, x0, 0x80
    csrrc x0, mstatus, x1       # MPIE = 0, MIE = 1
    la    x1, step1
    csrrw x0, mepc, x1
    mret                        # MIE <- MPIE (0), MPIE <- 1
step1:
    csrrs x5, mstatus, x0
    andi  x5, x5, 0x88
    ori   x31, x5, 0x100        # 00000180 (the old CPU forced MIE to 1: 00000108)

    # Step 2: mret with MPIE = 1: MIE comes back to 1
    la    x1, step2
    csrrw x0, mepc, x1
    mret                        # MIE <- MPIE (1), MPIE <- 1
step2:
    csrrs x5, mstatus, x0
    andi  x5, x5, 0x88
    ori   x31, x5, 0x200        # 00000288

    # Step 3: a real trap. Entry must copy MIE (1) into MPIE (cleared first)
    la    x1, handler
    csrrw x0, mtvec, x1
    lui   x2, 0x02004           # CLINT mtimecmp: low word at +0, high at +4
    sw    x0, 0(x2)
    sw    x0, 4(x2)             # mtimecmp = 0 <= mtime: timer interrupt pending
    addi  x1, x0, 0x80
    csrrc x0, mstatus, x1       # MPIE = 0, MIE = 1
    addi  x3, x0, 0
    csrrs x0, mie, x1           # mie.MTIE = 1 (x1 = 0x80): the trap is taken
wait:
    beq   x3, x0, wait

    # Step 4: back from the handler, mret restored MIE from MPIE
    csrrs x5, mstatus, x0
    andi  x5, x5, 0x88
    ori   x31, x5, 0x400        # 00000488
    j     .

handler:
    csrrs x5, mstatus, x0
    andi  x5, x5, 0x88
    ori   x31, x5, 0x300        # 00000380: MPIE = old MIE (1), MIE = 0
    addi  x6, x0, -1
    sw    x6, 0(x2)
    sw    x6, 4(x2)             # mtimecmp = all ones: timer interrupt cleared
    addi  x3, x0, 1
    mret

    # max_cycle 1500
    # pout_start
    # 00000180
    # 00000288
    # 00000380
    # 00000488
    # pout_end
