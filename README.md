# Hardware-Software Co-Design — RISC-V on FPGA

[![CI](https://github.com/m871-akram/Hardware-Software-Co-Design-with-RISC-V-FPGA/actions/workflows/ci.yml/badge.svg)](https://github.com/m871-akram/Hardware-Software-Co-Design-with-RISC-V-FPGA/actions/workflows/ci.yml)

Custom RV32I + Zicsr processor written in VHDL for a Xilinx Zynq-7000 FPGA: a multi-cycle CPU (a finite
state machine, 3 to 5 cycles per instruction) with interrupts (PLIC + CLINT), memory-mapped peripherals,
a DDR framebuffer and 1280×720 HDMI output. A self-checking test suite runs without Vivado, in GHDL, on
every push.

- How it works: [ARCHITECTURE.md](ARCHITECTURE.md)
- What went wrong, how each bug was found and fixed, and what to learn from it: [BUGBUSTER.md](BUGBUSTER.md)

## Space Invaders on custom silicon

![Space Invaders simulation](frames/invaders.gif)

`C source → RISC-V .mem → GHDL simulation → VRAM log → PNG frames → GIF`

```bash
make compile_invaders_sim      # 1. compile for simulation (320x240 layout)
bash scripts/run_sim.sh        # 2. run GHDL (writes sim/vram_writes.txt)
python3 scripts/render_frames.py  # 3. render frames/invaders.gif
```

## Prerequisites

| Tool | Notes |
|------|-------|
| Xilinx Vivado 2019.1 | board builds only; source `settings64.sh` before use |
| `riscv64-unknown-elf-*` GCC and binutils | Ubuntu: `apt install gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf`; macOS: Homebrew |
| GHDL | `brew install ghdl` on macOS; CI uses GHDL 6.1.0 (llvm backend) |
| Python 3 | only to render the simulation frames |

Target FPGA: `xc7z010clg400-1`

The toolchain is found through `RVDIR`: the tools used are `$RVDIR/bin/riscv64-unknown-elf-{as,gcc,ld,objdump}`.
The default is `/usr` if `/usr/bin/riscv64-unknown-elf-as` exists, else `/opt/homebrew`. If yours is elsewhere,
set `RVDIR` in `config/local.mk` (see below). A wrong `RVDIR` stops the build with a message that says
where it was set and how to fix it.

## Build

`PROG=<name>` is always required — there is no default target.

```bash
make compile PROG=add                  # assemble to .mem
make compile PROG=invaders LIB=libfemto  # C + libfemto (see below)
make simulation PROG=add               # Vivado GUI sim
make simulation_cli PROG=add TIME=5000ns  # CLI sim (default 10000ns)
make synthesis PROG=compteur           # bitstream only
make fpga PROG=chenillard_rotation     # compile → synth → program FPGA
make autotest                          # autotests (Vivado)
bash scripts/run_autotest.sh           # autotests (GHDL)
bash scripts/run_unit_tests.sh         # VHDL unit benches (GHDL)
make clean / realclean                 # clean artifacts
```

**Key Makefile variables:** `PROG` (required), `LIB` (`libfemto` for C), `TIME` (sim duration), `TOP` (top entity, default `PROC`)

### ISA flags

Every program is built for the CPU's real ISA, `-march=rv32i_zicsr -mabi=ilp32`: the assembler, the C
compiler, the gcc link and the simulation build all use these flags, and `ld` gets `-m elf32lriscv`.
An instruction the CPU does not implement (mul/div, lr/sc/amo, floating point, compressed) is a build
error, shown as `COMPILE ERROR` by `run_autotest.sh`, instead of a silent restart in simulation.

### Machine-specific settings: `config/local.mk`

Paths that depend on your machine live in `config/local.mk`, which git ignores, so they never end up in
the repository:

```bash
cp config/local.mk.example config/local.mk   # then uncomment and edit the lines you need
```

### Space Invaders on the board (libfemto)

libfemto is not in this repository, so tell the build where it is, once per machine: in
`config/local.mk` set

```make
LIBFEMTO_DIR := /path/to/riscv32-cep/lib
```

(the folder that holds `libfemto.a` and `cep_riscv/crt.o`), then run `make compile PROG=invaders LIB=libfemto`.
You can also pass it once on the command line:
`make compile PROG=invaders LIB=libfemto LIBFEMTO_DIR=/path/to/riscv32-cep/lib`. Without it, the build
stops with a message pointing at `config/local.mk.example`.

## Architecture

```
PROC
├── CPU
│   ├── CPU_PC  — control: 53-state FSM (fetch / decode / execute), 3-5 cycles per instruction
│   ├── CPU_PO  — datapath: ALU, shifter, register file, memory access
│   ├── CPU_CND — branch condition evaluator
│   └── CPU_CSR — CSRs (mstatus, mie, mtvec, mepc, mcause, mip)
├── RAM32       — 32 KB on-chip program memory
├── PROC_bus    — memory-mapped peripheral interconnect
├── reset_sync, sync_debounce — reset synchronizers, button/switch synchronizers and debounce
└── Peripherals
    ├── IP_PLIC   — platform-level interrupt controller (push buttons)
    ├── IP_CLINT  — core-local interruptor (64-bit timer)
    ├── IP_LED    — LEDs (shows a nibble of x31 or of a written word)
    ├── IP_PIN    — push buttons and switches (read)
    ├── PS_Link   — Zynq PS + DDR: PROC_AXI (CPU store path), HDMI_AXI (framebuffer reader)
    └── HDMI      — 1280×720 at 60 Hz: timing, TMDS encoding, serializers
```

**Memory map**

| Address | Region |
|---------|--------|
| `0x0000_1000 – 0x0000_8FFF` | 32 KB on-chip RAM (code, data, stack) |
| `0x0200_0000 – 0x0200_C000` | IP_CLINT (mtimecmp at `0x0200_4000`, mtime at `0x0200_BFF8`) |
| `0x0C00_0000 – 0x1000_0000` | IP_PLIC (pending `0x0C00_1000`, enable `0x0C00_2000`, claim `0x0C20_0004`) |
| `0x3000_0000 – 0x3000_0004` | IP_LED |
| `0x3000_0008` | IP_PIN |
| `0x8000_0000 – 0x8FFF_FFFF` | DDR framebuffer (CPU writes only, through AXI) |

All signals use strongly-typed VHDL enums defined in `vhd/PKG.vhd` — extend types there before adding new operations.

## What the CPU does with non-RV32I-core instructions

The CPU implements RV32I plus the six CSRs of the course (Zicsr). Everything else is either a build
error or restarts the program at `0x1000`, as the course asks for an unimplemented instruction (§3.1);
the CPU raises no exceptions (§5.4).

| Instruction | What the CPU does | Test |
|---|---|---|
| `fence` | no-op (PC + 4): accesses are done one at a time, in order, with no cache | `fence` |
| `fence.i` (Zifencei) | restart at `0x1000` | `fence_i` |
| `ecall`, `ebreak`, `wfi` | restart at `0x1000` | `ecall`, `ebreak`, `wfi` |
| `mret` | only the exact word `0x30200073`: PC ← mepc, MIE ← MPIE, MPIE ← 1 (RISC-V; the course simplifies to MIE ← 1) | `mret`, `mret_mpie`, `c_mret_exact` |
| `sret`, `uret`, other SYSTEM words with funct3 = 000 | restart at `0x1000` | `c_mret_exact` |
| `csrrw` … `csrrci` on mstatus, mie, mtvec, mepc, mcause, mip | executed (mcause and mip are read-only) | `csrrw` … `csrrci` |
| any CSR instruction on another CSR number | restart at `0x1000`, nothing written | `csr_unknown` |
| reserved encodings (branch funct3 010/011, unknown opcodes, ...) | restart at `0x1000` | `branch_reserved` |
| M, A, F, D, C instructions (`mul`, `lr.w`, ...) | build error with the project's flags; restart if run anyway | — |

## Testing

### Autotests (76)

```bash
bash scripts/run_autotest.sh        # all tests listed in program/sequence_tag (writes the badges)
bash scripts/run_autotest.sh add    # one test (badges untouched)
```

Test format (`program/autotest/*.s`):

```asm
# TAG = add
    .text
    li    x1, 0x0000FFFF
    li    x2, 1
    add   x31, x1, x2          # carry ripples through 16 bits: 00010000
    li    x3, 0x7FFFFFFF
    add   x31, x3, x2          # signed overflow wraps to the sign bit: 80000000
done:
    j     done
    # max_cycle 300
    # pout_start
    # 00010000
    # 80000000
    # pout_end
```

Every write to `x31` is compared, in order, with the values between `pout_start` and `pout_end`;
`max_cycle` sets the simulation timeout. Pick inputs where a wrong operation gives a different answer
(here SUB, OR or XOR would not give these values; adding 0 would prove nothing). A test runs in the full
suite only if its TAG is listed in `program/sequence_tag`.

### VHDL unit benches (11)

```bash
bash scripts/run_unit_tests.sh            # every vhd/bench/unit/tb_*.vhd
bash scripts/run_unit_tests.sh tb_IP_PLIC # one bench
```

Line 1 of a bench must be `-- deps: vhd/PKG.vhd ...` (the files analyzed into `work` before the bench, in
order). An optional line 2 is `-- libs: unisim=vhd/sim/unisim_mock.vhd xpm=vhd/sim/xpm_mock.vhd`. A bench
passes if it exits with status 0 and prints a line containing `PASS`. Logs go to
`ghdl_work/unit/<bench>/<bench>.log`.

### Continuous integration

Every push and pull request runs `.github/workflows/ci.yml` on Ubuntu (GHDL 6.1.0 llvm, apt
`gcc-riscv64-unknown-elf`). It runs every test in `program/sequence_tag` on a fresh cache, then the unit
benches. Any FAILED, TIMEOUT or COMPILE ERROR test, or any failing bench, fails the job. The logs,
including each test's expected and obtained values, are attached to the run as the artifact `test-logs`.

## Adding an instruction

1. Add control signal types to `vhd/PKG.vhd`
2. Add FSM decode logic to `vhd/CPU_PC.vhd` (every decode chain ends with `else state_d <= S_Error;`)
3. Add datapath operation to `vhd/CPU_PO.vhd`
4. Write a test in `program/autotest/<insn>.s`, with inputs where a wrong operation gives a different answer
5. List its TAG in `program/sequence_tag`

## Demo programs

```bash
make fpga PROG=chenillard_minimaliste   # LED chaser
make fpga PROG=chenillard_rotation      # LED rotation
make fpga PROG=compteur                 # counter
make fpga PROG=invaders LIB=libfemto    # Space Invaders (HDMI)
```

## Vivado / board checklist

These points cannot be checked in simulation; check them after the next Vivado build.

- **Block design.** Rebuild it from `config/ps_link.tcl` (or use "Refresh Changed Modules" on
  PROC_AXI_0). PROC_AXI_0 must have a `busy` pin connected to the new output port `ddr_busy`. Validate
  Design (F6) must show no unconnected `busy`, and PROC_AXI_0's `m_axi` must still reach the SmartConnect
  (HP2). Regenerate the output products and the HDL wrapper: the generated PS_Link must have `ddr_busy`,
  like the PS_Link component in `vhd/PROC.vhd`.
- **Deleted file.** `vhd/axi/PROC_AXI_Master.vhd` no longer exists: remove it from any saved Vivado project.
- **Synthesis.** No latches in PROC_AXI_0; its two 16×32 FIFO arrays should map to distributed RAM.
- **Timing.** WNS ≥ 0 at clk_proc = 100 MHz, especially from the CPU through `mem_busy` and the bus
  decode to `ddr_we` and PROC_AXI_0; and at 74.25 MHz for the HDMI path from HDMI_PO's `ack` through
  HDMI_AXI to the FIFO's `rd_en`.
- **Clock property.** `config/ps_link.tcl` declares `axi_clk` with `FREQ_HZ` = 125 MHz, but it is driven
  by clk_proc at 100 MHz (125 × 8 / 10). Note any validation warning about it; the real timing comes from
  the MMCM constraints.
- **Debounce.** The 10 ms push-button debounce (`DEBOUNCE_CYCLES` = 1,000,000 cycles at 100 MHz) is only
  simulated with 16 cycles. On the board, one press must give exactly one interrupt.
- **ASYNC_REG.** `vhd/reset_sync.vhd` puts `ASYNC_REG` on all 16 flip-flops of each reset chain. If Vivado
  reports placement or methodology problems, keep it on the first 2 only.
- **Real monitor.** The HDMI fixes were checked in simulation only, never on a real monitor. Check that a
  picture appears right after programming and after each reset (BUGBUSTER Bug 24), that the first
  framebuffer pixel sits in the top-left corner with no 2-pixel shift (Bug 21), and that the monitor takes
  the signal as 1280×720 at 60 Hz, 16:9 (Bugs 22 and 23: preamble and AVI InfoFrame). After pressing
  reset mid-game, the game must restart and the picture must not move (Bug 19).
- **DDR stores.** If the game freezes right at start-up, the HP2 port is not accepting writes (check that
  the PS and its DDR are initialized): the CPU now waits for each DDR store instead of losing it.

---

## Test badges

Badges are written by a full run of `bash scripts/run_autotest.sh` (single-test runs leave them alone) and
committed to `badges/`.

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

**Trap return** — ![MRET](badges/MRET.svg) ![C_MRET_EXACT](badges/C_MRET_EXACT.svg) ![MRET_MPIE](badges/MRET_MPIE.svg)

**Interrupts (CPU)** — ![IT](badges/IT.svg) ![MEPC_IRQ](badges/MEPC_IRQ.svg) ![MCAUSE_IRQ](badges/MCAUSE_IRQ.svg) ![MRET_REIRQ](badges/MRET_REIRQ.svg) ![MCAUSE_NOTRAP](badges/MCAUSE_NOTRAP.svg) ![C_MCAUSE_WINDOW](badges/C_MCAUSE_WINDOW.svg)

**Interrupt controllers (CLINT, PLIC)** — ![MCAUSE_TIMER](badges/MCAUSE_TIMER.svg) ![MCAUSE_EXT](badges/MCAUSE_EXT.svg) ![P_TIMER_BOOT](badges/P_TIMER_BOOT.svg) ![PLIC_LOST](badges/PLIC_LOST.svg) ![P_PLIC_CLAIM](badges/P_PLIC_CLAIM.svg) ![P_PLIC_DESYNC](badges/P_PLIC_DESYNC.svg)

**DDR store path** — ![DDR_STALL](badges/DDR_STALL.svg) ![G_STALL_IRQ](badges/G_STALL_IRQ.svg)

**Evaluated demos** — ![COMPTEUR](badges/COMPTEUR.svg) ![CHENILLARD_MINIMALISTE](badges/CHENILLARD_MINIMALISTE.svg) ![CHENILLARD_ROTATION](badges/CHENILLARD_ROTATION.svg)
