# RISC-V FPGA Processor Architecture

**Target**: Xilinx Zynq-7000 (xc7z010clg400-1) | **ISA**: RV32I + Zicsr | **Clock**: 100 MHz (from the 125 MHz board clock: MMCM × 8 / 10)

The bugs found in this design, and why each fix looks the way it does, are explained in
[BUGBUSTER.md](BUGBUSTER.md).

---

## System Overview

```
┌──────────────────────────────────────────────────────────────┐
│                        PROC (Top-Level)                      │
│                                                              │
│  ┌────────────┐   ┌────────────────────────────────────────┐ │
│  │  CPU       │◄─►│  PROC_bus (address-decoded mux)        │ │
│  │ multi-cycle│   │                                        │ │
│  └─────┬──────┘   ├─► RAM      32 KB @ 0x0000_1000         │ │
│        │ IRQ      ├─► IP_CLINT 48 KB @ 0x0200_0000         │ │
│  ┌─────▼─────┐    ├─► IP_PLIC  64 MB @ 0x0C00_0000         │ │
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

**Key specs**: 32-bit data/address · multi-cycle FSM, 3-5 cycles per instruction · 32×32b register file · PLIC + CLINT interrupts · 1280×720 HDMI output

---

## CPU Architecture

### Structure

```
┌─────────────────────────────────────────────────┐
│                      CPU                        │
│  ┌──────────────┐  cmd   ┌──────────────────┐   │
│  │   CPU_PC     │───────►│     CPU_PO       │   │
│  │ Control Unit │◄───────│   Datapath       │   │
│  │              │ status │                  │   │
│  │ • FSM        │        │ • Register file  │   │
│  │ • Decoder    │        │ • ALU / Logical  │   │
│  │ • Ctrl sigs  │        │ • Shifter        │   │
│  └──────────────┘        │ • Memory I/F     │   │
│                          │ • CSR (CPU_CSR)  │   │
│  ┌──────────────┐        └──────────────────┘   │
│  │   CPU_CND    │  Branch condition evaluation  │
│  └──────────────┘                               │
└─────────────────────────────────────────────────┘
```

### CPU_PC — Control Unit (`vhd/CPU_PC.vhd`)

A multi-cycle finite state machine with **53 states** (the `State_type` of `CPU_PC.vhd`). There is no
pipeline: one instruction is fetched, decoded and executed before the next one starts.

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

Responsibilities: opcode decode, state transitions, control signal generation into `PO_CMD`. Every decode
chain ends with `else state_d <= S_Error;`, so no encoding can leave the FSM stuck in `S_Decode`.

### CPU_PO — Datapath (`vhd/CPU_PO.vhd`)

| Unit | Operations |
|------|------------|
| Register file | 32×32b, x0 hardwired to 0, dual-read / single-write |
| ALU | ADD, SUB |
| Logical | AND, OR, XOR |
| Shifter | SLL, SRL, SRA (register or immediate shift) |
| Memory I/F | Byte / half-word / word, sign/zero extension |
| CPU_CSR | Machine-mode CSRs, interrupt enable/status |

Result written back via `DATA_select` mux: `DATA_from_{alu, logical, mem, pc, slt, shifter, csr}`.

### CPU_CND — Branch Conditions (`vhd/CPU_CND.vhd`)

Evaluates BEQ/BNE (equality), BLT/BGE (signed), BLTU/BGEU (unsigned). Outputs boolean `JCOND` to `PO_STATUS`.

---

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

---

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

Sources: ID 1 = UART (tied to 0 in PROC), ID 2 = push buttons (one pulse per debounced press).

| Address | Register | Behaviour |
|---|---|---|
| `0x0C00_1000` | pending | bit 1 = UART, bit 2 = push buttons; set by a rising edge of the source; read/write |
| `0x0C00_2000` | enable | bit 1 = UART, bit 2 = push buttons; read/write |
| `0x0C20_0004` | claim / complete | **read** = claim: returns the ID of the highest-priority source that is pending AND enabled (UART first), or 0, and clears its pending bit. **write** = complete: accepted and ignored |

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
- Cause given to the CPU: external first (`mcause = 0x8000000B`), then timer (`mcause = 0x80000007`):
  bit 31 = interrupt, low bits = the RISC-V cause code (11 or 7), not a copy of the mip bit.

### CPU_CSR (`vhd/CPU_CSR.vhd`)

| CSR | Address | Key bits |
|-----|---------|----------|
| mstatus | 0x300 | MIE[3] (bit 7 is a plain read/write bit: no MPIE, as in the course) |
| mie | 0x304 | MTIE[7], MEIE[11] |
| mtvec | 0x305 | Trap vector base (low 2 bits forced to 0) |
| mepc | 0x341 | Return address (low 2 bits forced to 0) |
| mcause | 0x342 | The cause IP_CLINT gives on the latest cycle with irq = 1: the highest-priority enabled source that is pending (external 0x8000000B before timer 0x80000007). Written even with MIE = 0 and no trap (course §3.2.2, figure 5), so inside a handler it changes when a higher-priority source becomes pending, or once the handler has cleared its own source while another enabled one is pending; a handler reads it first. Read-only |
| mip | 0x344 | MTIP[7], MEIP[11] (read-only) |

Operations: CSRRW / CSRRS / CSRRC (+ immediate variants CSRRWI/CSRRSI/CSRRCI). A CSR instruction that names
any other CSR number is unimplemented: it restarts at `0x1000` before anything is written.

---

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

- Every push button and switch goes through a 2-flip-flop synchronizer (`ASYNC_REG`) before any use.
- The push buttons are also debounced: a new level is accepted only after it has held for 10 ms
  (`DEBOUNCE_CYCLES` = 1,000,000 cycles at 100 MHz; 16 cycles in simulation).
- IP_PIN, IP_LED (nibble select) and the PLIC interrupt line all use the same clean copies. The PLIC line
  is one clk_proc cycle per press (a rising edge of any button).

---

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

---

## Type System & Conventions

**Base types** (`vhd/PKG.vhd`):
```vhdl
subtype w32   is unsigned(31 downto 0);
subtype w16   is unsigned(15 downto 0);
subtype waddr is unsigned(31 downto 0);
```

**Key enums**: `ALU_op_type`, `LOGICAL_op_type`, `SHIFTER_op_type`, `PC_select`, `DATA_select`.

**`PO_CMD` record** (PC → PO): bundles all control signals (ALU, logical, shifter, RF write, PC select, mem access, CSR).
**`PO_STATUS` record** (PO → PC): `IR` (instruction), `JCOND` (branch result), `IT` (interrupt pending).

**Naming**: `_d` = next-state signal, `_q` = registered value. Components prefixed `CPU_`, `IP_`, `HDMI_`.

---

## Design Decisions

| Decision | Rationale |
|---|---|
| Multi-cycle FSM, no pipeline | One instruction at a time: no hazards, no forwarding or stall logic; each instruction is a short sequence of states, easy to add and to debug; the course's PC/PO model |
| CPU_PC / CPU_PO split | Clean control/datapath boundary; independent testability; easy instruction addition |
| Strong VHDL types | Type safety over `std_logic_vector`; self-documenting enums; no synthesis overhead |
| Memory-mapped I/O | No special instructions; easy peripheral addition; standard RISC-V approach |
| Fixed-latency BRAM and peripherals; only DDR stores wait | Deterministic timing everywhere else; the slow AXI path gets a FIFO and one wait signal (`mem_busy`) |
| PLIC claim on read, complete ignored | The course's claim register "doit être lu pour acquitter" (§5.2); acknowledging on the write too lost interrupts |
| Claim ID computed from pending AND enable | A single source of truth: meip and the claim register cannot disagree |
| Edge-triggered PLIC gateways | One press is one interrupt, whatever the pulse length |
| mcause written on every irq, MRET sets MIE to 1 | The course's simplifications of RISC-V (§3.2.2, annex F.4), which the staff's tests expect |
| Two resets (`rst`, `rst_axi`) | The CPU restarts on the button; the HDMI raster and its DDR reader restart only together |
| Synchronizers on every board input | Course §5.4: every external signal goes through flip-flops |
| `mutant` generic, kept but unused | Part of the course's interface: the staff use it to build buggy versions ("mutants") of their corrected processor, which score the students' tests (CEP_cdc annex A.2.2). This CPU only passes it down; this repository's mutants edit the source instead (`scripts/mutation/`, BUGBUSTER Bug 2) |
| x31 debug output | Non-intrusive simulation output; testbench monitors RF writes to x31 |
| External > timer IRQ | Hardware events are typically more urgent; matches the RISC-V priority order |

---

## Instruction Set

| Category | Instructions |
|---|---|
| Arithmetic | ADD, ADDI, SUB |
| Logical | AND, ANDI, OR, ORI, XOR, XORI |
| Shift | SLL, SLLI, SRL, SRLI, SRA, SRAI |
| Compare | SLT, SLTI, SLTU, SLTIU |
| Branch | BEQ, BNE, BLT, BLTU, BGE, BGEU |
| Jump | JAL, JALR |
| Load | LW, LH, LHU, LB, LBU |
| Store | SW, SH, SB |
| Upper Imm | LUI, AUIPC |
| Memory ordering | FENCE (no-op: accesses are done one at a time, in order, with no cache) |
| CSR | CSRRW, CSRRS, CSRRC, CSRRWI, CSRRSI, CSRRCI (on the six CSRs above) |
| Privileged | MRET, only as the exact word `0x30200073`; sets MIE to 1 (course annex F.4) |

**Not implemented: restart at `0x1000`** (course §3.1; the CPU raises no exceptions, §5.4): ECALL, EBREAK,
WFI, FENCE.I, SRET/URET and every other SYSTEM word, CSR instructions on any other CSR, reserved encodings
(for example branch funct3 010/011) and the M/A/F/D/C extensions (which the build flags
`-march=rv32i_zicsr` already reject at assembly time).

---

## Resource Utilization

Not measured in this repository: run `report_utilization` after the next synthesis and record the
numbers here. Known from the code: 2 MMCMs are used (`MMCME2_BASE_inst` in `PROC.vhd` for clk_proc, and
the one in `ClockGenApprox.vhd` for the HDMI clocks), and the CPU has no multiplier.
