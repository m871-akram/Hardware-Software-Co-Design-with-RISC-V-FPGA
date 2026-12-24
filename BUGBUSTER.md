# BUGBUSTER

Bugs found and fixed in this design, its tests and its tools. "Symptom" says what went wrong before the fix, and
"Root cause" quotes commit `7f5f6ea`, the last one before the fixes; the rest is about the current code.

## How to reproduce a "How found"

| What | Command |
|---|---|
| All autotests (79: the 65 of `program/sequence_tag` and the 14 of `program/sequence_tag_local`, Bug 28) | `bash scripts/run_autotest.sh` |
| Only the course's list | `TAG_LISTS=program/sequence_tag bash scripts/run_autotest.sh` |
| One autotest | `bash scripts/run_autotest.sh ecall` |
| All VHDL unit benches (12, `vhd/bench/unit/tb_*.vhd`) | `bash scripts/run_unit_tests.sh` |
| One unit bench | `bash scripts/run_unit_tests.sh tb_IP_PLIC` |
| An old file, with line numbers | `git show 7f5f6ea:vhd/CPU_PC.vhd \| cat -n` |
| The whole old code in a second folder | `git worktree add ../cep-before 7f5f6ea` |
| Mutation testing, all 73 mutants (12 minutes on an 8-core Mac; see Bug 2) | `bash scripts/mutation/run_mutants.sh -j 3` |
| Mutation testing, one mutant (the unmodified design runs first) | `bash scripts/mutation/run_mutants.sh M01` |
| The list of mutants; a check that each one still applies | `python3 scripts/mutation/mutate.py --table` and `--check` |
| Space Invaders' game logic on the host (Bug 25) | `bash scripts/invaders_host/run.sh` |

**Reverting one fix.** Many entries give one line to put back. Edit it, run the test named next to it,
watch it fail, then undo the edit. `git checkout -- <file>` does that only if the file was committed
first: it drops every uncommitted change in it.

**Running the old code.** The old `scripts/run_autotest.sh` replays its cache (Bug 1): wipe it before
each run with `rm -rf /tmp/$USER/.CEPcache`. The current code uses the same folder unless `CEP_TMP_DIR`
names another (`export CEP_TMP_DIR=/some/folder/.CEPcache`, used only for that), so never run both suites
at once without it.

## Contents

| Area | Bugs |
|---|---|
| Tests and tools | [1 - Stale cache](#bug-1---a-warm-simulation-cache-replayed-old-results) · [2 - Hollow tests](#bug-2---hollow-tests-a-green-suite-that-missed-16-of-42-injected-bugs) · [3 - objtomem NR vs NF](#bug-3---objtomemawk-read-the-wrong-fields-nr-instead-of-nf) · [4 - rv32g flags](#bug-4---programs-were-built-for-rv32g-a-bigger-isa-than-the-cpu) · [5 - libfemto link](#bug-5---space-invaders-could-not-link-with-libfemto-then-lost-its-startup-code) · [6 - realclean](#bug-6---make-realclean-deleted-a-folder-outside-the-project) · [28 - Course tag list](#bug-28---tests-listed-for-the-courses-grader-depended-on-this-repositorys-own-files-and-choices) · [29 - run_sim counters](#bug-29---run_simsh-counted-frame-markers-as-pixel-writes) |
| CPU | [7 - SYSTEM aliasing](#bug-7---ecall-ebreak-and-wfi-ran-as-mret) · [8 - Reserved branch](#bug-8---a-reserved-branch-encoding-froze-the-cpu) · [9 - Unknown CSRs](#bug-9---unknown-csrs-silently-read-mepc-and-dropped-writes) · [10 - RF_value latch](#bug-10---a-32-bit-latch-hidden-in-the-datapath-rf_value) · [11 - mcause and irq (not a bug)](#bug-11---not-a-bug-mcause-follows-irq-as-the-course-asks) · [12 - MRET and MIE (not a bug)](#bug-12---not-a-bug-mret-sets-mie-to-1-as-the-course-asks) · [13 - FENCE](#bug-13---fence-restarted-the-program) |
| Interrupts and board I/O | [14 - mcause encoding](#bug-14---mcause-held-a-one-hot-bit-instead-of-the-cause-code) · [15 - mtimecmp reset](#bug-15---mtimecmp-had-no-reset-so-a-timer-interrupt-was-pending-from-boot) · [16 - PLIC claim-on-write](#bug-16---writing-the-plic-claim-register-also-acknowledged-so-presses-were-lost) · [17 - PLIC desync](#bug-17---plic-claim-and-pending-bits-could-disagree-and-a-long-pulse-gave-several-interrupts) · [18 - Raw buttons](#bug-18---push-buttons-and-switches-were-used-raw) · [19 - Resets](#bug-19---resets-released-asynchronously-and-the-axi-side-never-reset) |
| Memory and video | [20 - AXI VALID](#bug-20---axi-valid-dropped-before-the-handshake) · [21 - HDMI 2-pixel shift](#bug-21---the-picture-was-shifted-2-pixels-to-the-right) · [22 - Preamble CTL](#bug-22---the-8th-preamble-character-had-the-wrong-ctl) · [23 - InfoFrame](#bug-23---the-avi-infoframe-was-unreadable) · [24 - HDMI reset](#bug-24---the-hdmi-reset-was-released-asynchronously) · [27 - Clock crossings](#bug-27---reset-crossings-between-the-axi-and-pixel-clocks-had-no-synchronizer-and-no-timing-exception) |
| Game | [25 - Game over](#bug-25---game-over-kept-the-old-games-counters) · [26 - Alien 6](#bug-26---alien-6-started-off-screen-in-the-simulation-layout) |
| Documentation | [30 - Docs vs code](#bug-30---the-documentation-described-a-different-processor) |

Bugs 11 and 12 are not bugs: the course asks for that behaviour. They are here because "fixing" them
toward RISC-V is an easy mistake.

## Bug 1 - A warm simulation cache replayed old results

### Symptom

- After one full run, running the suite again reported 49/49 PASSED even with a broken CPU.
- Experiment: make ADD compute SUB in `vhd/CPU_PC.vhd` (state `S_Add`), then run the suite again on the
  warm cache: 49/49 PASSED. With the cache wiped, the same CPU gives `compteur FAILED`.
- Related: after a flag changed in a makefile, or after a failed `.mem` conversion, `make` kept using
  the old files and said everything was up to date.

### How found

- By the experiment above: inject a known bug, run the suite, and check that it turns red. It didn't.
- Today, on a warm cache, put the bug back in state `S_Add` of `vhd/CPU_PC.vhd` (`ALU_plus` becomes
  `ALU_minus`), then run `bash scripts/run_autotest.sh compteur` and `bash scripts/run_autotest.sh add`:
  both report FAILED (exit status 1). Undo with `git checkout -- vhd/CPU_PC.vhd`.

### Root cause

- `config/compile_RISCV.mk:115-127` (and `:129-140` for C tests): the per-test folder
  `$(SIM_DIR)/<test>` is a cached make target. Its recipe ended with `cp $@/* $(SIM_DIR)/` (lines 127
  and 140), which copied the test's files (`test_default.mem`, `.irq`, `.out`, `.setup`) to the place
  the testbench reads. Once the folder was up to date, make skipped the whole recipe, copy included.
  `$(SIM_DIR)` then kept the files of the last test whose recipe had run, so every test simulated that
  one program and compared it with that one list of expected values.
- `scripts/run_autotest.sh:17` hard-coded `TMP_DIR="/tmp/$(whoami)/.CEPcache"`, while
  `config/directory.mk:10-19` uses `/scratch/$USER/.CEPcache` when `/scratch` exists (the school
  machines): the runner could read a different cache than the one make wrote. Lines 241-256 rewrote
  the badges on every run, single-test runs included, and line 251 always wrote an "invaders: passing"
  badge that no test checks.
- `config/compile_RISCV.mk:152-166`: the `.o`, `.elf` and `.mem` rules listed only the source file. make
  compares file dates, so it cannot see that a flag, the linker script or `objtomem.awk` changed. And
  `objdump ... | awk ... > $@` (line 166) leaves `$@` behind when awk fails. `Makefile:115-125` had the
  same gap for `mem/invaders_sim.elf` and `.mem`.

### Fix

- `config/compile_RISCV.mk`: the copy moved into the phony target `mem_files`, which runs on every
  compile.
- The `.o`, `.elf` and `.mem` rules also depend on the makefiles and `config/local.mk` (`BUILD_DEPS`),
  the linker script and `objtomem.awk`. `Makefile` does the same for Space Invaders, and both add
  `.DELETE_ON_ERROR:`.
- `scripts/run_autotest.sh` asks make where the cache is (`make print-SIM_DIR`), and `config/directory.mk`
  accepts a `CEP_TMP_DIR` override, so several checkouts can test side by side.
- Only a full run draws the test badges, not one test or a `TAG_LISTS` run, and the fake invaders badge
  is gone.
- `scripts/run_autotest.sh` deletes an old `./tb_autotest` before elaborating, and runs the design with
  `ghdl -r` when `ghdl -e` writes no executable. That is the case with GHDL's mcode backend, which GHDL
  recommends where it exists (x86 and x86-64): "If mcode is used, this command elaborates the design but
  does not generate anything" (GHDL's documentation, "Elaboration [-e]"). The old runner always ran
  `./tb_autotest`: with mcode it found none, hid the error, and reported TIMEOUT for every test that
  built.
- Still true: macOS's `/usr/bin/make` (GNU make 3.81) compares dates to the second (measured: a `.s`
  edited in the same second as the previous build was not rebuilt). A script that edits a `.s` file
  and rebuilds at once should wait one second, or wipe the cache.

### Lesson

- A make rule should build its target and nothing else: a side effect inside a cached rule vanishes once the target is up to date.
- Put side effects in a phony target that always runs, and list every file that shapes the output as a prerequisite.
- Test the harness itself: break the design on purpose and check that the suite turns red.
- Spec: GNU make manual, "Phony Targets", "Types of Prerequisites" and "Errors in Recipes" (`.DELETE_ON_ERROR`).

## Bug 2 - Hollow tests: a green suite that missed 16 of 42 injected bugs

### Symptom

All 49 autotests passed and every badge was green. Yet a CPU still passed every test if CSRRS
overwrote the CSR instead of setting bits, SLTU compared signed, ORI computed XOR, MRET left interrupts
disabled, x0 could be written, or a trap saved PC+4 in mepc. Of 42 realistic one-line bugs injected
into the VHDL one at a time, 16 were never noticed. "ADD computes SUB" was caught only by luck, by
`compteur`.

### How found

Mutation testing. A *mutant* is a copy of the design with one small, realistic change, for example
`WRITE_mode_set` replaced by `WRITE_mode_simple` in state `S_Csrrs`, so that CSRRS overwrites. The whole
suite runs on each mutant. If no test fails, the mutant *survives*: no test can see that bug. 16 of the
42 mutants survived, and reading the tests that should have killed them showed why.
`bash scripts/mutation/run_mutants.sh -j 3` repeats this: it runs the unmodified design, then every
mutant of `scripts/mutation/mutate.py` (the original 42 and 31 added since), each in its own copy of the
repository, and prints KILLED with the failing tests, or SURVIVED. It stops at once if the unmodified
design fails: KILLED only means "some test failed", so a test that fails on every design would kill every
mutant. `-n` skips that check.

Redo one by hand: in state `S_Ori` of `vhd/CPU_PC.vhd` change `LOGICAL_or` to `LOGICAL_xor`, then run
`bash scripts/run_autotest.sh ori`. Today the test FAILS; the old `ori.s` passed with this mutant. Undo
with `git checkout -- vhd/CPU_PC.vhd`.

### Root cause

The tests did not run, or did not check, what they were named after:

- `program/autotest/csrrw.s`, `csrrs.s`, `csrrc.s`, `csrrwi.s`, `csrrsi.s` and `csrrci.s` were the same
  program under six different TAG lines. Each held one `csrrw` (line 8) and two `csrrs` (lines 11 and
  19). The only expected value, `0000F000` (line 35), came from the first instruction, `lui x31, 0xF`
  (line 3). CSRRC, CSRRWI, CSRRSI and CSRRCI never ran, and no CSR value was ever compared.
- `sltu.s:5` and `:10` ran `slt`. `sltiu.s:6` ran `slt x31, x1, 000`, which the assembler turns into
  SLTI. SLTU and SLTIU never ran.
- Operands that hide mistakes: `ori.s:4-9` and `xori.s:4-9` combine 0x12345000 with 0x0FF, 0x100 and
  0x7FF. No set bit is shared, so OR, XOR and ADD give the same answer. `andi.s` did catch ANDI→OR, but
  every ANDI result it checked was 0, so it could not catch a constant-0 result or a wrong immediate
  sign extension. `add.s:4-7` only ever added 0, where ADD, SUB, OR and XOR all agree.
- No test wrote x0 and read it back, jumped to an odd JALR target, stored with a negative offset,
  checked the result of a JAL whose offset has bit 11 set, loaded a negative byte at offset 0 with LB,
  read mepc or mcause, or waited for a second interrupt.

### Fix

12 tests rewritten and 8 directed tests added, all in `program/autotest/`:

- `add`, `andi`, `ori`, `xori`: operands with carries and shared set bits, so ADD, SUB, OR and XOR (and
  ORI, XORI, ADDI) give different answers. In the last three, comments such as `(OR: 123456FF)` say what a
  wrong operation would produce.
- `sltu`, `sltiu`: operands whose signed and unsigned orders differ (FFFFF000 vs 1, 7FFFFFFF vs
  80000000), plus negative immediates for SLTIU.
- `csrrw` ... `csrrci`: the old value read, the new value seen by the next read, rd = x0 (must still
  write) and rs1 = x0 / uimm = 0 (must not write), on mtvec and mepc. On those two CSRs a forbidden
  write of the same value is invisible, so the tests can only show that the CSR is unchanged; the
  comments now say exactly that.
- New: `x0`, `jalr_odd`, `store_negoff`, `jal_far`, `lb_sign`, and `mepc_irq`, `mcause_irq`,
  `mret_reirq`, driven by the CLINT timer.
- `tb_IP_CLINT` check 3 asserts that MTIP stays 0 on every cycle before mtime reaches mtimecmp (a timer
  firing 30 cycles early used to pass).
- Of the 73 mutants, 67 are for the autotests and 6 for the PROC_AXI benches. Three of those added later
  survived at first, and each showed an untested behaviour: M91 (one claim read acknowledges two pending
  PLIC sources), M96 (the timer compares with `>` instead of `>=`) and M97 (the timer interrupt wins when
  both are pending). `plic_two`, `timer_cmp` and `irq_priority` now kill them: 73 of 73.

### Lesson

- A passing test only shows that the CPU agrees with the test on the inputs it tried.
- `ori x31, x1, 0x0FF`: with x1 = 12345000, OR, XOR and ADD all give 123450FF; with x1 = 12345678 they give 123456FF / 12345687 / 12345777.
- Choose inputs where the likely mistakes disagree, and check what an instruction returns AND what it changes.
- Mutation testing measures this: every surviving mutant points at a missing check.
- A mutation score means something only next to a green baseline: the unmodified design must pass the same tests in the same run.
- Spec: course §2.2 (tests graded on quantity, relevance, progression) and annex A.2.2 (the course's own mutants); RISC-V Unprivileged ISA, RV32I and "Zicsr" chapters.

## Bug 3 - objtomem.awk read the wrong fields (NR instead of NF)

### Symptom

Every autotest `.mem` looked right. But the libfemto build of Space Invaders got an extra, non-hex word,
`0000leab`, in the middle of its `.mem`. The GHDL loader silently skips such a word; another loader
could reject the file, or shift every later word by one address. An unaligned section also "passed"
with exit status 0, and an empty input (objdump failed) gave an empty `.mem` and exit status 0.

### How found

Comparing the awk output with an independent tool (objcopy raw bytes) on small ELFs whose ASCII column
holds hex-looking text. You can see it with a 7-line input where the 3rd data line's ASCII column
starts with `able`:

```bash
printf '\nx.elf:     file format elf32-littleriscv\n\nContents of section .text:\n 1000 b7f00000 13000000 13000000 13000000  ................\n 1010 13000000 13000000 13000000 13000000  ................\n 1020 61626c65 20747261 70202564 20402025  able trap %%d @ %%\n' > sample.txt
git show 7f5f6ea:bin/objtomem.awk > old_objtomem.awk
awk -f old_objtomem.awk sample.txt
awk -f bin/objtomem.awk sample.txt
awk -f bin/objtomem.awk /dev/null; echo $?
```

The old script's last word before `FFFFFFFF` is `0000leab`; the current one prints no such word. On an empty
input the current one says `no section found` and exits 1; the old one printed nothing and exited 0.

### Root cause

- `bin/objtomem.awk:61`: `for (i = 2; i <= NR; i++)`. NR is the line number in the whole input, not the
  number of fields on the line (NF). objdump prints 4 header lines, so the first data line is line 5,
  where `i <= 5` happens to stop right after the 4 words. From line 6 on, the loop walks into the ASCII
  column.
- `bin/objtomem.awk:63`: `v ~ /[0-9a-f]{2,8}/` has no anchors, so `able` matches (it contains `ab`). It
  is padded to `able0000` and byte-swapped to `0000leab`.
- `bin/objtomem.awk:52-57`: awk division is floating point, so `(x/4)*4 == x` is always true and the
  alignment check could never fire; if it had, the bare `exit` returned status 0.
- `bin/objtomem.awk:80-84`: the END block never checked that a section had been read.

### Fix

- `bin/objtomem.awk` keeps only the hex area: it drops the address, cuts at the first double space (where
  the ASCII column starts) and expects 1 to 4 words.
- A word must match the anchored 8-digit pattern `HEX8`; a short one (2, 4 or 6 digits) is allowed only
  as the last word of a section.
- Alignment is checked with `addr % 4`, and `fail()` prints the line number and exits 1.
- No section at all (empty or foreign input) is an error, exit 1. In `objdump ... | awk ... > x.mem` the
  pipeline's status is awk's, so awk itself must refuse.
- `.DELETE_ON_ERROR:` (Bug 1) then deletes the half-written `.mem`.

### Lesson

- NR is the line number in the whole input; NF is the number of fields on this line.
- Anchor a pattern that must match a whole token: `/^[0-9a-f]{8}$/`, not `/[0-9a-f]{2,8}/`. In awk, `7/4*4 == 7`: test alignment with `x % 4`.
- A converter that fails, or gets no input, must exit non-zero, or make keeps its output as if it had worked.
- Compare a home-made converter with an independent tool (here objcopy).
- Spec: GNU binutils objdump `-s` output format; POSIX awk (NR, NF, `%`); POSIX shell (a pipeline's status is its last command's).

## Bug 4 - Programs were built for rv32g, a bigger ISA than the CPU

### Symptom

A test using `mul` (M extension) built without any error. In simulation the CPU met an instruction it
does not have, went to its error state and restarted at 0x1000, so the test simply FAILED (or, for an
instruction elsewhere, timed out) instead of giving a clear build error. Separately, when the
toolchain was not where the makefiles looked (for example on a machine with only the course's old
riscv32 toolchain), every test showed a bare COMPILE ERROR with no hint about the cause.

### How found

Write a scratch test that uses `mul`, then run it:

```asm
# TAG = zz_mul
    .text
    lui x31, 0
    lui x1, 0x12345
    addi x2, x0, 1
    mul x31, x1, x2
    # max_cycle 50
    # pout_start
    # 00000000
    # 12345000
    # pout_end
```

Save it as `program/autotest/zz_mul.s`. `bash scripts/run_autotest.sh zz_mul` now gives COMPILE ERROR,
and `make compile PROG=zz_mul` prints
``Error: unrecognized opcode `mul x31,x1,x2', extension `m' or `zmmul' required``. With the old flag put
back (`RV_ARCH := -march=rv32g -mabi=ilp32` in `config/compile_RISCV.mk`), the same test builds and
FAILS. Its result file, `sim/zz_mul/test_default.test` in the cache folder
(`make -s --no-print-directory print-TMP_DIR` prints where that is), says
`pout expect : 0x12345000  get : 0x00000000`: the CPU restarted at 0x1000 and ran `lui x31, 0` again.
Delete the scratch test and undo the edit afterwards.

### Root cause

- `config/compile_RISCV.mk:40`: `ASFLAGS := -march=rv32g -mabi=ilp32`. rv32g means RV32I + M + A + F + D
  + Zicsr + Zifencei, so the assembler accepted instructions this CPU does not have.
- The C code used `-march=rv32i` (`:42`) and the simulation build used `rv32i` without Zicsr
  (`Makefile:102`): three different targets for one CPU.
- `config/compile_RISCV.mk:31` and `Makefile:98-99` forced `/usr/bin` or `/opt/homebrew/bin`, and nothing
  checked that the tools existed before using them.

### Fix

- `config/compile_RISCV.mk`: `RV_ARCH := -march=rv32i_zicsr -mabi=ilp32`, used by `ASFLAGS`, `CFLAGS` and
  the gcc link; ld gets `-m elf32lriscv`. `Makefile` uses `rv32i_zicsr` for the simulation build.
  `BUILD_DEPS` (Bug 1) rebuilds everything when these flags change.
- `config/directory.mk`: the toolchain comes from `RVDIR` (default `/usr` if the Linux package is
  installed, else `/opt/homebrew`), which `config/local.mk` can set.
- `config/compile_RISCV.mk`: `check_toolchain` says which tool is missing, where `RVDIR` was set
  (environment, command line or makefile, through `$(origin RVDIR)`) and how to fix it. It is an
  order-only prerequisite of the build rules, and `scripts/run_autotest.sh` runs it once before the
  tests.

### Lesson

- `-march` must describe the hardware you run on, not the biggest ISA the toolchain knows: the `g` in rv32g is IMAFD + Zicsr + Zifencei.
- A build error costs seconds; a wrong result in simulation costs a debugging session.
- Check what an ELF was built for: `riscv64-unknown-elf-readelf -A prog.elf | grep arch`
- Check configuration up front and name the wrong knob (`$(origin VAR)` says where a make variable came from).
- Spec: course §3.1 (unimplemented instruction → error state → restart at 0x1000); RISC-V Unprivileged ISA, "G" = IMAFD_Zicsr_Zifencei; GNU make manual, "The origin Function".

## Bug 5 - Space Invaders could not link with libfemto, then lost its startup code

### Symptom

`make compile PROG=invaders LIB=libfemto` failed with `cannot find crt.o`, `cannot find setup.o` and
`cannot find -lfemto`. Pointed at the right folder, it failed with
``ABI is incompatible with that of the selected emulation: target emulation `elf32-littleriscv' does not match `elf64-littleriscv'``.
Once the flags were fixed it linked with no warning at all, but the code at 0x1000 was the game's own
`_start` (set sp, jump to main): mtvec was never set, `.bss` was never cleared and `arch_setup()` never ran.

### How found

Both link errors come back on the old code. On the current code, with libfemto available:

```bash
make compile PROG=invaders LIB=libfemto LIBFEMTO_DIR=/path/to/riscv32-cep/lib
ELF=$(make -s --no-print-directory print-TMP_DIR)/mem/invaders.elf
riscv64-unknown-elf-nm $ELF | grep -E ' _start$|libfemto_start_main'
riscv64-unknown-elf-objdump -d --start-address=0x1000 --stop-address=0x1018 $ELF
```

`nm` shows `00001000 W _start` (crt.o's weak `_start`) and `libfemto_start_main`; at 0x1000 the code
does `csrw mtvec,t0`, sets sp, then `j ... <libfemto_start_main>`. Without the `-DLIBFEMTO` guard
described below, the same build links silently with `00001000 T _start` (the game's), and
`libfemto_start_main` and `arch_setup` are gone.

### Root cause

- `config/compile_RISCV.mk:46`: `LDFLAGS_FEMTO` had no `-march`/`-mabi`. The libfemto link goes through
  gcc (`:71`, `LD := $(CC)`), whose default multilib is rv64/lp64, so it pulled the 64-bit libgcc into a
  32-bit link.
- `config/directory.mk:23`: `FEMTO_DIR := $(RVDIR)`, that is `/opt/homebrew`, where there is no libfemto.
- `program/invaders/invaders.c:81-87` defines a strong `_start`, while crt.o's `_start` is weak (`nm`
  shows `W`). The linker silently keeps the strong one, and `--gc-sections` then removes all of crt.o's
  startup code, which nothing references any more.

### Fix

- `config/compile_RISCV.mk`: `LDFLAGS_FEMTO` starts with `$(RV_ARCH)`.
- `config/directory.mk` reads the untracked `config/local.mk` and sets `LIBFEMTO_DIR ?= $(RVDIR)/lib`.
  Set it once per machine in `config/local.mk` (template: `config/local.mk.example`).
- `config/compile_RISCV.mk` adds `-DLIBFEMTO=1`, and `program/invaders/invaders.c` wraps the game's
  `_start` in `#ifndef LIBFEMTO`. Now crt.o's `_start` sets mtvec and a 1 KB stack, then jumps to
  `libfemto_start_main`, which clears `.bss`, runs `arch_setup()` and calls `main`.
- `check_libfemto`, in `config/compile_RISCV.mk`, explains a missing libfemto instead of the linker's
  `cannot find crt.o`.

### Lesson

- When gcc does the link, give it the same `-march`/`-mabi` as the compile: they choose libgcc and the 32/64-bit target.
- A weak symbol (`nm`: W) loses silently to a strong one (T): there is no "multiple definition" error.
- Always check what runs at the reset address: `riscv64-unknown-elf-objdump -d --start-address=0x1000 prog.elf | head`
- Spec: GCC RISC-V options (`-march`, `-mabi`, multilib); GNU ld, weak symbols and `--gc-sections`; `config/libfemto.ld` (`ENTRY(_start)`).

## Bug 6 - make realclean deleted a folder outside the project

### Symptom

`make realclean` (through `clean_femto`) ran `rm -rf /opt/homebrew/build`: a path outside the project,
built from the toolchain prefix. It was harmless only because that folder usually does not exist.

### How found

`make -n realclean PROG=add` prints the commands without running them. In the old code (for example in
a `git worktree` of `7f5f6ea`) the list contains `rm -rf  /opt/homebrew/build`. Today the only libfemto
line is an `echo` of `libfemto is prebuilt in .../lib: nothing to clean`. Without Vivado, the dry run
then stops at the Vivado check of `config/simulation.mk` (`Outils Xilinx introuvables`, `Error 2`):
that is expected, and the lines printed before it are the ones to read.

### Root cause

`config/compile_RISCV.mk:183-185`: `clean_femto` ran `rm -rf $(FEMTO_DIR)/build`, with
`config/directory.mk:23` `FEMTO_DIR := $(RVDIR)` = `/opt/homebrew`. libfemto is prebuilt, so the project
has nothing to delete there.

### Fix

- `config/compile_RISCV.mk`: `clean_femto` only prints that libfemto is prebuilt and that there is
  nothing to clean.
- The same rule now covers the cache. `CEP_TMP_DIR` names the cache folder, and `make clean` used to
  `rm -rf` whatever it named, a folder holding other files included. It now deletes only the build's own
  folders in it (sim, mem, bit, synth, mut), removes `vhd`, `config` and the root
  `.CEPcache` only if they are links, then removes the folder only if it is empty. `config/directory.mk`
  ignores a blank `CEP_TMP_DIR` (the default cache is used) and stops with an error if it contains a
  space (make would split it into two paths) or names the repository itself. It makes a link again when
  it is missing (a clean removed it but kept the folder) or dangling (the checkout that made it has
  moved), never over a real folder, and always names the link at the repository root `.CEPcache`, which
  git ignores. `config/synthesis.mk` reads the timing report from the cache in use, not through that
  link, which may still name an older cache. Still, give the cache a folder of its own.

### Lesson

- Never `rm -rf` a path built from a variable that can point outside the repository, or be empty (`rm -rf $(EMPTY)/build` is `rm -rf /build`).
- A clean target deletes only what the build itself created; check it first with `make -n clean`.
- Spec: GNU make manual, "Instead of Executing Recipes" (`-n`).

## Bug 7 - ECALL, EBREAK and WFI ran as MRET

### Symptom

`ecall`, `ebreak` or `wfi` neither stopped nor restarted anything: the CPU jumped to the address held in
mepc (0 after reset, or wherever the last interrupt happened) and kept running from there. Tests that
ended with `ebreak` only looked fine because the testbench had already seen their last value.

### How found

`program/autotest/ecall.s`, `ebreak.s` and `wfi.s` point mepc at a label that writes `00BAD000`;
`mret_exact.s` does the same for sret, uret, and mret words with a non-zero rd or rs1. Run
`bash scripts/run_autotest.sh ecall`. Revert: in `vhd/CPU_PC.vhd` replace
`if status.IR = x"30200073" then` by `if true then`: `ecall` FAILS with
`pout expect : 0x00001000  get : 0x00BAD000` (it jumped through mepc instead of restarting).

### Root cause

`vhd/CPU_PC.vhd:298`: `elsif status.IR(14 downto 12) = "000" then state_d <= S_Mret;`. In the SYSTEM
opcode (1110011), funct3 = 000 is shared by ECALL (0x00000073), EBREAK (0x00100073), WFI (0x10500073),
MRET (0x30200073), SRET and others. They differ only in bits 31..7, which the decoder never looked at,
so every one of them became MRET.

### Fix

`S_Decode` in `vhd/CPU_PC.vhd`: for funct3 = 000, only the exact word `x"30200073"` goes to `S_Mret`;
every other word goes to `S_Error`, which restarts at 0x1000. **Here the project follows the course**
(§3.1: an unimplemented instruction restarts the program; §5.4: no exceptions), not RISC-V, where ECALL
and EBREAK raise an exception. `program/autotest/it.s` and `mret.s` now end with `j .` instead of
`ebreak`.

### Lesson

- Opcode + funct3 is not always a full decode: when several instructions share them, the other bits are part of the opcode too.
- For a fixed encoding, compare the whole word and send everything else to the error state.
- A missing check does not fail loudly: it quietly turns an unimplemented instruction into a different, real one.
- Spec: course §3.1, §5.4 and annex F.3 (mret encoding); RISC-V Privileged ISA, "Machine-Mode Privileged Instructions"; Unprivileged ISA, ECALL/EBREAK.

## Bug 8 - A reserved branch encoding froze the CPU

### Symptom

A BRANCH word with funct3 = 010 or 011 (for example 0x00002063, which can show up when data is executed
by mistake) stopped the CPU for good: no further instruction and no restart. The autotest just
reported TIMEOUT.

### How found

`bash scripts/run_autotest.sh branch_reserved` (both reserved encodings must restart). Revert: in
`S_Decode` of `vhd/CPU_PC.vhd`, replace the `state_d <= S_Error;` that ends the branch chain by `null;`:
the test reports TIMEOUT.

### Root cause

`vhd/CPU_PC.vhd:228-247`: the branch decode is an if/elsif chain over funct3 000, 001, 100, 101, 110 and
111 with no final `else`. For 010 and 011 nothing assigns `state_d`, so the default at line 125
(`state_d <= state_q`) keeps the FSM in `S_Decode` forever.

### Fix

The chain ends with `else state_d <= S_Error;`, so a reserved branch restarts like any other
unimplemented instruction. Every decode chain of `S_Decode` now ends with such an `else`.

### Lesson

- In an FSM, the default `state_d <= state_q` ("stay where you are") turns every input a decode state forgets into a deadlock.
- Every if/elsif chain or case in a decode state needs a final `else` / `when others` that goes to the error state.
- Quick check: does every path of a decode state assign `state_d` to a state other than the current one?
- Spec: course §3.1; RISC-V Unprivileged ISA, "Conditional Branches" (funct3 010 and 011 are not defined).

## Bug 9 - Unknown CSRs silently read mepc and dropped writes

### Symptom

`csrr a0, mhartid` returned the value of mepc instead of failing, and `csrw mscratch, t0` did nothing.
Code that reads the hart ID or uses mscratch got wrong values with no sign of an error.

### How found

`bash scripts/run_autotest.sh csr_unknown`: six unknown CSRs (one per CSR instruction form, including
look-alikes such as 0x340 and 0x744) must each restart the program, while the six real CSRs must not.
Revert: in `vhd/CPU_PC.vhd` replace `elsif not CSR_implemented(status.IR(31 downto 20)) then` by
`elsif false then`: the test FAILS with `pout expect : 0x00000002  get : 0x00BAD000` (the unknown CSR
read mepc, which held `00BAD000`).

### Root cause

`vhd/CPU_PC.vhd:119` sets the default `cmd.cs.CSR_sel <= CSR_from_mepc`. The `S_Csrr*` states (lines
758-961) override it only for 0x300, 0x304, 0x305, 0x341, 0x342 and 0x344, with no `else`, and their
write enable stays at its default. The SYSTEM decode (lines 282-301) never checked the CSR number, so
any other number ran with those defaults: read mepc, write nothing.

### Fix

`vhd/CPU_PC.vhd` adds `CSR_implemented()`, which lists the six CSRs of the course (annex F.3). `S_Decode`
sends any other CSR number to `S_Error` before rd or a CSR can be written. RISC-V would raise an
illegal-instruction exception; this CPU has no exceptions, so it restarts, the course's rule for an
unimplemented instruction (§3.1). Annex F.3 does not say what happens with other CSR numbers: restarting
is this repository's reading (Bug 28).

### Lesson

- A default should mean "nothing happens", not "pick something": a default that selects a real register turns every forgotten case into a wrong answer instead of an error.
- Check an operand such as the CSR number once, at decode time, and reject what you do not implement.
- Spec: course annex F.3 (CSR table) and §3.1; RISC-V Privileged ISA, "CSR Listing" (accessing a CSR that does not exist is an illegal instruction).

## Bug 10 - A 32-bit latch hidden in the datapath (RF_value)

### Symptom

Simulation looked fine, but synthesis inferred a 32-bit transparent latch on the value written into the
register file. GHDL refuses to build it: `CPU_PO.vhd:57:12:error: latch infered for net "rf_value" (use --latches)`.
On an FPGA a latch breaks timing analysis and can glitch.

### How found

Synthesize the CPU with GHDL:

```bash
ghdl --synth --std=08 vhd/PKG.vhd vhd/CPU_CND.vhd vhd/CPU_CSR.vhd vhd/CPU_PO.vhd vhd/CPU_PC.vhd vhd/CPU.vhd -e CPU > /dev/null
```

On the old files this stops with the error above (exit 1). On the current files it exits 0, with no
latch.

### Root cause

`vhd/CPU_PO.vhd:223-245`: in the combinational `process(all)`, `RF_value` (declared at line 57) was
assigned only inside `if cmd.RF_we = '1' then`, and the `case cmd.DATA_sel` ended with
`when others => null`. On those paths the signal must keep its old value, and combinational logic can
only remember a value with a latch.

### Fix

`vhd/CPU_PO.vhd`: `RF_value <= w32_zero;` at the top of the process, next to the other default
assignments, so every path assigns it.

### Lesson

- In a combinational process, every signal the process drives must get a value on every path; otherwise synthesis builds a latch to remember the old one.
- The simplest rule: a default for every output at the top of the process.
- Simulation never shows this; only synthesis (or a linter) does, so run `ghdl --synth`.
- Spec: IEEE 1076.6 (VHDL RTL synthesis): a signal not assigned on every path of a combinational process infers a latch.

## Bug 11 - Not a bug: mcause follows irq, as the course asks

### Symptom

With an interrupt pending and enabled in mie but masked (mstatus.MIE = 0), mcause already holds that
interrupt's cause, although no trap happens. RISC-V writes mcause only when a trap is taken, so this
looks like a bug.

### How found

- `bash scripts/run_autotest.sh mcause_mie0`: a timer interrupt is pending and enabled in mie, with
  MIE = 0. No trap may be taken (mtvec points at a failure marker), and mcause must already have bit 31
  set. Revert to the RISC-V idea: in `vhd/CPU_CSR.vhd` replace `if irq = '1' then` by
  `if irq = '1' and mstatus_q(3) = '1' then`: the test FAILS with
  `pout expect : 0x00000001  get : 0x00000000`.
- `bash scripts/run_autotest.sh mcause_window`: makes irq fall right after the trap decision, so it
  catches an mcause written too late or cleared when irq falls. Revert: in the same `if` write
  `mcause_d <= mcause; else mcause_d <= (others => '0');`: the test FAILS with
  `pout expect : 0x00000000  get : 0x00000005` (5 traps read mcause = 0).

### Root cause

The course defines mcause its own way, on purpose. §3.2.2: "Les registres mip et mcause sont mis à jour
par les périphériques : mip à chaque cycle [...] et mcause lorsqu'une interruption est reçue (signal
irq)", and figure 5 has no mcause write signal. The staff run their own tests on this CPU for every tag
in `program/sequence_tag` (annex A.2.2), and one that reads mcause with MIE = 0 expects the course's
behaviour.

### Fix

None in the CPU: `if irq = '1' then mcause_d <= mcause; end if;` in `vhd/CPU_CSR.vhd` is right. Two tests
pin it:

- `mcause_mie0` checks only bit 31, so it also passes with the course kit's IP_CLINT.
- `mcause_window` catches an mcause that is late or cleared. A CPU that writes it in `S_IT`, one cycle
  after `S_Fetch` decides the trap, is too late: the request can fall in exactly that cycle (after a
  store to mtime). On such a CPU, of 10 traps taken over 36 timer settings, 5 handlers read mcause = 0.

### Lesson

- Before "fixing" a behaviour toward the general standard, read how the course defines it: here the course simplifies RISC-V on purpose, and the grader tests the course's version.
- Capture the cause of a decision no later than the cycle that takes it: a level sampled later may already have changed.
- With the course rule, mcause changes inside a handler whenever the highest-priority enabled source that is pending changes: a higher-priority one becomes pending (external over timer), or the handler clears its own source while another enabled one is pending or becomes pending. Read it first thing in the handler.
- Spec: course §3.2.2 and figure 5, §5.4, annex A.2.2; RISC-V Privileged ISA, "Machine Cause Register (mcause)", for the difference.

## Bug 12 - Not a bug: MRET sets MIE to 1, as the course asks

### Symptom

After any `mret`, mstatus.MIE is 1, whatever it was before the trap. RISC-V restores MIE from MPIE (bit
7), so this looks like a bug. With the RISC-V rule instead, after an `mret` from reset mstatus reads 0x80
instead of 0x08, a handler reads 0x80 instead of 0x00, and a program that enters `main` through `mret` to
turn interrupts on never gets one, because MPIE is 0 after reset.

### How found

`bash scripts/run_autotest.sh mret_mie`: after clearing mstatus, an `mret` must give MIE = 1
(x31 = 0x108); inside a timer handler mstatus & 0x88 must read 0x00 (MIE cleared, bit 7 untouched:
x31 = 0x200); after the handler's `mret`, 0x08 again (x31 = 0x308). If `mret` followed the RISC-V rule for
these bits (MIE ← MPIE and MPIE ← 1), step 1 would read 0x180: after the clear, MPIE is 0, so MIE stays 0
and bit 7 becomes 1. The test fails at that first check, and the timer trap of step 2 would never come.
Revert to the RISC-V rule for MIE alone: in `vhd/CPU_CSR.vhd` replace `mstatus_d(3) <= '1';` by
`mstatus_d(3) <= mstatus_q(7);`: the test FAILS with `pout expect : 0x00000108  get : 0x00000100`.

### Root cause

The course asks for it. Annex F.4 defines `mret` as `pc ← mepc ; mstatus3 ← 1`, and footnote 18 says "On
utilisera cette simplification, en vrai la valeur du bit mie prend la valeur d'un bit mpie"; annex C.3
says `MSTATUS_mie_set` writes 1 into bit 3 and `MSTATUS_mie_reset` writes 0. The staff run their tests on
this CPU for the MRET and IT tags, and run this repository's tests on their own CPUs (annex A.2.2): both
must match the course.

### Fix

None in the CPU: `mret` writes 1 into bit 3, trap entry writes 0, and bit 7 is a plain read/write bit.
`mret_mie` pins it. Mutants M70, M71 and M84 inject the RISC-V behaviour (MIE ← MPIE, MPIE ← MIE, MPIE ←
1), and `mret_mie` kills each of them.

### Lesson

- When the course says "On utilisera cette simplification", the simplification is the spec: the staff's reference CPU and their tests follow it.
- In real RISC-V, MIE/MPIE is a one-entry stack (trap entry pushes MIE into MPIE, `mret` pops it back); the course keeps only MIE.
- Spec: course annex F.4 (footnote 18), annex C.3, §5.4, annex A.2.2; RISC-V Privileged ISA, mstatus "Global Interrupt-Enable Stack", for the real thing.

## Bug 13 - FENCE restarted the program

### Symptom

Any `fence` instruction (compilers emit one for `__sync_synchronize()` and C11 fences; drivers put them
around device registers) sent the CPU back to 0x1000, as if it were illegal.

### How found

`bash scripts/run_autotest.sh fence`; `fence_i.s` checks the other side (FENCE.I must still restart).
Revert: in the MISC-MEM branch of `S_Decode` (opcode `0001111`) replace
`if status.IR(14 downto 12) = "000" then` by `if false then`: `fence` FAILS with
`pout expect : 0x00002000  get : 0x00001000` (the program restarted).

### Root cause

`vhd/CPU_PC.vhd:302-303`: the MISC-MEM opcode 0001111 was missing from the `S_Decode` chain, so it fell
through to the final `else state_d <= S_Error`. **This was correct for the course**: annex F lists no
FENCE, and §3.1 says an unimplemented instruction restarts at 0x1000. It was a gap only with respect to
RV32I, which includes FENCE.

### Fix

`S_Decode` in `vhd/CPU_PC.vhd`: MISC-MEM with funct3 = 000 does PC + 4 and goes to `S_Pre_Fetch`,
whatever pred, succ, fm, rs1 and rd hold. Any other funct3 (FENCE.I is 001, extension Zifencei) still
goes to `S_Error`. **Here the project follows RISC-V**: the course does not ask for FENCE, and RV32I
includes it.

### Lesson

- FENCE only orders memory accesses. A CPU that does one access at a time, in program order, with no cache, has nothing to reorder, so PC + 4 is a correct FENCE here.
- Decode it on opcode + funct3 only: RISC-V reserves the other fields and says to ignore them.
- Spec: RISC-V Unprivileged ISA, "Memory Ordering Instructions" (FENCE) and the "Zifencei" chapter; course §3.1 and annex F.

## Bug 14 - mcause held a one-hot bit instead of the cause code

### Symptom

In a trap handler, `csrr mcause` returned 0x80000800 for a button (external) interrupt and 0x80000080 for
the timer. Software that tests `mcause == 0x8000000B` (external) or `0x80000007` (timer), or uses the low
bits as an index into a table of handlers, never matched.

### How found

`bash scripts/run_autotest.sh mcause_ext` and `mcause_timer`, and
`bash scripts/run_unit_tests.sh tb_IP_CLINT` (check 2). Revert: in `vhd/IP_CLINT.vhd` replace
`mcause <= MCAUSE_MEI;` by `mcause <= x"8000_0800";`: `mcause_ext` FAILS with
`pout expect : 0x8000000B  get : 0x80000800`.

### Root cause

`vhd/IP_CLINT.vhd:167-173`: `mcause(11) <= '1'; mcause(31) <= '1';` and `mcause(7) <= '1'; ...`. The code
copied the position of the mip bit (bit 11 or bit 7) into mcause, as a one-hot mask, instead of writing
the number 11 or 7.

### Fix

`vhd/IP_CLINT.vhd` defines the constants `MCAUSE_MEI` (`x"8000_000B"`) and `MCAUSE_MTI` (`x"8000_0007"`),
and selects one of them, external before timer (the RISC-V priority order). IP_CLINT is on the course's
"à ne pas modifier" list (annex C.1): the change is deliberate, for software on the board. The kit's
IP_CLINT still gives the one-hot values (Bug 28).

### Lesson

- mip and mie are bit masks: one bit per interrupt. mcause is a number: bit 31 says "it was an interrupt" and the low bits say which one.
- "Bit 11" and "code 11" are the same number used in two different ways:
- `mip = 0x00000800 (bit 11)   mcause = 0x8000000B (code 11)`
- When a register answers "which one?", look up its encoding table in the spec.
- Spec: course §5.4 (mcause: bit 31 = interrupt, the rest = cause); RISC-V Privileged ISA, mcause table (7 = machine timer, 11 = machine external).

## Bug 15 - mtimecmp had no reset, so a timer interrupt was pending from boot

### Symptom

As soon as software set MTIE and MIE, a timer interrupt fired, before it had programmed mtimecmp. In
GHDL, mip read 0x80 right after reset. On the FPGA, flip-flops power up at 0, so mtime >= mtimecmp = 0
and MTIP is 1 at once.

### How found

`bash scripts/run_autotest.sh timer_boot` and `bash scripts/run_unit_tests.sh tb_IP_CLINT` (check 1).
Revert: in `vhd/IP_CLINT.vhd` replace `mtimecmp_q  <= ( others => '1' );` by `null;`: `timer_boot`
FAILS with `pout expect : 0x00000000  get : 0x00000080`, and `tb_IP_CLINT` fails.

### Root cause

`vhd/IP_CLINT.vhd:89-92`: the reset branch resets `mtime_q`, `mtip_q` and `tmp_datao_q` but not
`mtimecmp_q`, which is only loaded at line 95. Its value after reset is undefined: `U` in simulation
(the compare then sets MTIP) and 0 on the board.

### Fix

`vhd/IP_CLINT.vhd`: `mtimecmp_q <= (others => '1')` in the reset branch, meaning "never": mtime starts at
0 and cannot reach it.

### Lesson

- Every register whose value matters belongs in the reset branch; a compare register resets to "never".
- An unreset register is `U` in simulation and 0 (or anything) on the board, so simulation and hardware can disagree.
- Spec: RISC-V Privileged ISA, "Machine Timer Registers (mtime and mtimecmp)": MTIP = (mtime >= mtimecmp); course §5.2 (CLINT).

## Bug 16 - Writing the PLIC claim register also acknowledged, so presses were lost

### Symptom

If a button was pressed while the handler of the previous press was still running, the second press was
silently lost: no second interrupt ever came.

### How found

`bash scripts/run_autotest.sh plic_lost` (a press arrives during the handler) and
`bash scripts/run_unit_tests.sh tb_IP_PLIC` (check B: a complete write must not acknowledge;
`plic_claim.s` checks the same through the CPU). Revert: in `vhd/IP_PLIC.vhd` replace
`if we = '0' then` by `if true then`: `plic_lost` FAILS with
`pout expect : 0x00000002  get : 0x600D0000`, and `tb_IP_PLIC` fails.

### Root cause

`vhd/IP_PLIC.vhd:126-155`, the case for address `x"0C20_0004"`: the claim side effects (clear the
pending bit and reload the claim register, lines 136-155) ran whenever `ce = '1'`, for a read OR a
write. Lines 129-131 handled the write, but line 136 overwrote it. So the usual handler,
`lw claim ... sw complete`, acknowledged twice, and the store cleared the pending bit of a press that
had arrived during the handler.

### Fix

`vhd/IP_PLIC.vhd`: the claim side effects happen only under `if we = '0'` (a read). A write to
0x0C20_0004 is accepted and ignored: this PLIC has no "in service" state to release. The CPU keeps
`ce = '1'` for exactly one cycle per load (state `S_lecture_Mem`), so each read claims once.

### Lesson

- A register with side effects must decode the direction, not only the address: `ce = '1'` means "the bus is talking to me", not "someone is reading me".
- Claim (a read) and complete (a write) share an address but are two different operations.
- Test with an event that arrives during the handler: that is where lost interrupts hide.
- Spec: course §5.2 (memory map: the claim register "doit être lu pour acquitter"); RISC-V PLIC spec, claim = read, completion = write.

## Bug 17 - PLIC claim and pending bits could disagree, and a long pulse gave several interrupts

### Symptom

With interrupts on, the CPU could get stuck re-entering the external-interrupt trap: meip = 1 (pending
AND enabled) but the claim register read 0, so the handler acknowledged nothing and `mret` went straight
back into the trap until the next press. Separately, the gateway was level-sensitive: a claim during a
long pulse was undone at once, so one 15-cycle pulse could be claimed twice (55 claims for 40 presses).

### How found

`bash scripts/run_autotest.sh plic_desync` makes a claim read land on every cycle of the press pulse (a
branch-free 37-cycle poll loop, presses 101 cycles apart; 101 is prime), and
`bash scripts/run_unit_tests.sh tb_IP_PLIC` (checks C and D). Revert the gateway: in `vhd/IP_PLIC.vhd`
replace `if push = '1' and push_q = '0' then` by `if push = '1' then`: `tb_IP_PLIC` fails.

### Root cause

- `vhd/IP_PLIC.vhd:33`: the claimed ID was kept in its own register (`PLIC_claim`), next to the pending
  bits. At lines 136-153 and 162-175, a claim read set it to 0, while a press in the same cycle set
  pending again but re-armed the claim only `if PLIC_claim_q = 0`, which is false in that cycle (it
  still holds the ID being read). Result: pending = 1, claim = 0. meip (lines 178-182) came from
  pending AND enable, so nothing noticed.
- Line 162, `if push = '1'`, is level-sensitive, so a claim during a long pulse was immediately undone.

### Fix

- `vhd/IP_PLIC.vhd`: `claim_id` is computed from pending AND enable (ID 1 = UART first, then ID 2 = push
  buttons), and `meip <= '1' when claim_id /= 0`. They can never disagree, and a disabled source is never
  claimable.
- Edge-triggered gateways (`uart_q`, `push_q`). A rising edge sets the pending bit; this code comes after
  the claim, so an edge in the claim cycle wins.

### Lesson

- Never store the same fact in two registers updated under different conditions: in some corner-case cycle they will drift apart. Derive one from the other.
- An interrupt line whose pulse length you do not control must become exactly one event at the gateway (edge detect).
- Spec: RISC-V PLIC spec (a gateway turns each request into one pending bit; claim returns the highest-priority pending AND enabled source, or 0); course §5.2 and §5.4.

## Bug 18 - Push buttons and switches were used raw

### Symptom

On the board, one press could count as several: contacts bounce for a few milliseconds, which is
hundreds of thousands of cycles at 100 MHz. A pin that changes close to a clock edge can also leave a
flip-flop metastable, so different parts of the logic see different values in the same cycle. In a
PROC-level simulation with 2 bouncing presses and a 12-cycle glitch, the old design fired the PLIC push
line 7 times, and IP_PIN showed every bounce.

### How found

`bash scripts/run_unit_tests.sh tb_sync_debounce` (a glitch shorter than the debounce gives no edge; a
bouncing press or release gives exactly one; the synchronizer alone has a latency of exactly 2 edges) and
`bash scripts/run_unit_tests.sh tb_PROC_wiring` (the real PROC: glitches give no PLIC pulse, a bouncing
press gives exactly one, each of the 3 buttons reaches the PLIC, IP_PIN, IP_LED and the PLIC see changes
only on clock edges, and a button held across a reset reads 0 until a full debounce time after it).
Revert: in `vhd/PROC.vhd` replace `DEBOUNCE_CYCLES => DEBOUNCE_CYCLES` by `DEBOUNCE_CYCLES => 0`:
`tb_PROC_wiring` fails.

### Root cause

`vhd/PROC.vhd:382-385`: `push_tmp <= ... push ... switch`, `push_or <= push(0) or push(1) or push(2)`,
`pppp <= push_or and not previous_push_or`. The pins went straight into IP_PIN, into the PLIC interrupt
line and (line 358) into the LED nibble select, with no flip-flop and no debounce. `previous_push_or`
came from the IP_PIN register (line 384), mixing a raw signal with a registered one.

### Fix

- New `vhd/sync_debounce.vhd`: a 2-flip-flop synchronizer (with `ASYNC_REG`), then, if
  `DEBOUNCE_CYCLES > 0`, a per-bit counter: an output bit changes only after its input has held the new
  level for `DEBOUNCE_CYCLES` cycles in a row.
- `vhd/PROC.vhd`: generic `DEBOUNCE_CYCLES` = 1_000_000 cycles = 10 ms at 100 MHz on the board, 16 cycles
  in simulation (`val_simu` in `PKG.vhd`).
- `C_PUSH_SYNC` (3 buttons, debounced) and `C_SWITCH_SYNC` (4 switches, synchronizer only). IP_LED,
  IP_PIN and the PLIC line (with a real `previous_push_or` flip-flop) all use the clean signals.

### Lesson

- A button has two separate problems: it is asynchronous (timing) and it bounces (mechanics). Two flip-flops fix the first; a debounce counter fixes the second.
- Synchronize once, then give the same clean copy to every user, so all the logic agrees.
- Spec: course §5.4 ("tout signal provenant de l'extérieur doit être resynchronisé par une bascule D"); AMD UG901, `ASYNC_REG`.

## Bug 19 - Resets released asynchronously, and the AXI side never reset

### Symptom

- `rst <= reset or not dcm_lock` was used directly as the synchronous reset of the CPU and the
  peripherals. Its release (button let go, or MMCM lock) can happen at any time relative to clk_proc, so
  some flip-flops can leave reset one cycle before others, and a state machine can start out of step
  with its datapath.
- PS_Link's `axi_rst` was tied to `'0'`: the SmartConnects, PROC_AXI and HDMI_AXI (which invert it into
  their aresetn) were never reset, even at power-up.

### How found

By reading `vhd/PROC.vhd` and `config/ps_link.tcl` (`axi_rst` feeds PROC_AXI's rst and, through an
inverter, every aresetn of the block design). Three unit benches guard the result:

- `bash scripts/run_unit_tests.sh tb_PROC_wiring`: the real PROC, with its own clk_proc (10 ns, edges at
  x.5 ns) beside an 8 ns board clock, so a spied block or a synchronizer on the wrong clock shows at
  once. It checks that the CPU, the bus, IP_PIN, IP_LED, the PLIC and the CLINT share one rst, released
  on the 16th clk_proc edge; that rst_axi (PS_Link, HDMI) follows only the MMCM lock; that axi_clk is
  clk_proc; that PROC's MMCM is fed by the board clock and PS_Link's `hdmi_pixel_clk` is the HDMI pixel
  clock; and that a button held across a reset reads 0 during it. It cannot see a wrong clock on the
  program RAM; its header lists what else it does not check.
- `bash scripts/run_unit_tests.sh tb_hdmi_axi_rst`: the real HDMI_simple and HDMI_AXI. It checks that
  the frames after power-up, a button press and a loss of lock (pixel clock stopped, as on the board)
  are aligned. `tb_hdmi_axi_rst_neg` runs it with the rejected policy (the button also resets the AXI
  side) and passes only if the bench's own misalignment check catches the shifted picture.
- `bash scripts/run_unit_tests.sh tb_reset_sync`: the synchronizer itself (asserted at once with no
  clock, released after exactly STAGES edges, on a rising edge).

Revert: in `vhd/PROC.vhd` replace `rst_axi_async <= not dcm_lock;` by
`rst_axi_async <= reset or not dcm_lock;`: `tb_PROC_wiring` fails.

### Root cause

- `vhd/PROC.vhd:250`: `rst <= reset or not dcm_lock;`, an asynchronous signal used as a synchronous reset
  everywhere.
- `vhd/PROC.vhd:454`: `axi_rst => '0',` and `vhd/PROC.vhd:476`: HDMI_simple's `rst => '0'`.

### Fix

- New `vhd/reset_sync.vhd`: a chain of `STAGES` (16) flip-flops, all preset at once by `rst_in`; a `'0'`
  shifts in on each rising edge, so `rst_out` is released on a clock edge, 16 edges later.
- `vhd/PROC.vhd`: `rst` = button or MMCM not locked, through `C_RST_SYNC`. It drives the CPU and the
  peripherals.
- `rst_axi` = MMCM not locked only (power-up or clock loss), through its own `C_RST_AXI_SYNC`. It drives
  PS_Link's `axi_rst` and HDMI_simple's `rst`, so the raster can only start after the DDR reader is out
  of reset, and both start from the top of a frame (HDMI_PC also waits for `reset_mem_ack`, an empty
  FIFO). The button must not reset the AXI side: the DDR reader would restart at the top of the frame
  while the raster runs on, and the picture would stay rolled for good (by about 271 lines and 961 pixels
  for a press during line 300, by another offset at line 600). It would also reset the SmartConnects
  while the PS side can still have reads in flight.
- `vhd/PROC.vhd` instantiates `reset_sync` and Bug 18's `sync_debounce` as `entity work.<name>`, so both
  must be compiled before it, in every file list that builds PROC: `config/PROC.prj` (synthesis),
  `config/tb_PROC_beh.prj` (the course's Vivado simulation), `scripts/run_sim.sh` (the GHDL video
  simulation) and the `-- deps:` line of `vhd/bench/unit/tb_PROC_wiring.vhd`, today the only unit bench
  that uses PROC (a new one needs the same).

### Lesson

- Assert a reset at once, but release it on a clock edge, through at least 2 flip-flops (16 here: AMD asks for at least 16 aclk cycles on AXI IP).
- Do not ask "is every block reset?" but "do the blocks that must agree restart together?": two ends of a stream aligned only by counting pixels must restart together, or not at all.
- Never reset one side of an AXI link while the other side can still have transactions in flight.
- Spec: course §5.4 (external signals through flip-flops); AMD PG247 (SmartConnect), "Resets"; AMD UG949, reset synchronizers.

## Bug 20 - AXI VALID dropped before the handshake

### Symptom

Pixels the game writes to the DDR framebuffer could be lost, written with another store's data, or
written again and again. Against an AXI slave that is sometimes not ready, 60 CPU stores gave up to 241
AXI writes; 54 of 60 words were wrong when READY came only 90% of the time, and 59 of 60 were never
written during a long stall. The problem shows only when the bus is not instantly ready, so a quick
board test can look fine.

### How found

`bash scripts/run_unit_tests.sh tb_procaxi_rand`: a randomized bench with an AXI slave model
(`vhd/bench/unit/axi_wr_slave_model.vhd`) that raises READY at random, delays responses at random, checks
the AXI rules and compares the stream of writes with the stream of stores. The old PROC_AXI failed all 9
scenarios (to repeat that, give it a `busy` output stuck at '0' and guard line 424 of its master, where
`to_unsigned` gets -1 when the burst length is 1). Revert: in `vhd/axi/PROC_AXI.vhd` replace
`if m_axi_awready = '1' then` by `if true then` (AWVALID dropped one cycle after it rose, ready or not):
the bench fails.

Two more guards: `tb_procaxi_rand` also fails if an error response never sets `bresp_error`, and the
PROC-level video simulation (`make compile_invaders_sim`, then `bash scripts/run_sim.sh`) stops with a
failure if a store reaches PS_Link while `ddr_busy = '1'`. Its PS_Link model raises `ddr_busy` for 20
cycles every 64 stores: a 5 ms run gives 164 busy windows, 164 stores held and none lost.

### Root cause

- `vhd/axi/PROC_AXI.vhd:226`: `m_axi_init_axi_txn <= we`, so every store restarted the unmodified Xilinx
  example master in `vhd/axi/PROC_AXI_Master.vhd` (deleted since).
- That restart (`init_txn_pulse`) cleared AWVALID and WVALID (`PROC_AXI_Master.vhd:332-333` and
  `:394-395`) even when the slave had not taken the write yet. AXI forbids this: once VALID is high it
  must stay high, with the same address and data, until READY. The interrupted write was lost or mixed
  with the next store. The same restart also cleared WLAST (`:417`) and BREADY (`:478-479`) in the
  middle of a burst. A READY may legally drop, so that part is not a VALID-rule violation by itself,
  but it belongs to the same broken restart.
- The example master also repeats its one-word write (same address, same data) up to 1024 times
  (`C_MASTER_LENGTH = 12`, line 187), until the next store restarts it.
- The CPU had no wait input, so nothing could slow it down when the bus was slower than the CPU.

### Fix

`vhd/axi/PROC_AXI.vhd` is now a small write master: one AXI write per store (1 beat, 4 bytes, INCR,
WLAST = 1).

- A store is taken when `we = '1'` and `busy = '0'`, goes into an input register, then a 16-entry FIFO.
  `busy` is 1 when the FIFO and the input register hold 16 stores.
- The output stage raises AWVALID and WVALID together and drops each one only on its own READY; the
  address and data change only when the next write is loaded.
- BREADY is always 1, at most 8 writes are in flight, and a BRESP other than OKAY sets the sticky flag
  `bresp_error`, which the simulation checks.
- The CPU waits: `vhd/CPU_PC.vhd` stays in `S_ecriture_Mem` while `mem_busy = '1'`, and `vhd/PROC.vhd`
  sets `mem_busy` from the block design's `ddr_busy` for DDR addresses only.
- `mem_busy` is an input added to the CPU (`vhd/CPU.vhd`), whose interface the course says must not
  change (annex A.2: "l'interface du composant CPU ne doit pas être modifiée"). It defaults to `'0'` in
  the entity and in the CPU component of `vhd/PKG.vhd`. The course's own `tb_autotest.vhd` instantiates
  the CPU through that component and leaves `mem_busy` out of its port map, so the component's default
  keeps it compiling and passing. The entity's default covers a direct `entity work.CPU` instantiation,
  and a component without the port, like the kit's `PKG.vhd`.
- Known limitation: the store size does not reach PROC_AXI, so WSTRB is always 1111 and `sb`/`sh` to
  the framebuffer write the whole word. The game only uses word stores.

Still open, on the read side: the HDMI reader, `vhd/hdmi/HDMI_AXI_Master.vhd` (the course's, unchanged),
restarts the same way. On a restart (`master_start_read`) it drops ARVALID whether or not ARREADY came,
and a read burst already accepted still delivers its data, into the next frame. Only a loss of lock of
the HDMI MMCM alone does that, and the picture then stays shifted by 256 pixels. A fix would let the
reader finish its outstanding bursts before it restarts.

### Lesson

- On AXI, VALID is a promise: once it is high, keep it high, with the same address and data, until READY.
- The AW and W channels are independent and each write gets exactly one B response: never restart a bus master in the middle of a transfer.
- If the bus can be slower than the CPU, add a FIFO and a busy signal so the CPU waits; test the master against a slave that says "not ready" at random.
- An input port added to an entity that others instantiate needs a default value, in the entity and in every component declaration of it, or the instantiations that leave it out stop compiling: `mem_busy : in std_logic := '0';`.
- Spec: ARM IHI0022 (AMBA AXI), §A3.2.1 "Handshake process", §A3.3.1 "Dependencies between channel handshake signals", §A3.1.2 "Reset".

## Bug 21 - The picture was shifted 2 pixels to the right

### Symptom

Every line started with 2 wrong pixels: black on the first line after reset, and leftovers of the
previous line after that. The whole picture sat 2 pixels to the right, and the last 2 pixels of each
line were never shown in their place.

### How found

`bash scripts/run_unit_tests.sh tb_hdmi_align` runs the real HDMI_AXI and HDMI_simple with a
cycle-accurate model of the standard FIFO, holding a framebuffer where each colour encodes (x, y). It
TMDS-decodes every video character and compares it with the expected pixel. Old code: columns 0 and 1 of
line 0 were black and column k showed pixel k-2 (922,888 errors). Reverting only one of the two halves of
the fix still leaves a 1-pixel shift. Revert: in the `ack` test of `vhd/hdmi/HDMI_PO.vhd` replace
`data_type_d` by `data_type_q`: the bench fails. Its check 4 also resets the HDMI side in the middle of a
line while the FIFO holds data, which tests the `reset_mem` term of HDMI_AXI's pixel reset.

### Root cause

Two 1-cycle slips add up:

1. `vhd/hdmi/HDMI_AXI.vhd:321` and `:338-339`: the FIFO is a *standard* FIFO (`config/ps_link.tcl:313`,
   `Performance_Options {Standard_FIFO}`): its dout shows a word only the cycle after rd_en. The code
   read the next word when the even pixel was taken and meanwhile showed half of the old word, so a stale
   pixel came out first. `valid <= not fifo_empty` also said "ready" before the word was in dout.
2. `vhd/hdmi/HDMI_PO.vhd:222-225`: the pixel was requested (ack) when `data_type_q = DATA_VIDEO`. But
   r/g/b go through the `video_q` register and are encoded one cycle after they are sampled, so the first
   character of each line showed whatever was on r/g/b one cycle before the first ack.

### Fix

- `vhd/hdmi/HDMI_AXI.vhd` reads one word ahead: `word_ok` means "dout holds a word whose 2 pixels are not
  both shown yet". It reads a new word when none is held, or in the cycle the odd pixel is taken. The
  even pixel is now the low half, bits 31..0, the first one in memory (AXI is little-endian; the old code
  showed bits 63..32 first). `valid <= word_ok`, and there are no reads during reset (`pix_rst`, which is
  `reset_mem` alone since Bug 27).
- `vhd/hdmi/HDMI_PO.vhd` raises ack from `data_type_d`, one cycle before `data_type_q = DATA_VIDEO`,
  gated by valid and reset.

### Lesson

- A standard FIFO is not "show-ahead": dout is valid one cycle after rd_en (first-word-fall-through mode is the one that shows the data early).
- If the consumer needs the data before it acknowledges, add a prefetch flag (`word_ok`).
- In a pipeline, raise the request one stage before the register the data goes through.
- Spec: AMD PG057 (FIFO Generator), standard read operation vs first-word fall-through; HDMI 1.4b §5.2.2 (video data period).

## Bug 22 - The 8th preamble character had the wrong CTL

### Symptom

Before every video line and every data island, the last (8th) preamble character carried CTL = 0000
instead of 0001 (video) or 0101 (data island). HDMI needs 8 identical preamble characters, so a strict
receiver can miss the start of a video period or of a data island.

### How found

`bash scripts/run_unit_tests.sh tb_hdmi_stream`: its sink model counts the run of identical control
characters just before each guard band. Old code: all 721 video preambles and both data-island preambles
failed (PREAMBLE = 723). Revert: where `vhd/hdmi/HDMI_PO.vhd` fills `control(1)` and `control(2)`,
replace `ctl_q` by `cmd.ctl`: the bench fails.

### Root cause

`vhd/hdmi/HDMI_PO.vhd:219-220`: the output mux is selected by `data_type_q`, which is registered (one
cycle late), but the CTL bits came from `cmd.ctl`, which is not. In the cycle after the last preamble
character, `data_type_q` still says `DATA_CONTROL` while HDMI_PC is already in the guard state with
ctl = 0000: 7 good characters, then 1 with CTL = 0000.

### Fix

`vhd/hdmi/HDMI_PO.vhd` registers `ctl_q <= cmd.ctl` on the same edge as `data_type_q`, and the output mux
uses `ctl_q`. Still open: hsync and vsync are not registered either, so they lead the data by one
character (porches of 109/221 characters instead of 110/220). Both VSYNC edges also come 110 characters
before the HSYNC leading edge, where CEA-861 puts them at that edge. See the TODO in
`vhd/bench/unit/tb_hdmi_stream.vhd`, which checks today's timing.

### Lesson

- Everything that describes the same output character must go through the same number of flip-flops.
- If one field of a command is registered, register the others too.
- Spec: HDMI 1.4b §5.2.1.1 "Preamble" (8 identical control characters: CTL0..3 = 1,0,0,0 before video, 1,0,1,0 before a data island).

## Bug 23 - The AVI InfoFrame was unreadable

### Symptom

The receiver read the header as `8B 06 01 C1` instead of `82 02 0D` + ECC. Every BCH check failed and the
bytes did not sum to 0, so the AVI InfoFrame (colour space, aspect ratio, VIC) was thrown away and the
TV had to guess the format.

### How found

`bash scripts/run_unit_tests.sh tb_hdmi_stream` rebuilds the packet from its 32 TERC4 characters,
recomputes the checksum and divides every codeword by g(x) = x^8 + x^7 + x^6 + 1, independently of the
encoder. Old code: INFOFRAME = 46 errors. Revert: in `vhd/hdmi/HDMI_PO.vhd` write
`AVI_HEADER <= AVI_HB(0) & AVI_HB(1) & AVI_HB(2) & AVI_HB(3);`: the bench fails.

### Root cause

Three mistakes in `vhd/hdmi/HDMI_PO.vhd`:

1. Line 181: `AVI_HEADER <= AVI_HB(0) & AVI_HB(1) & AVI_HB(2) & AVI_HB(3)` puts HB0 in bits 31..24, but
   bit k goes out on character k, so the ECC byte went out first and HB0 last.
2. Line 133: `step <= countdown_max_q - countdown_q` follows HDMI_PC's current state, while the output
   follows `data_type_q`, one cycle later, so the characters went out as 1, 2, ..., 31, 0.
3. Hard-coded check bytes, none valid for the bytes actually sent: line 170 PB0 (checksum) = 0x42,
   should be 0x2C; line 167 header ECC = 0x17, should be 0xE4; lines 173 and 175 subpacket 0/1 ECC =
   0x35 / 0xE3, should be 0xBF / 0x17.

### Fix

- `vhd/hdmi/HDMI_PO.vhd` computes the check bytes from the real AVI fields, with the functions `bch_ecc`
  and `avi_checksum`, and registers them.
- The header goes out in order: `AVI_HB(3) & AVI_HB(2) & AVI_HB(1) & AVI_HB(0)` (HB0 first).
- A character counter `avi_char_q` follows `data_type_q` and drives `step`.
- `vhd/hdmi/HDMI_pkg.vhd`: the record no longer claims bar data. `B = "11"` told the TV to use four bar
  positions (30, 751, 370, 1651) that mean nothing for this picture; now `B = "00"` and the bars are 0.
  The check bytes follow by themselves, since they are computed (PB0 0x33, subpacket 0 ECC 0x6F);
  `tb_hdmi_stream` checks the new bytes against an independent Python model.

### Lesson

- In `a & b & c & d`, `a` lands in the most significant bits: build the vector so that bit k is what goes out k-th.
- Never hard-code a checksum: compute it with a function (free in hardware when the data is constant).
- BCH ECC sent LSB first is a CRC-8 shift register: `fb := ecc(0) xor bit; ecc := '0' & ecc(7 downto 1); if fb = '1' then ecc := ecc xor "10000011"; end if;`
- Spec: HDMI 1.4b §5.2.3.4-5.2.3.5 (packet construction, BCH ECC with G(x) = 1 + x^6 + x^7 + x^8) and §5.3.5 (checksum: HB0 + HB1 + HB2 + PB0..PBn = 0 mod 256); CEA-861-D §6.4 (AVI InfoFrame).

## Bug 24 - The HDMI reset was released asynchronously

### Symptom

After a reset, or when the HDMI clock generator locked, the output could stay without a picture. If
the release landed just before a pixel_clk edge, HDMI_PC could leave reset one cycle before HDMI_PO.
The first countdown load was then lost and no video came out for about 2^32 cycles, about 58 s at
74.25 MHz. The OSERDESE2 serializers could also leave reset on different edges. It happens at random,
and plain RTL simulation cannot show it.

### How found

`bash scripts/run_unit_tests.sh tb_hdmi_reset` releases rst at 6 phases of pixel_clk, two of them less
than 0.5 ns before an edge, with a small wrapper around HDMI_PO that models a flip-flop missing a release
that close to the edge. It checks that assertion is immediate, that the release happens on a pixel_clk
edge at least 2 edges after rst, and that video starts within one frame. Old code: 14 errors. Revert: in
`vhd/hdmi/HDMI_simple.vhd` replace `rst_controller <= rst_sync;` by `rst_controller <= rst_async;`: the
bench fails.

### Root cause

`vhd/hdmi/HDMI_simple.vhd:57`: `rst_controller <= rst or (not dcm_lock)`. Both inputs are asynchronous to
pixel_clk, but this net is a synchronous reset for HDMI_PC, HDMI_PO and the TMDS encoders, and it drives
the OSERDESE2 reset. HDMI_PC moves to its next state only when `status.countdown = 1`
(`vhd/hdmi/HDMI_PC.vhd:49`); if HDMI_PO is still in reset on the edge where HDMI_PC asks it to load the
countdown, the countdown runs 0, -1, -2, ... and comes back to 1 only after 2^32 cycles.

### Fix

`vhd/hdmi/HDMI_simple.vhd` adds a 2-flip-flop reset synchronizer in the pixel_clk domain: asynchronous
assert, synchronous release, `ASYNC_REG`, initial value 1. `rst_controller <= rst_sync` now drives
HDMI_Controller (HDMI_PC, HDMI_PO, encoders, OSERDESE2) and, through it, reset_mem. Since Bug 19, its
`rst` input is `rst_axi` (power-up and clock loss only).

Bug 27 adds the timing exceptions for this synchronizer and for the other reset crossings.

### Lesson

- Assert a reset whenever you like, but release it synchronously, in the clock domain that uses it.
- Pass any asynchronous source (button, MMCM lock, another clock domain) through at least 2 flip-flops of the destination clock:
- `if arst = '1' then r <= "11"; elsif rising_edge(clk) then r <= r(0) & '0'; end if;  rst <= r(1);`
- Spec: AMD UG471 (7 Series SelectIO), OSERDESE2 reset released synchronously to CLKDIV; AMD UG949, reset synchronizers; AMD UG901, `ASYNC_REG`.

## Bug 25 - Game over kept the old game's counters

### Symptom

After a game over, the new game could show the WIN screen while aliens were still alive. Example: shoot
one alien, lose, and in the next game the WIN screen comes after only 4 hits, with one alien still on
screen.

### How found

`bash scripts/invaders_host/run.sh` builds `program/invaders/invaders.c` for the host (no RISC-V tools,
GHDL or board needed), with the hardware registers replaced by plain variables and the fire button held,
and plays 200,000 loop iterations in about 2 seconds. It exits 1 if a WIN screen appears while aliens are
still alive. Current code: 8,333 game overs, 0 wins, exit 0. Old code:
`git show 7f5f6ea:program/invaders/invaders.c > /tmp/invaders_old.c`, then
`bash scripts/invaders_host/run.sh /tmp/invaders_old.c`: 8,333 game overs and 2,777 wins, every one with
aliens still alive, exit 1. Revert: in the game-over branch replace `goto init;` by `initialize();`:
1,398 WIN screens with 4 aliens still alive, exit 1.

### Root cause

`program/invaders/invaders.c:207`: the game-over branch called `initialize()`. That resets the objects
(positions, alive flags) but not `main`'s local variables `n_aliens`, `alien_state` and `edge_reached`,
which are set only under the `init:` label (lines 142-149). After one hit and a game over, `n_aliens`
stayed 4 while 5 aliens came back, so the win test (`n_aliens == 0`) fired after only 4 hits.

### Fix

`program/invaders/invaders.c`: game over now does `goto init`, like the win path already did, so every
counter restarts.

### Lesson

- "Restart" must reset all the state, not only the part you see: keep the reset of each piece of state in one place and always go through it. Bug 15 is the same mistake in hardware.

## Bug 26 - Alien 6 started off screen in the simulation layout

### Symptom

In the GHDL video simulation (320x240), on the first frame, alien 6 was drawn whole at the left edge, one
pixel row too low: its cell x = 10 is past the last column (MAX_X = 9), so its pixels wrapped onto the
next line. From its first move on, the clamp put it at x = 9.

### How found

Run the video simulation and look at the first frame:

```bash
make compile_invaders_sim
bash scripts/run_sim.sh
python3 scripts/render_frames.py
```

Decoding `sim/vram_writes.txt` showed, on the old code, alien 6's first drawing at rows 97-128 and
columns 0-27 (it ran past column 319); on the current code at rows 96-127, columns 192-219 (cell 6).
Quicker, without GHDL: the first line of `bash scripts/invaders_host/run.sh` (Bug 25) is the starting
layout, `alien6 x=6 y=3` today and `alien6 x=10 y=3` on the old code.

### Root cause

`program/invaders/invaders.c:362`: in the 240-line layout, the second line of aliens used
`object[i].x = 2 + (i - 4) * 4`, which gives x = 6 for alien 5 and x = 10 for alien 6, while the screen
has 10 columns (`MAX_X 9`, line 166). The 720p layout used on the board was not affected.

### Fix

`program/invaders/invaders.c`: `object[i].x = 2 + (i - 5) * 4`, so the second line is at x = 2 and 6,
centred under the first line (x = 1, 4, 7), as in the 720p layout.

### Lesson

- Check that initial positions satisfy the same limits the game logic enforces later (here 0 <= x <= MAX_X).
- A clamp that runs only when the object moves does not fix its first frame.

## Bug 27 - Reset crossings between the AXI and pixel clocks had no synchronizer and no timing exception

### Symptom

Nothing shows in simulation. In Vivado, the timing report would show failing paths between clk_proc
(100 MHz, also the AXI clock) and the HDMI pixel clock (74.256 MHz): both come from MMCMs fed by the board
clock, so Vivado times every path between them as if the clocks were synchronous, and the tightest
launch-to-capture gap is about 20 ps (computed from the clock ratio, 499/672; Vivado was not run). One
of the crossings also had a single flip-flop, so a metastable value could reach the DDR reader.

### How found

By listing every signal that crosses between the two clocks: RTL simulation has no metastability, so no
test can show a missing synchronizer. Three crossings, all live since Bug 19's `rst_axi` drives
HDMI_simple and PS_Link's `axi_rst`:

1. `rst_axi` (a clk_proc flip-flop) reaches the asynchronous preset of HDMI_simple's reset synchronizer,
   which Vivado times as a recovery check against the pixel clock;
2. `rst_axi`, inverted in the block design into `s00_axi_aresetn`, reset HDMI_AXI's pixel-side logic
   (`pix_rst`) with no synchronizer;
3. `reset_mem` (pixel clock) was sampled by one flip-flop on the AXI clock (`master_start_read`).

After the next Vivado build, `report_clock_interaction` and `report_cdc` must agree (`docs/board.md`).

### Root cause

`vhd/hdmi/HDMI_AXI.vhd:326` reset a pixel-clock process with `s00_axi_aresetn`, an AXI-clock signal;
`vhd/hdmi/HDMI_AXI_Slave.vhd:242` used `reset_mem` straight from the pixel clock; and
`config/PROC_xc7z010clg400-1.xdc:10` was the only timing constraint (one `create_clock`, no exception).
Crossings 1 and 2 came with Bug 19: in the old design `axi_rst` and HDMI_simple's `rst` were tied to
'0'. Crossing 3 was older: `reset_mem` came straight from the HDMI MMCM's lock output and the debug
buttons, with no clock at all, and a single flip-flop sampled it.

### Fix

- `vhd/hdmi/HDMI_AXI.vhd`: `pix_rst <= reset_mem`, the FIFO's own reset, on the pixel clock.
  `s00_axi_aresetn` is never low on its own anyway: PROC drives it and HDMI_simple's reset from the same
  `rst_axi`.
- `vhd/hdmi/HDMI_AXI_Slave.vhd`: two flip-flops (ASYNC_REG) on the AXI clock before `reset_mem` is used.
  The reader restarts 2 cycles later, which is harmless.
- `config/PROC_xc7z010clg400-1.xdc`: false paths to the two presets of HDMI_simple's reset synchronizer
  and to the first flip-flop of the new one. There is no blanket `set_clock_groups`: it would also
  override the FIFO generator's own constraints.

### Lesson

- Every signal that crosses clocks needs a synchronizer (2 flip-flops, ASYNC_REG) or a safe structure (an asynchronous FIFO, a reset synchronizer), and a timing exception on its first stage.
- Two MMCMs fed by one oscillator give related clocks: the tool times paths between them unless you say they are asynchronous.
- Spec: AMD UG903 (timing exceptions), UG906 (`report_cdc`, `report_clock_interaction`), UG949 (clock-domain crossing).

## Bug 28 - Tests listed for the course's grader depended on this repository's own files and choices

### Symptom

`program/sequence_tag` is what the course's grader reads (annex A.2.2): it runs those tests on the
staff's processors, which are mutants of their corrected design, to measure how good the tests are. A
test that fails on the corrected design fails on every mutant and measures nothing. Yet many of the
listed tests could fail there:

- 11 need this repository's `tb_autotest.vhd`, `IP_CLINT.vhd` or `IP_PLIC.vhd`: they fail with the course
  kit's versions, which the staff's design uses.
- `fence`, `csr_unknown` and `mcause_window` pass with the kit's files, but check choices of this CPU
  that the course does not ask for (Bugs 13, 9 and 11). `mcause_irq` had the same fault as
  `mcause_window`, but only because it read mcause after its own store had cleared the interrupt.
- `mret_mie` and `mcause_mie0` relied on mstatus being 0 at reset. The course gives no reset value for
  any CSR, and `CPU_CSR.vhd` is one of the two components that each team adds itself (§3.2), so the
  staff's design may differ. With mstatus reset to 0x80, `mret_mie` FAILED with
  `pout expect : 0x00000108  get : 0x00000188`; with MIE reset to 1, `mcause_mie0` FAILED with
  `pout expect : 0x00000080  get : 0xBAD00000` (it took the trap it checks against).

### How found

By running each list with the kit's three files in place of this repository's:

```bash
git worktree add ../cep-kit HEAD && cd ../cep-kit
for f in vhd/bench/tb_autotest.vhd vhd/IP_CLINT.vhd vhd/IP_PLIC.vhd; do git show 7f5f6ea:$f > $f; done
export CEP_TMP_DIR=$(mktemp -d)/.CEPcache
TAG_LISTS=program/sequence_tag bash scripts/run_autotest.sh
TAG_LISTS=program/sequence_tag_local bash scripts/run_autotest.sh
```

The course's list passes, 65 of 65, but only 3 of the 14 local tests do: `fence`, `csr_unknown` and
`mcause_window`. The kit's files do not change the CPU, and those three check choices this CPU makes.

The course asks for a register on irq (§5.4: "Le signal de demande d'interruption irq doit passer par un
registre"), and `mcause_window` fails on a CPU that has one, with the registered irq feeding both the
mcause enable and `it`, as figure 5 wires them. To see it, edit `vhd/CPU_CSR.vhd` in the same worktree:

1. declare `signal irq_q : std_logic := '0';`;
2. add `irq_q <= irq;` to the clocked process `csr_register_clock`;
3. use `irq_q` instead of `irq` in `if irq = '1' then` (the mcause enable) and
   `it <= irq AND mstatus_q(3);`.

The 65 tests of the course's list still pass, and `bash scripts/run_autotest.sh mcause_window` fails
with `pout expect : 0x00000000  get : 0x00000005` (the script hides the simulator's output, which is in
`$CEP_TMP_DIR/sim/mcause_window/test_default.test`). Five handlers read mcause = 0: when irq falls,
`irq_q` is still '1' for one cycle and copies the cause input, already 0. Registering the cause with irq
(`cause_q <= mcause`, then `mcause_d <= cause_q`) keeps the two in step, and the test passes.

Remove the worktree when done: `cd - && git worktree remove --force ../cep-kit`.

### Root cause

Every test was listed in `program/sequence_tag`, as if that file only fed the local suite. The 11 tests
check this repository's changes to IP_CLINT and IP_PLIC (Bugs 14 to 17), which are on the course's "à ne
pas modifier" list (annex C.1), and to the bench's DDR test device (Bug 20). A CPU without FENCE restarts
on it (§3.1); annex F.3 lists six CSRs and says nothing about the rest; and neither figure 5 nor §5.4
says whether the cause gets a register when irq does.

### Fix

- `program/sequence_tag` keeps the 65 tests that pass on this CPU with the course kit's files and whose
  expected values follow from the course text. `program/sequence_tag_local` lists the 14 others, grouped
  by reason.
- `mcause_irq` reads mcause before its store disarms the timer, so it passes on both CPUs and stays in
  the course's list.
- `mret_mie` and `mcause_mie0` clear mstatus first (`csrrw x0, mstatus, x0`), so its reset value no
  longer matters.
- `scripts/run_autotest.sh` reads both lists, so the local suite, CI and the mutation tool still run all
  79 tests. A listed tag that matches no test stops the run (exit 2) instead of being dropped.
- `config/autotest.mk` (the course's flow, `make autotest`) joins the tags into one case-insensitive
  pattern, `#\s*TAG\s*=\s*ADD|#\s*TAG\s*=\s*ANDI|...`, with no end anchor, so a tag also selects every
  TAG that starts with it. Expanded with GNU make 4.4, it selects exactly the 65 course tests: no local
  test gets in through a prefix.

### Not covered: the other direction

The grader also runs the staff's own tests whose TAG starts with a tag of `program/sequence_tag` (IT,
MRET and others) on this design, and it may build them with this repository's `vhd/IP_CLINT.vhd` and
`vhd/IP_PLIC.vhd`: the course's `config/tb_autotest_beh.prj` compiles them, and annex A.2 says only the
VHDL files in `vhd/` (with `program/autotest` and `program/sequence_tag`) are analysed. A staff test
written for the kit's peripherals then fails here if it:

- checks mcause values: the kit gives 0x80000800 and 0x80000080, this repository 0x8000000B and
  0x80000007 (Bug 14);
- relies on the timer interrupt being pending from boot (Bug 15);
- counts handler runs per push-button pulse: 2 with the kit's PLIC, 1 here (Bug 17);
- acknowledges by writing the claim register: here the request stays pending, the handler runs again
  and again, and the test times out (Bug 16).

Each case was checked with a short test that passes with the kit's files and fails here. Those changes
fix real bugs on the board; one way out is to keep the kit's two files in `vhd/` for the grader and use
this repository's versions for the board build only.

### Lesson

- Know who reads a file: `program/sequence_tag` is the grader's input, not only your suite's list.
- A test you hand to someone else must pass on their reference design, so it can check neither your own extensions nor a choice the spec leaves open.
- A test must not rely on a reset value the spec does not give: that value is the implementer's choice, so set the state first (`csrrw x0, mstatus, x0`).
- Watch prefix matches: with an unanchored pattern, the tag `MCAUSE` would also select `mcause_timer`.
- Spec: course annex A.2.2 (validation flow), annex C.1 (files not to modify), annex F.3 (CSRs) and §5.4 (irq register).

## Bug 29 - run_sim.sh counted frame markers as pixel writes

### Symptom

`scripts/run_sim.sh` ends with a summary of `sim/vram_writes.txt`, the log of the video simulation
(Bug 26 shows how to run it). The summary was wrong in two ways, and so was the header:

- every frame marker counted as a pixel write: on a 5 ms run the count was 13129, but the log held
  13128 writes and one line `FRAME_TICK 0`;
- a run shorter than 4 ms, with no marker yet, printed its frame count on two lines:
  `Done. 2619 pixel writes, 0` and then `0 frame ticks.`;
- the header promised "~25 game frames at 50 MHz" for the default 50 ms, but the simulation writes one
  marker every 4 ms, so 12. Its "50 MHz" was right: `vhd/bench/tb_video_dump.vhd` drives a 20 ns clock,
  and the MMCM model of `vhd/sim/unisim_mock.vhd` passes it through unchanged. This simulation is the
  only one at 50 MHz: the board runs the CPU at 100 MHz (Bug 30), and so do the autotest bench and the
  unit benches that contain the CPU, with their 10 ns clocks.

### How found

The numbers above come from the logs of a 1 ms and a 5 ms run. Both effects also show without GHDL:

```bash
printf '00001000 0000ffff\nFRAME_TICK 1\n' | grep -c '^[0-9a-fA-F]'
grep -c '^FRAME_TICK' /dev/null || echo 0
```

The first prints 2: the marker counts as a write. The second prints 0 twice.

### Root cause

`scripts/run_sim.sh:116-117`:

```bash
NWRITES=$(grep -c "^[0-9a-fA-F]" sim/vram_writes.txt 2>/dev/null || echo 0)
NFRAMES=$(grep -c "^FRAME_TICK" sim/vram_writes.txt 2>/dev/null || echo 0)
```

- `vhd/sim/PS_Link_sim.vhd` logs a write as `<address> <data>` in hex and, every 4 ms (`:72`), a line
  `FRAME_TICK <n>` (`:128`). The first pattern only asks for a line that starts with a hex digit, and `F`
  is one.
- `grep -c` prints the count even when it is 0, then exits with status 1 because no line matched. The
  `|| echo 0`, meant for a missing file, then ran too and printed a second `0`.

### Fix

In `scripts/run_sim.sh`:

- a write is 8 hex digits and a space: `grep -cE '^[0-9A-F]{8} '`;
- `|| true` keeps grep's own `0` without adding one;
- the header says about 13 frames: 12 markers, and what was written after the last one.

Removing `|| echo 0` alone is not enough: under `set -e`, a run with no marker then stops with exit
status 1 right after a good simulation, before its summary.

### Lesson

- `grep -c` exits with status 1 when it counts 0. Under `set -e`, `X=$(grep -c ...)` stops the script, and `X=$(grep -c ... || echo 0)` holds two lines. Write `X=$(grep -c ... || true)`, then `${X:-0}` for a missing file.
- Match the whole format of a record, not just its first character: a marker or a header that starts like the data is counted with it.
- Spec: POSIX `grep` (exit status 1 means no line was selected; `-c` still writes the count); bash manual, `set -e`.

## Bug 30 - The documentation described a different processor

### Symptom

At `7f5f6ea`, ARCHITECTURE.md described a processor that is not the one in `vhd/`. A reader who trusted
it would compute timer delays for half the real clock, look for pipeline hazards that cannot happen,
program PLIC registers at addresses that nothing decodes, and expect `mret` to copy MIE back from an
MPIE bit that this CPU does not have (its bit 7 is a plain read/write bit).

| ARCHITECTURE.md at `7f5f6ea` | The code |
|---|---|
| Clock 50 MHz (`:3`, `:158`, `:184`) | 100 MHz on the board: the MMCM multiplies the 125 MHz board clock by 8 and divides it by 10 (`vhd/PROC.vhd`). Only the GHDL video simulation runs at 50 MHz: its bench drives 20 ns, and the MMCM model passes that clock through (Bug 29) |
| A "2-stage pipeline" (`:29`, `:184`) | No pipeline: a multi-cycle state machine runs one instruction at a time, through `S_Fetch`, `S_Decode` and the instruction's own states. The only overlap: some instructions send the next fetch address in their last state (e.g. `S_Lui`); the others go through `S_Pre_Fetch` first |
| 37 states (`:57`) | 53 states in `State_type` (`vhd/CPU_PC.vhd`) |
| MRET does `MIE ← MPIE`, and mstatus has MPIE at bit 7 (`:117`, `:135`) | MRET sets MIE to 1, as the course asks, and bit 7 is a plain read/write bit (Bug 12). The code at `7f5f6ea` did the same |
| 640×480 at 60 Hz, 25 MHz pixel clock (`:158`) | 1280×720 at 60 Hz: VIC 4 in `vhd/hdmi/HDMI_pkg.vhd` |
| PLIC registers at base +0x00, +0x04 and +0x08 (`:123`) | pending at 0x0C00_1000, enable at 0x0C00_2000, claim at 0x0C20_0004 (`vhd/IP_PLIC.vhd`) |
| Write the claim register back, which "prevents interrupt loss" (`:124`, `:189`) | Today's PLIC accepts that write and ignores it; the kit's also acknowledged on it, which lost presses (Bug 16) |
| The `mutant` generic does "systematic fault injection" (`:190`) | Nothing reads it: it is only declared and passed down. The course keeps it so that the staff can build buggy versions ("mutants") of their corrected processor, which score the students' tests (annex A.2.2) |

### How found

By comparing each number in the documentation with the code. The first command prints the old lines, the
others read today's code:

```bash
git show 7f5f6ea:ARCHITECTURE.md | cat -n | sed -n '3p;29p;57p;117p;123,124p;135p;158p;184p;189,190p'
grep -n -e CLKFBOUT_MULT_F -e CLKOUT0_DIVIDE_F vhd/PROC.vhd
awk '/type State_type is/,/\);/' vhd/CPU_PC.vhd | grep -o 'S_[A-Za-z0-9_]*' | wc -l
grep -n 'x"0C' vhd/IP_PLIC.vhd
grep -rn mutant vhd
```

They show 8.0 and 10.0, 53 states, the three PLIC addresses, and `mutant` only in declarations and generic
maps.

### Root cause

Nothing ties that file to the code: no build step and no test reads it, so a wrong number fails nowhere.
The MRET and PLIC lines describe the general RISC-V design (an MPIE bit; a handler that completes an
interrupt by writing its ID back), not the course's, where `mret` sets MIE to 1 (annex F.4) and reading
the claim register acknowledges (§5.2, "Doit être lu pour acquitter").

### Fix

`ARCHITECTURE.md` now takes these numbers from the code. The `mutant` generic stays, unused, because it
is part of the course's interface.

### Lesson

- Derive each number in the docs from the code, and say where it comes from: "100 MHz (MMCM × 8 / 10)" can be checked, a bare "50 MHz" cannot.
- Wrong docs turn into wrong code: on the board, `mtime` counts 100 MHz clk_proc cycles, so a delay computed for 50 MHz lasts half as long.
- Spec: AMD UG472 v1.14 (7 Series FPGAs Clocking Resources), Equation 3-2: F_OUT = F_CLKIN × M / (D × O), with M = CLKFBOUT_MULT_F, D = DIVCLK_DIVIDE (default 1, Table 3-7) and O = CLKOUT_DIVIDE; course annex A.2.2 (the `mutant` generic), annex F.4 (`mret`) and §5.2 (memory map).
