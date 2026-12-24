# A RISC-V processor that runs Space Invaders

[![CI](https://github.com/m871-akram/Hardware-Software-Co-Design-with-RISC-V-FPGA/actions/workflows/ci.yml/badge.svg)](https://github.com/m871-akram/Hardware-Software-Co-Design-with-RISC-V-FPGA/actions/workflows/ci.yml)

A multi-cycle RV32I + Zicsr processor in VHDL for the Zybo board (Zynq xc7z010), written for Ensimag's
CEP course, where the goal is a CPU that can run a graphical program on a screen.

<img src="frames/invaders.gif" width="320" alt="Space Invaders, drawn by the simulated processor">

The picture is what the game wrote to the framebuffer while GHDL simulated the processor running it, for
0.1 s at 320×240 and with the game's waits 1000 times shorter (the board build is 1280×720 over HDMI). 79
assembly tests and 12 VHDL benches check the design. To check the tests, a script injects 73 small bugs into
the VHDL, one at a time: all 73 are caught.

## Run it

You need GHDL 6, a `riscv64-unknown-elf` GCC and Python 3.10 or later. For GHDL, unpack a
[release](https://github.com/ghdl/ghdl/releases) and add its `bin` folder to your `PATH`; on macOS, unpack
it with `tar`, not with Finder, or Gatekeeper may block it. For GCC,
`brew install riscv-software-src/riscv/riscv-gnu-toolchain` on macOS, or
`apt install gcc-riscv64-unknown-elf python3-venv` on Ubuntu 24.04 or later.

The 79 tests (20 seconds), the 12 benches (2 minutes) and the 73 injected bugs (12 minutes on 8 cores):

```bash
bash scripts/run_autotest.sh
bash scripts/run_unit_tests.sh
bash scripts/mutation/run_mutants.sh -j 3
```

The picture above (10 minutes):

```bash
make compile_invaders_sim
bash scripts/run_sim.sh --stop-time=100ms
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python scripts/render_frames.py
```

On the board, with Vivado 2019.1 and its `settings64.sh` sourced: `make fpga PROG=compteur`, or
`make fpga PROG=invaders LIB=libfemto` for the game, once `config/local.mk` gives the path of the course's
libfemto (copy `config/local.mk.example`).

## How it works

There is no pipeline: one state machine (`vhd/CPU_PC.vhd`) takes each instruction through fetch, decode and
execute in 3 to 5 cycles, and drives the datapath (`vhd/CPU_PO.vhd`). Everything else is an address: RAM,
LEDs, buttons, timer, interrupt controller and DDR sit behind one decoder. The game draws with plain `sw`
instructions to `0x8000_0000`. Each store goes through a 16-entry FIFO and becomes exactly one AXI write to
the DDR, and a full FIFO is the only thing that ever makes the CPU wait. A second AXI master reads the
picture back into its own FIFO, which the HDMI encoder empties at the pixel clock.

More in [ARCHITECTURE.md](ARCHITECTURE.md) (memory map, interrupts, resets, clocks),
[docs/testing.md](docs/testing.md) (how to write a test) and [BUGBUSTER.md](BUGBUSTER.md) (the bugs found,
and their fixes).

The course's kit supplied the datapath, the start of the state machine, the top level with its bus,
peripherals, AXI and HDMI blocks, the build scripts and the game. Written here: the other instructions, the
branch and CSR units, a new AXI write path, the fixes, most of the tests, and the GHDL scripts.

## Limitations and next steps

This version has only been simulated. Next is a Vivado build and a real monitor
([checklist](docs/board.md)), which will also give the timing and resource numbers. Known gaps: HSYNC and
VSYNC lead the pixels by one clock; `irq` enters the CPU without the register the course asks for (§5.4);
the CPU raises no exceptions (an unknown instruction restarts the program, the course's rule), cannot read
the DDR, and writes a whole word for `sb` and `sh` there.

## Test badges

One badge per test, redrawn by each full run of `bash scripts/run_autotest.sh` and committed with the
code. The CI badge at the top shows the state of the last push.

![timestamp](badges/timestamp.svg)

**Basic** — ![LUI](badges/LUI.svg) ![REBOUCLAGE](badges/REBOUCLAGE.svg) ![AUIPC](badges/AUIPC.svg) ![X0](badges/X0.svg)

**Arithmetic** — ![ADDI](badges/ADDI.svg) ![ADD](badges/ADD.svg) ![SUB](badges/SUB.svg)

**Logic** — ![OR](badges/OR.svg) ![ORI](badges/ORI.svg) ![AND](badges/AND.svg) ![ANDI](badges/ANDI.svg) ![XOR](badges/XOR.svg) ![XORI](badges/XORI.svg)

**Shifts** — ![SLL](badges/SLL.svg) ![SLLI](badges/SLLI.svg) ![SRA](badges/SRA.svg) ![SRAI](badges/SRAI.svg) ![SRL](badges/SRL.svg) ![SRLI](badges/SRLI.svg)

**Compare** — ![SLT](badges/SLT.svg) ![SLTI](badges/SLTI.svg) ![SLTIU](badges/SLTIU.svg) ![SLTU](badges/SLTU.svg)

**Branch** — ![BEQ](badges/BEQ.svg) ![BNE](badges/BNE.svg) ![BLT](badges/BLT.svg) ![BGE](badges/BGE.svg) ![BLTU](badges/BLTU.svg) ![BGEU](badges/BGEU.svg) ![BRANCH_RESERVED](badges/BRANCH_RESERVED.svg)

**Jump** — ![JAL](badges/JAL.svg) ![JAL_FAR](badges/JAL_FAR.svg) ![JALR](badges/JALR.svg) ![JALR_ODD](badges/JALR_ODD.svg)

**Load** — ![LW](badges/LW.svg) ![LH](badges/LH.svg) ![LHU](badges/LHU.svg) ![LB](badges/LB.svg) ![LBU](badges/LBU.svg) ![LB_SIGN](badges/LB_SIGN.svg)

**Store** — ![SW](badges/SW.svg) ![SH](badges/SH.svg) ![SB](badges/SB.svg) ![STORE_NEGOFF](badges/STORE_NEGOFF.svg)

**Fence and system** — ![FENCE](badges/FENCE.svg) ![FENCE_I](badges/FENCE_I.svg) ![ECALL](badges/ECALL.svg) ![EBREAK](badges/EBREAK.svg) ![WFI](badges/WFI.svg)

**CSR** — ![CSRRW](badges/CSRRW.svg) ![CSRRS](badges/CSRRS.svg) ![CSRRC](badges/CSRRC.svg) ![CSRRWI](badges/CSRRWI.svg) ![CSRRSI](badges/CSRRSI.svg) ![CSRRCI](badges/CSRRCI.svg) ![CSR_UNKNOWN](badges/CSR_UNKNOWN.svg)

**Trap return** — ![MRET](badges/MRET.svg) ![MRET_EXACT](badges/MRET_EXACT.svg) ![MRET_MIE](badges/MRET_MIE.svg)

**Interrupts (CPU)** — ![IT](badges/IT.svg) ![MEPC_IRQ](badges/MEPC_IRQ.svg) ![MCAUSE_IRQ](badges/MCAUSE_IRQ.svg) ![MRET_REIRQ](badges/MRET_REIRQ.svg) ![MCAUSE_MIE0](badges/MCAUSE_MIE0.svg) ![MCAUSE_WINDOW](badges/MCAUSE_WINDOW.svg)

**Interrupt controllers (CLINT, PLIC)** — ![MCAUSE_TIMER](badges/MCAUSE_TIMER.svg) ![MCAUSE_EXT](badges/MCAUSE_EXT.svg) ![TIMER_BOOT](badges/TIMER_BOOT.svg) ![TIMER_CMP](badges/TIMER_CMP.svg) ![PLIC_LOST](badges/PLIC_LOST.svg) ![PLIC_CLAIM](badges/PLIC_CLAIM.svg) ![PLIC_DESYNC](badges/PLIC_DESYNC.svg) ![PLIC_TWO](badges/PLIC_TWO.svg) ![IRQ_PRIORITY](badges/IRQ_PRIORITY.svg)

**DDR store path** — ![DDR_STALL](badges/DDR_STALL.svg) ![STALL_IRQ](badges/STALL_IRQ.svg)

**Evaluated demos** — ![COMPTEUR](badges/COMPTEUR.svg) ![CHENILLARD_MINIMALISTE](badges/CHENILLARD_MINIMALISTE.svg) ![CHENILLARD_ROTATION](badges/CHENILLARD_ROTATION.svg)
