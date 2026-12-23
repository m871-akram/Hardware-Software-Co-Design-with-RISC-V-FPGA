# Architecture

Zynq-7000 (xc7z010clg400-1), RV32I + Zicsr, 100 MHz from the 125 MHz board clock (MMCM × 8 / 10).

"Course" with a § or annex number means the course text: *Cahier des charges pour la conception d'un
processeur RISC-V*, Ensimag, 2025. [BUGBUSTER.md](BUGBUSTER.md) explains why some parts look the way they
do.

## System Overview

```
┌──────────────────────────────────────────────────────────────┐
│                        PROC (Top-Level)                      │
│                                                              │
│  ┌────────────┐   ┌────────────────────────────────────────┐ │
│  │  CPU       │◄─►│  PROC_bus (address-decoded mux)        │ │
│  │ multi-cycle│   │                                        │ │
│  └─────▲──────┘   ├─► RAM      32 KB @ 0x0000_1000         │ │
│        │ irq      ├─► IP_CLINT 48 KB @ 0x0200_0000         │ │
│  ┌─────┴─────┐    ├─► IP_PLIC  64 MB @ 0x0C00_0000         │ │
│  │ IP_PLIC   │    ├─► IP_LED         @ 0x3000_0000         │ │
│  │ IP_CLINT  │    ├─► IP_PIN         @ 0x3000_0008         │ │
│  └───────────┘    └─► DDR     256 MB @ 0x8000_0000 (write) │ │
│                                                              │
│  ┌───────────────────────────────────────────────────────┐   │
│  │ PS_Link: PROC_AXI (CPU stores) + HDMI_AXI (DDR reader)│   │
│  │ HDMI: HDMI_PC/PO → TMDS encoders → OSERDESE2 → HDMI   │   │
│  └───────────────────────────────────────────────────────┘   │
└──────────────────────────────────────────────────────────────┘
```

## CPU Architecture

`vhd/CPU.vhd` connects the control part, CPU_PC, to the datapath, CPU_PO (the course's PC/PO split),
through two records of `vhd/PKG.vhd`: `PO_cmd` carries every control signal, and `PO_status` brings back
the instruction (`IR`), the branch result (`JCOND`) and the interrupt request (`IT`). In the VHDL, `_d`
is the next value of a register and `_q` its current one. Nothing reads the `mutant` generic: it is part
of the course's interface, and the staff use it to build buggy versions of their own processor (annex
A.2.2).

### CPU_PC — Control Unit (`vhd/CPU_PC.vhd`)

A finite state machine with **53 states** (`State_type`). There is no pipeline: one instruction is
fetched, decoded and executed before the next one starts, so there are no hazards to handle.

`S_Init` → `S_Pre_Fetch` → `S_Fetch` → `S_Decode` → `S_<INST>` → `S_Fetch` or `S_Pre_Fetch`.
Special states: `S_IT` (interrupt entry), `S_Error` (unimplemented instruction: restart at `0x1000`).

Cycles per instruction, from one `S_Fetch` to the next:

| Cycles | Instructions | States |
|---|---|---|
| 3 | LUI, all register-register and register-immediate ALU, logic, shift and compare instructions, FENCE | Fetch, Decode, execute (or Pre_Fetch for FENCE) |
| 4 | AUIPC, branches, JAL, JALR, CSR instructions, MRET | Fetch, Decode, execute, Pre_Fetch |
| 5 | loads | Fetch, Decode, `S_Lw` (or `S_Lb`, `S_Lh`, ...), `S_lecture_Mem`, `S_charger_Mem` |
| 5 (+ wait) | stores | Fetch, Decode, `S_Sw` (or `S_Sb`, `S_Sh`), `S_ecriture_Mem`, Pre_Fetch; a DDR store stays in `S_ecriture_Mem` while `mem_busy = '1'` |

Interrupt entry takes 3 cycles (Fetch, `S_IT`, Pre_Fetch); the instruction just fetched is not executed,
and it is where `mret` returns.

Every decode chain ends with `else state_d <= S_Error;`, so no encoding can leave the FSM stuck in
`S_Decode`.

### CPU_PO — Datapath (`vhd/CPU_PO.vhd`)

A 32 × 32-bit register file (x0 reads 0), an adder/subtractor, a logic unit, a shifter, and byte,
half-word and word accesses with sign or zero extension. `DATA_sel` picks the result to write back.
CPU_PO also contains CPU_CND (`vhd/CPU_CND.vhd`), which compares two operands, signed or not, for the
branches and the SLT family, and CPU_CSR (described with the interrupts below).

## Memory System

### Memory Map

| Address Range | Size | Device | Notes |
|---|---|---|---|
| `0x0000_1000 – 0x0000_8FFF` | 32 KB | RAM | Code + data + stack |
| `0x0200_0000 – 0x0200_C000` | 48 KB | IP_CLINT | Timer (mtime, mtimecmp) |
| `0x0C00_0000 – 0x1000_0000` | 64 MB | IP_PLIC | External interrupt controller |
| `0x3000_0000 – 0x3000_0004` | 8 B | IP_LED | `+0`: word to show (W); `+4`: bit 0 selects that word (1) or x31 (0) (W) |
| `0x3000_0008` | 4 B | IP_PIN | Push buttons (bits 18..16) + switches (bits 3..0) (R) |
| `0x8000_0000 – 0x8FFF_FFFF` | 256 MB | DDR3 | Framebuffer, written through PROC_AXI; the CPU cannot read it |

### PROC_bus (`vhd/PROC_bus.vhd`)

Address-decoded multiplexer: for each access, a base/high range comparison selects one slave, drives its
`ce`/`we`, and selects its read data.

### Access timing

- **RAM32** (`vhd/RAM32.vhd`): 32 KB BRAM, initialized from a `.mem` file. Synchronous: read data arrives
  the cycle after the address (states `S_lecture_Mem` → `S_charger_Mem`). Layout: `.text` at `0x1000`,
  stack grows down from the top.
- **Peripherals** (IP_LED, IP_PIN, IP_PLIC, IP_CLINT): fixed latency, registered read data. They never
  make the CPU wait.
- **DDR stores**: the only access that can wait. A store to `0x8000_0000 – 0x8FFF_FFFF` goes to PROC_AXI
  (`vhd/axi/PROC_AXI.vhd`), which turns every store into exactly one AXI4 write (1 beat, 4 bytes, INCR,
  WLAST = 1, WSTRB = 1111). Stores enter a one-cycle input register, then a 16-entry FIFO; AWVALID and
  WVALID each stay high, with address and data unchanged, until their own READY; BREADY is always 1 and
  at most 8 writes are in flight. When the FIFO and the input register hold 16 stores, PROC_AXI raises
  `busy` (block-design port `ddr_busy`); PROC turns it into `mem_busy` for DDR addresses only, and the CPU
  waits in `S_ecriture_Mem`. Loads and fetches ignore `mem_busy`. WSTRB is always 1111, so `sb`/`sh` to
  the DDR write the whole word (the game only uses `sw`).
- `mem_busy` is the only CPU port that the course's interface does not have. Its default value, '0',
  keeps the course's `tb_autotest.vhd`, which leaves it unconnected, compiling and passing.

## Interrupt System

### Flow

```
External event → PLIC/CLINT → mip → irq ──► CPU_CSR: it = irq AND mstatus.MIE
                                                 │
                   every cycle with irq = 1: mcause ← cause   (even with MIE = 0)
                   S_Fetch (it = 1):        go to S_IT
                   S_IT:                    mepc   ← PC of the instruction not executed
                                            MIE    ← 0
                                            PC     ← mtvec
                                                 │
                                          Handler runs
                                                 │
                   MRET (0x30200073):       PC ← mepc, MIE ← 1
```

Both rules are the course's, which simplifies RISC-V on purpose: mcause is updated "lorsqu'une
interruption est reçue (signal irq)" (§3.2.2, figure 5), even when no trap is taken, and MRET sets MIE
to 1 (annex F.4, footnote 18: "On utilisera cette simplification"). RISC-V would write mcause only at
trap entry and restore MIE from MPIE. The staff run their own tests on this CPU (annex A.2.2), so the
course's version is the one to follow (BUGBUSTER Bugs 11 and 12).

### IP_PLIC (`vhd/IP_PLIC.vhd`)

Sources: ID 1 = UART (tied to 0 in PROC), ID 2 = push buttons (a one-cycle pulse, see Board inputs).

| Address | Register | Behaviour |
|---|---|---|
| `0x0C00_1000` | pending | bit 1 = UART, bit 2 = push buttons; set by a rising edge of the source; read/write |
| `0x0C00_2000` | enable | bit 1 = UART, bit 2 = push buttons; read/write |
| `0x0C20_0004` | claim / complete | **read** = claim: returns the ID of the highest-priority source that is pending and enabled (UART first), or 0, and clears its pending bit. **write** = complete: accepted and ignored (acknowledging here too lost presses, BUGBUSTER Bug 16) |

- The claim ID is computed from pending AND enable, and `meip = 1` exactly when that ID is not 0, so meip
  and the claim register can never disagree.
- Gateways are edge-triggered: one rising edge of a source line sets its pending bit once, however long
  the line stays high.
- Protocol: read the claim register (this acknowledges the interrupt: course §5.2, "doit être lu pour
  acquitter") → handle → optionally write the ID back (ignored). An interrupt that arrives during the
  handler stays pending and is taken after `mret`.

### IP_CLINT (`vhd/IP_CLINT.vhd`)

| Address | Register |
|---|---|
| `0x0200_4000` / `0x0200_4004` | mtimecmp, low / high word |
| `0x0200_BFF8` / `0x0200_BFFC` | mtime, low / high word |

- 64-bit `mtime` counter, incremented every clk_proc cycle (100 MHz), reset to 0.
- `mtimecmp` resets to all ones ("never"), so no timer interrupt is pending until software programs it.
- MTIP = (mtime ≥ mtimecmp), registered (one cycle of latency); a write to mtimecmp clears it at once.
- Cause given to the CPU: external first, as in RISC-V (`mcause = 0x8000000B`), then timer
  (`mcause = 0x80000007`): bit 31 = interrupt, low bits = the RISC-V cause code (11 or 7), not a copy of
  the mip bit.

### CPU_CSR (`vhd/CPU_CSR.vhd`)

| CSR | Address | Key bits |
|-----|---------|----------|
| mstatus | 0x300 | MIE[3] (bit 7 is a plain read/write bit: no MPIE, as in the course) |
| mie | 0x304 | MTIE[7], MEIE[11] |
| mtvec | 0x305 | Trap vector base (low 2 bits forced to 0) |
| mepc | 0x341 | Return address (low 2 bits forced to 0) |
| mcause | 0x342 | Cause of the highest-priority enabled source that is pending, copied on every cycle with irq = 1, even with MIE = 0 (course §3.2.2, figure 5). It can change inside a handler, so a handler reads it first. Read-only |
| mip | 0x344 | MTIP[7], MEIP[11] (read-only) |

Operations: CSRRW / CSRRS / CSRRC (+ immediate variants CSRRWI/CSRRSI/CSRRCI). A CSR instruction that names
any other CSR number is unimplemented: it restarts at `0x1000` before anything is written.

## Resets and Board Inputs

### Resets (`vhd/PROC.vhd`, `vhd/reset_sync.vhd`)

| Reset | Asserted by | Drives |
|---|---|---|
| `rst` | the reset button, or the MMCM not locked | the CPU, PROC_bus and the peripherals (IP_LED, IP_PIN, IP_PLIC, IP_CLINT, input debounce); the RAM keeps its contents |
| `rst_axi` | the MMCM not locked ONLY (power-up or clock loss) | PS_Link's `axi_rst` (SmartConnects, PROC_AXI, HDMI_AXI's DDR reader) AND HDMI_simple's `rst` |

- Both go through `reset_sync` (16 stages): asserted at once, even with no clock, and released
  synchronously to clk_proc after 16 rising edges, so every flip-flop leaves reset in the same cycle.
  16 cycles also meets AMD's minimum reset length for AXI IP (PG247).
- Why two resets: the HDMI raster and the DDR reader stay aligned only by counting pixels, so they must
  restart together. Holding HDMI_simple in reset with the AXI side means the raster can only start after
  the DDR reader, and both start from the top of a frame. If the button also reset the DDR reader while
  the raster ran on, the picture would stay rolled for good, and AXI transactions could be cut in flight.
  So the button restarts the CPU but not the AXI/HDMI side; stores already in PROC_AXI's FIFO complete
  normally.
- Inside HDMI_simple, the reset is synchronized again to the pixel clock (2 flip-flops, `ASYNC_REG`).

### Board inputs (`vhd/sync_debounce.vhd`)

- Every push button and switch goes through a 2-flip-flop synchronizer (`ASYNC_REG`) before any use
  (course §5.4).
- The push buttons are also debounced: a new level is accepted only after it has held for 10 ms
  (`DEBOUNCE_CYCLES` = 1,000,000 cycles at 100 MHz; 16 cycles in simulation).
- IP_PIN, IP_LED (nibble select) and the PLIC interrupt line all use the same clean copies. The PLIC line
  is a one-cycle pulse when the first button goes down: pressing a second one while it is held raises no
  interrupt.

## Peripheral Devices

### IP_LED (`vhd/IP_LED.vhd`) — `0x3000_0000`

The 4 LEDs show one 4-bit nibble of a 32-bit value, chosen by switches 2..0. The value is either the last
x31 write (`pout`, after reset) or the word written at `0x3000_0000`, depending on bit 0 written at
`0x3000_0004`. Reads return 0. `pout` is also what the testbench compares in simulation.

### IP_PIN (`vhd/IP_PIN.vhd`) — `0x3000_0008`

Read-only. Bits `[18:16]` push buttons, `[3:0]` switches, other bits 0 (course §5.2).

### HDMI Subsystem (`vhd/hdmi/`)

HDMI_AXI reads the DDR framebuffer (64-bit words, 2 pixels each) into a 256×64 standard FIFO, one word
ahead of the display → HDMI_PO / TMDS 8b/10b encoders → OSERDESE2 10:1 serializers (DDR) → HDMI output.

- Video mode: 1280×720 at 60 Hz (VIC 4; 1650 × 750 pixel clocks per frame), with an AVI InfoFrame whose
  checksum and BCH ECC bytes are computed from its fields.
- Clocks (`ClockGenApprox.vhd`, from the 125 MHz board clock): pixel clock 125 × 62.375 / 7 / 15 =
  74.256 MHz (nominal 74.25 MHz), serializer clock 5 × the pixel clock = 371.28 MHz.

## Instruction Set

RV32I and Zicsr, with these differences:

- ECALL, EBREAK, WFI, FENCE.I, SRET and every other SYSTEM word, reserved encodings (for example branch
  funct3 010/011) and a CSR instruction on a CSR not listed above restart the program at `0x1000`: the
  course's rule for an unimplemented instruction (§3.1). The CPU raises no exceptions (§5.4).
- FENCE is a no-op: accesses are done one at a time, in order, with no cache.
- MRET is decoded only as the exact word `0x30200073`.
- M, A, F, D and C instructions do not assemble: the build flags are `-march=rv32i_zicsr`.

## Known limitations

- HSYNC and VSYNC lead the pixels by one character, and VSYNC does not change on the HSYNC edge as
  CEA-861 asks (BUGBUSTER Bug 22).
- If the HDMI MMCM alone loses lock during a DDR read burst, the picture stays shifted by 256 pixels
  (BUGBUSTER Bug 20). Power-up, the reset button and a loss of lock of PROC's MMCM are safe:
  `tb_hdmi_axi_rst` checks them.
- `irq` reaches the mcause enable and the trap decision without the register the course asks for (§5.4).
  It comes from logic on clk_proc, the CPU's own clock. Registering irq alone would make a handler read
  mcause = 0 when irq falls right after the trap: the cause needs the same register (BUGBUSTER Bug 28).
- Resource use and timing are not measured: `make synthesis` writes them to the cache's `synth` folder
  (`PROC_utilization_opt.rpt`, `PROC_timing_summary.rpt`).
