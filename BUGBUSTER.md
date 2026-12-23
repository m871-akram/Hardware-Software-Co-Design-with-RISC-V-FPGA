# BUGBUSTER

This file is the logbook of the bugs found and fixed during the December 2026 audit of this project.
It is meant to be learned from: each entry says what you would see, how the bug was found, why it
happened, what changed, and the general idea to keep for the next project.

Every entry has the same five parts:

- **Symptom**: what you would observe.
- **How found**: the test, bench or command that shows the bug. You can run it from this repository.
- **Root cause**: the faulty lines in the code *before* the fixes, that is commit `7f5f6ea`
  (the last commit on `main` before them), and why they were wrong.
- **Fix**: what changed, with line numbers in the current code.
- **Lesson**: the general idea in a few lines, a tiny example, and the spec it comes from.

## How to reproduce a "How found"

| What | Command |
|---|---|
| All autotests (79: the 65 tags of `program/sequence_tag` and the 14 of `program/sequence_tag_local`, Bug 28) | `bash scripts/run_autotest.sh` |
| Only the course's list (the 65 tests the course's grader runs; badges untouched) | `TAG_LISTS=program/sequence_tag bash scripts/run_autotest.sh` |
| One autotest (the badges are not touched) | `bash scripts/run_autotest.sh ecall` |
| All VHDL unit benches (12, `vhd/bench/unit/tb_*.vhd`) | `bash scripts/run_unit_tests.sh` |
| One unit bench | `bash scripts/run_unit_tests.sh tb_IP_PLIC` |
| An old file, with line numbers | `git show 7f5f6ea:vhd/CPU_PC.vhd \| cat -n` |
| The whole old code in a second folder | `git worktree add ../cep-before 7f5f6ea` |
| Mutation testing, all 73 mutants (12 minutes on an 8-core Mac; see Bug 2) | `bash scripts/mutation/run_mutants.sh -j 3` |
| Mutation testing, one mutant (the unmodified design runs first) | `bash scripts/mutation/run_mutants.sh M01` |
| The list of mutants; a check that each one still applies | `python3 scripts/mutation/mutate.py --table` and `--check` |
| Space Invaders' game logic on the host (Bug 25) | `bash scripts/invaders_host/run.sh` |

**Reverting one fix (mutation testing by hand).** Many entries give one line to put back. Edit that
line, run the test named next to it, watch it fail, then undo the edit with `git checkout -- <file>`.
This is exactly what a mutation tool does: it injects one realistic bug and checks that some test
notices (see Bug 2). Every revert recipe in this file was run on the current code and failed as
described.

**Two cautions about the old code.** The old `scripts/run_autotest.sh` has the cache bug of Bug 1, so
wipe its cache before each run (`rm -rf /tmp/$USER/.CEPcache`). Both the old and the new code use that
same cache folder by default: never run the two suites at the same time, or give the new one its own
cache with `export CEP_TMP_DIR=/some/other/folder/.CEPcache` (a folder used only for that; `make clean`
removes the build's files in it, and the folder too if nothing else is left).

## Contents

| Area | Bugs |
|---|---|
| Tests and tools | [1 - Stale cache](#bug-1---a-warm-simulation-cache-replayed-old-results) · [2 - Hollow tests](#bug-2---hollow-tests-a-green-suite-that-missed-16-of-42-injected-bugs) · [3 - objtomem NR vs NF](#bug-3---objtomemawk-read-the-wrong-fields-nr-instead-of-nf) · [4 - rv32g flags](#bug-4---programs-were-built-for-rv32g-a-bigger-isa-than-the-cpu) · [5 - libfemto link](#bug-5---space-invaders-could-not-link-with-libfemto-then-lost-its-startup-code) · [6 - realclean](#bug-6---make-realclean-deleted-a-folder-outside-the-project) · [28 - Course tag list](#bug-28---tests-listed-for-the-courses-grader-depended-on-this-repositorys-own-files-and-choices) · [29 - run_sim counters](#bug-29---run_simsh-counted-frame-markers-as-pixel-writes) |
| CPU | [7 - SYSTEM aliasing](#bug-7---ecall-ebreak-and-wfi-ran-as-mret) · [8 - Reserved branch](#bug-8---a-reserved-branch-encoding-froze-the-cpu) · [9 - Unknown CSRs](#bug-9---unknown-csrs-silently-read-mepc-and-dropped-writes) · [10 - RF_value latch](#bug-10---a-32-bit-latch-hidden-in-the-datapath-rf_value) · [11 - mcause and irq (not a bug)](#bug-11---not-a-bug-mcause-follows-irq-as-the-course-asks-a-risc-v-fix-was-reverted) · [12 - MRET and MIE (not a bug)](#bug-12---not-a-bug-mret-sets-mie-to-1-as-the-course-asks-the-mpie-fix-was-reverted) · [13 - FENCE](#bug-13---fence-restarted-the-program) |
| Interrupts and board I/O | [14 - mcause encoding](#bug-14---mcause-held-a-one-hot-bit-instead-of-the-cause-code) · [15 - mtimecmp reset](#bug-15---mtimecmp-had-no-reset-so-a-timer-interrupt-was-pending-from-boot) · [16 - PLIC claim-on-write](#bug-16---writing-the-plic-claim-register-also-acknowledged-so-presses-were-lost) · [17 - PLIC desync](#bug-17---plic-claim-and-pending-bits-could-disagree-and-a-long-pulse-gave-several-interrupts) · [18 - Raw buttons](#bug-18---push-buttons-and-switches-were-used-raw) · [19 - Resets](#bug-19---resets-released-asynchronously-and-the-axi-side-never-reset) |
| Memory and video | [20 - AXI VALID](#bug-20---axi-valid-dropped-before-the-handshake) · [21 - HDMI 2-pixel shift](#bug-21---the-picture-was-shifted-2-pixels-to-the-right) · [22 - Preamble CTL](#bug-22---the-8th-preamble-character-had-the-wrong-ctl) · [23 - InfoFrame](#bug-23---the-avi-infoframe-was-unreadable) · [24 - HDMI reset](#bug-24---the-hdmi-reset-was-released-asynchronously) · [27 - Clock crossings](#bug-27---reset-crossings-between-the-axi-and-pixel-clocks-had-no-synchronizer-and-no-timing-exception) |
| Game | [25 - Game over](#bug-25---game-over-kept-the-old-games-counters) · [26 - Alien 6](#bug-26---alien-6-started-off-screen-in-the-simulation-layout) |
| Documentation | [30 - Docs vs code](#bug-30---the-documentation-described-a-different-processor) |

Bugs 15 and 17 are not in the original fix list: they are real bugs found while fixing Bugs 14 and 16,
with their own tests, so they get their own entries. Bugs 27 to 29 were found by the final reviews, after
all the other fixes, and Bug 30 gathers the audit's findings about the documentation. Bugs 11 and 12
turned out not to be bugs at all: the course asks for that behaviour, so the changes were reverted. They
keep their entries, because the mistake is worth learning from.

---

## Bug 1 - A warm simulation cache replayed old results

### Symptom

- After one full run, running the suite again reported 49/49 PASSED even with a broken CPU.
- Experiment: make ADD compute SUB in `vhd/CPU_PC.vhd` (state `S_Add`), then run the suite again on the
  warm cache: 49/49 PASSED. With the cache wiped, the same CPU gives `compteur FAILED`.
- Related: after a flag changed in a makefile, or after a failed `.mem` conversion, `make` kept using
  the old files and said everything was up to date.

### How found

- By the experiment above: inject a known bug, run the suite, and check that it turns red. It didn't.
- Today, on a warm cache, put the bug back at `vhd/CPU_PC.vhd:402` (state `S_Add`: `ALU_plus` becomes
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

- `config/compile_RISCV.mk:131-132`: the copy moved into the phony target `mem_files`, which runs on
  every compile.
- `config/compile_RISCV.mk:99` defines `BUILD_DEPS` (the makefiles and `config/local.mk`), and the rules
  at `:206-220` also depend on the linker script and `objtomem.awk`. `Makefile:124-126` and `:131` do
  the same for Space Invaders. `config/compile_RISCV.mk:14` and `Makefile:17` add `.DELETE_ON_ERROR:`.
- `Makefile:139-140` adds a `print-%` target. `scripts/run_autotest.sh:28` asks make for `TMP_DIR`, and
  `config/directory.mk:15-28` accepts a `CEP_TMP_DIR` override, so several checkouts can test side by side.
- `scripts/run_autotest.sh:294-309`: badges are written only on full runs, not for one test or a
  `TAG_LISTS` run; the fake invaders badge is gone.
- `scripts/run_autotest.sh:151-161` deletes an old `./tb_autotest` before elaborating, and runs the
  design with `ghdl -r` when `ghdl -e` writes no executable. That is the case with GHDL's mcode backend,
  which GHDL recommends where it exists (x86 and x86-64): "If mcode is used, this command elaborates the
  design but does not generate anything" (GHDL's documentation, "Elaboration [-e]"). The old runner
  always ran `./tb_autotest`: with mcode it found none, hid the error, and reported TIMEOUT for every
  test that built.
- Still true: macOS's `/usr/bin/make` (GNU make 3.81) compares dates to the second (measured: a `.s`
  edited in the same second as the previous build was not rebuilt). A script that edits a `.s` file
  and rebuilds at once should wait one second, or wipe the cache.

### Lesson

- A make rule should build its target and nothing else: a side effect inside a cached rule vanishes once the target is up to date.
- Put side effects in a phony target that always runs, and list every file that shapes the output as a prerequisite:
- `mem_files: $(MEM_DIR)/prog.mem $(SIMU_config)` with recipe `@cp ... $(SIM_DIR)/`
- Test the harness itself: break the design on purpose and check that the suite turns red.
- Spec: GNU make manual, "Phony Targets", "Types of Prerequisites" and "Errors in Recipes" (`.DELETE_ON_ERROR`).

---

## Bug 2 - Hollow tests: a green suite that missed 16 of 42 injected bugs

### Symptom

All 49 autotests passed and every badge was green. Yet a CPU still passed every test if CSRRS
overwrote the CSR instead of setting bits, SLTU compared signed, ORI computed XOR, MRET left interrupts
disabled, x0 could be written, or a trap saved PC+4 in mepc. Of 42 realistic one-line bugs injected
into the VHDL one at a time, 16 were never noticed. "ADD computes SUB" was caught only by luck, by
`compteur`.

### How found

Mutation testing. A *mutant* is a copy of the design with one small, realistic change, for example
`WRITE_mode_set` replaced by `WRITE_mode_simple` in state `S_Csrrs`, so that CSRRS overwrites. The
whole suite runs on each mutant. If no test fails, the mutant *survives*: no test can see that bug.
16 of the 42 mutants survived, and reading the tests that should have killed them showed why.
The tool is now in the repository: `bash scripts/mutation/run_mutants.sh -j 3` runs the unmodified
design first, then every mutant of `scripts/mutation/mutate.py` (the original 42 and 31 added since),
each in its own copy of the repository, and prints KILLED with the failing tests, or SURVIVED. It stops
at once if the unmodified design fails (`scripts/mutation/run_mutants.sh:246-253`): KILLED only means
"some test failed", so a test that fails on every design would kill every mutant. A first version ran
that baseline only in a full campaign or when ORIG was named, so a run of chosen mutants had none. A
review used that gap: in a scratch copy it broke one expected value of `m_plic_two`, wrote an equivalent
mutant (a change no program can observe) and ran only that one, which scored "1 / 1 killed (100.0%)"
with exit status 0. Today the baseline runs every time, unless `-n` (`:108-112`).

Redo one by hand: at `vhd/CPU_PC.vhd:528` (state `S_Ori`) change `LOGICAL_or` to `LOGICAL_xor`, then
run `bash scripts/run_autotest.sh ori`. Today the test FAILS; the old `ori.s` passed with this mutant.
Undo with `git checkout -- vhd/CPU_PC.vhd`.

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
  ORI, XORI, ADDI) give different answers. Each comment says what the wrong operation would produce.
- `sltu`, `sltiu`: operands whose signed and unsigned orders differ (FFFFF000 vs 1, 7FFFFFFF vs
  80000000), plus negative immediates for SLTIU.
- `csrrw` ... `csrrci`: the old value read, the new value seen by the next read, rd = x0 (must still
  write) and rs1 = x0 / uimm = 0 (must not write), on mtvec and mepc. On those two CSRs a forbidden
  write of the same value is invisible, so the tests can only show that the CSR is unchanged; the
  comments now say exactly that.
- New: `x0`, `jalr_odd`, `store_negoff`, `jal_far`, `lb_sign`, and `mepc_irq`, `mcause_irq`,
  `mret_reirq`, driven by the CLINT timer.
- When they were added (57 tests then), 0 of the 42 mutants survived. The unit benches got the same
  treatment: `tb_IP_CLINT` check 3 now asserts that MTIP stays 0 on every cycle before mtime reaches
  mtimecmp (a timer firing 30 cycles early used to pass).
- As the CPU, the interrupt controllers and PROC_AXI changed, 31 mutants were added (73 in all). A full
  campaign on the 76 autotests of the time killed 64 of the 67 autotest mutants, and the PROC_AXI unit
  benches killed all 6 PROC_AXI mutants. Each of the 3 survivors named an untested behaviour: M91 (one
  claim read acknowledges two pending PLIC sources), M96 (the timer compares with `>` instead of `>=`)
  and M97 (the timer interrupt wins when both are pending). `m_plic_two`, `m_timer_cmp` and
  `m_irq_priority` now kill them: 73 of 73.

### Lesson

- A passing test only shows that the CPU agrees with the test on the inputs it tried.
- `ori x31, x1, 0x0FF`: with x1 = 12345000, OR, XOR and ADD all give 123450FF; with x1 = 12345678 they give 123456FF / 12345687 / 12345777.
- Choose inputs where the likely mistakes disagree, and check what an instruction returns AND what it changes.
- Mutation testing measures this: every surviving mutant points at a missing check.
- A mutation score means something only next to a green baseline: the unmodified design must pass the same tests in the same run.
- Spec: course §2.2 (tests graded on quantity, relevance, progression) and annex A.2.2 (the course's own mutants); RISC-V Unprivileged ISA, RV32I and "Zicsr" chapters.

---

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
awk -f old_objtomem.awk sample.txt     # last word before FFFFFFFF: 0000leab
awk -f bin/objtomem.awk sample.txt     # no 0000leab
awk -f bin/objtomem.awk /dev/null; echo $?   # "no section found", 1 (old: nothing, 0)
```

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

- `bin/objtomem.awk:93-104` keeps only the hex area: it drops the address, cuts at the first double
  space (where the ASCII column starts) and expects 1 to 4 words.
- `:57` adds an anchored 8-digit pattern `HEX8`, and `:106-117` allow a short word (2, 4 or 6 digits)
  only as the last word of a section.
- `:82-84` checks alignment with `addr % 4`. `:40-44`: `fail()` prints the line number and exits 1.
- `:131-134`: no section at all (empty or foreign input) is an error, exit 1. In
  `objdump ... | awk ... > x.mem` the pipeline's status is awk's, so awk itself must refuse.
- `.DELETE_ON_ERROR:` (Bug 1) then deletes the half-written `.mem`.

### Lesson

- NR is the line number in the whole input; NF is the number of fields on this line.
- Anchor a pattern that must match a whole token: `/^[0-9a-f]{8}$/`, not `/[0-9a-f]{2,8}/`. In awk, `7/4*4 == 7`: test alignment with `x % 4`.
- A converter that fails, or gets no input, must exit non-zero, or make keeps its output as if it had worked.
- Compare a home-made converter with an independent tool (here objcopy).
- Spec: GNU binutils objdump `-s` output format; POSIX awk (NR, NF, `%`); POSIX shell (a pipeline's status is its last command's).

---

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
``Error: unrecognized opcode `mul x31,x1,x2', extension `m' or `zmmul' required``. With the old flag
put back (`RV_ARCH := -march=rv32g -mabi=ilp32` at `config/compile_RISCV.mk:47`), the same test builds
and FAILS. Its result file, `sim/zz_mul/test_default.test` in the cache folder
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

- `config/compile_RISCV.mk:47`: `RV_ARCH := -march=rv32i_zicsr -mabi=ilp32`, used by `ASFLAGS` (`:49`),
  `CFLAGS` (`:51`) and the gcc link (`:60`); ld gets `-m elf32lriscv` (`:62`). `Makefile:107` uses
  `rv32i_zicsr` for the simulation build. `BUILD_DEPS` (Bug 1) rebuilds everything when these flags change.
- `config/directory.mk:45-46`: the toolchain comes from `RVDIR` (default `/usr` if the Linux package is
  installed, else `/opt/homebrew`), which `config/local.mk` can set.
- `config/compile_RISCV.mk:174-190`: `check_toolchain` says which tool is missing, the value of `RVDIR`,
  where it was set (environment, command line or makefile, through `$(origin RVDIR)`) and how to fix it.
  It is an order-only prerequisite of the build rules, and `scripts/run_autotest.sh:216-218` runs it
  once before the tests.

### Lesson

- `-march` must describe the hardware you run on, not the biggest ISA the toolchain knows: the `g` in rv32g is IMAFD + Zicsr + Zifencei.
- A build error costs seconds; a wrong result in simulation costs a debugging session.
- Check what an ELF was built for: `riscv64-unknown-elf-readelf -A prog.elf | grep arch`
- Check configuration up front and name the wrong knob (`$(origin VAR)` says where a make variable came from).
- Spec: course §3.1 (unimplemented instruction → error state → restart at 0x1000); RISC-V Unprivileged ISA, "G" = IMAFD_Zicsr_Zifencei; GNU make manual, "The origin Function".

---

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

- `config/compile_RISCV.mk:60`: `LDFLAGS_FEMTO` starts with `$(RV_ARCH)`.
- `config/directory.mk:5` reads the untracked `config/local.mk`, and `:50` sets `LIBFEMTO_DIR ?= $(RVDIR)/lib`.
  Set it once per machine in `config/local.mk` (template: `config/local.mk.example`, line 21).
- `config/compile_RISCV.mk:55` adds `-DLIBFEMTO=1`, and `program/invaders/invaders.c:81-97` wraps the game's
  `_start` in `#ifndef LIBFEMTO`. Now crt.o's `_start` sets mtvec and a 1 KB stack, then jumps to
  `libfemto_start_main`, which clears `.bss`, runs `arch_setup()` and calls `main`.
- `config/compile_RISCV.mk:192-198` (`check_libfemto`) explains a missing libfemto instead of the linker's
  `cannot find crt.o`.

### Lesson

- When gcc does the link, give it the same `-march`/`-mabi` as the compile: they choose libgcc and the 32/64-bit target.
- A weak symbol (`nm`: W) loses silently to a strong one (T): there is no "multiple definition" error.
- Always check what runs at the reset address: `riscv64-unknown-elf-objdump -d --start-address=0x1000 prog.elf | head`
- Spec: GCC RISC-V options (`-march`, `-mabi`, multilib); GNU ld, weak symbols and `--gc-sections`; `config/libfemto.ld` (`ENTRY(_start)`).

---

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

- `config/compile_RISCV.mk:247-248`: `clean_femto` only prints that libfemto is prebuilt and that there
  is nothing to clean.
- The same rule now covers the cache. `CEP_TMP_DIR` names the cache folder, and `make clean` used to
  `rm -rf` whatever it named, a folder holding other files included. `config/compile_RISCV.mk:230-243`
  deletes only the build's own folders in it (sim, mem, bit, synth, mut) and its `prog` file, removes
  `vhd`, `config` and the root `.CEPcache` only if they are links, then removes the folder only if it is
  empty. `config/directory.mk:15-28` ignores a blank `CEP_TMP_DIR` (the default cache is used) and stops
  with an error if it contains a space (make would split it into two paths) or names the repository
  itself. `config/directory.mk:71-92` makes a link again when it is missing (a clean removed it but kept
  the folder) or dangling (the checkout that made it has moved), never over a real folder, and always
  names the link at the repository root `.CEPcache`, which git ignores. `config/synthesis.mk:49` reads
  the timing report from the cache in use, not through that link, which may still name an older cache.
  Still, give the cache a folder of its own.

### Lesson

- Never `rm -rf` a path built from a variable that can point outside the repository, or be empty (`rm -rf $(EMPTY)/build` is `rm -rf /build`).
- A clean target deletes only what the build itself created; check it first with `make -n clean`.
- Spec: GNU make manual, "Instead of Executing Recipes" (`-n`).

---

## Bug 7 - ECALL, EBREAK and WFI ran as MRET

### Symptom

`ecall`, `ebreak` or `wfi` neither stopped nor restarted anything: the CPU jumped to the address held in
mepc (0 after reset, or wherever the last interrupt happened) and kept running from there. Tests that
ended with `ebreak` only looked fine because the testbench had already seen their last value.

### How found

`program/autotest/ecall.s`, `ebreak.s` and `wfi.s` point mepc at a label that writes `00BAD000`;
`c_mret_exact.s` does the same for sret, uret, and mret words with a non-zero rd or rs1. Run
`bash scripts/run_autotest.sh ecall`. Revert: at `vhd/CPU_PC.vhd:325` replace
`if status.IR = x"30200073" then` by `if true then`: `ecall` FAILS with
`pout expect : 0x00001000  get : 0x00BAD000` (it jumped through mepc instead of restarting).

### Root cause

`vhd/CPU_PC.vhd:298`: `elsif status.IR(14 downto 12) = "000" then state_d <= S_Mret;`. In the SYSTEM
opcode (1110011), funct3 = 000 is shared by ECALL (0x00000073), EBREAK (0x00100073), WFI (0x10500073),
MRET (0x30200073), SRET and others. They differ only in bits 31..7, which the decoder never looked at,
so every one of them became MRET.

### Fix

`vhd/CPU_PC.vhd:320-329`: for funct3 = 000, only the exact word `x"30200073"` goes to `S_Mret`; every
other word goes to `S_Error`, which restarts at 0x1000. **Here the project follows the course**
(§3.1: an unimplemented instruction restarts the program; §5.4: no exceptions), not RISC-V, where ECALL
and EBREAK raise an exception. `program/autotest/it.s` and `mret.s` now end with `j .` instead of
`ebreak`.

### Lesson

- Opcode + funct3 is not always a full decode: when several instructions share them, the other bits are part of the opcode too.
- For a fixed encoding, compare the whole word and send everything else to the error state:
- `if status.IR = x"30200073" then state_d <= S_Mret; else state_d <= S_Error; end if;`
- A missing check does not fail loudly: it quietly turns an unimplemented instruction into a different, real one.
- Spec: course §3.1, §5.4 and annex F.3 (mret encoding); RISC-V Privileged ISA, "Machine-Mode Privileged Instructions"; Unprivileged ISA, ECALL/EBREAK.

---

## Bug 8 - A reserved branch encoding froze the CPU

### Symptom

A BRANCH word with funct3 = 010 or 011 (for example 0x00002063, which can show up when data is executed
by mistake) stopped the CPU for good: no further instruction and no restart. The autotest just
reported TIMEOUT.

### How found

`bash scripts/run_autotest.sh branch_reserved` (both reserved encodings must restart). Revert: at
`vhd/CPU_PC.vhd:267` replace `state_d <= S_Error;` by `null;`: the test reports TIMEOUT.

### Root cause

`vhd/CPU_PC.vhd:228-247`: the branch decode is an if/elsif chain over funct3 000, 001, 100, 101, 110 and
111 with no final `else`. For 010 and 011 nothing assigns `state_d`, so the default at line 125
(`state_d <= state_q`) keeps the FSM in `S_Decode` forever.

### Fix

`vhd/CPU_PC.vhd:264-268`: `else state_d <= S_Error;`, so a reserved branch restarts like any other
unimplemented instruction. Every decode chain of `S_Decode` now ends with such an `else`.

### Lesson

- In an FSM, the default `state_d <= state_q` ("stay where you are") turns every input a decode state forgets into a deadlock.
- Every if/elsif chain or case in a decode state needs a final `else` / `when others` that goes to the error state.
- Quick check: does every path of a decode state assign `state_d` to a state other than the current one?
- Spec: course §3.1; RISC-V Unprivileged ISA, "Conditional Branches" (funct3 010 and 011 are not defined).

---

## Bug 9 - Unknown CSRs silently read mepc and dropped writes

### Symptom

`csrr a0, mhartid` returned the value of mepc instead of failing, and `csrw mscratch, t0` did nothing.
Code that reads the hart ID or uses mscratch got wrong values with no sign of an error.

### How found

`bash scripts/run_autotest.sh csr_unknown`: six unknown CSRs (one per CSR instruction form, including
look-alikes such as 0x340 and 0x744) must each restart the program, while the six real CSRs must not.
Revert: at `vhd/CPU_PC.vhd:334` replace `elsif not CSR_implemented(status.IR(31 downto 20)) then` by
`elsif false then`: the test FAILS with `pout expect : 0x00000002  get : 0x00BAD000` (the unknown CSR
read mepc, which held `00BAD000`).

### Root cause

`vhd/CPU_PC.vhd:119` sets the default `cmd.cs.CSR_sel <= CSR_from_mepc`. The `S_Csrr*` states (lines
758-961) override it only for 0x300, 0x304, 0x305, 0x341, 0x342 and 0x344, with no `else`, and their
write enable stays at its default. The SYSTEM decode (lines 282-301) never checked the CSR number, so
any other number ran with those defaults: read mepc, write nothing.

### Fix

`vhd/CPU_PC.vhd:88-96` adds `CSR_implemented()`, which lists the six CSRs of the course (annex F.3). In
`S_Decode`, `vhd/CPU_PC.vhd:334-337` sends any other CSR number to `S_Error` before rd or a CSR can be
written. RISC-V would raise an illegal-instruction exception; this CPU has no exceptions, so it follows
the course (§3.1) and restarts.

The course does not say what a CSR instruction does with a CSR number that annex F.3 does not list:
restarting is this repository's reading. So `csr_unknown` is in `program/sequence_tag_local`, not in the
course's list (Bug 28).

### Lesson

- A default should mean "nothing happens", not "pick something": a default that selects a real register turns every forgotten case into a wrong answer instead of an error.
- Check an operand such as the CSR number once, at decode time, and reject what you do not implement:
- `elsif not CSR_implemented(status.IR(31 downto 20)) then state_d <= S_Error;`
- Spec: course annex F.3 (CSR table) and §3.1; RISC-V Privileged ISA, "CSR Listing" (accessing a CSR that does not exist is an illegal instruction).

---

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

`vhd/CPU_PO.vhd:205`: `RF_value <= w32_zero;` at the top of the process, next to the other default
assignments, so every path assigns it.

### Lesson

- In a combinational process, every signal the process drives must get a value on every path; otherwise synthesis builds a latch to remember the old one.
- The simplest rule: a default for every output at the top of the process.
- `RF_value <= w32_zero;  -- then: if cmd.RF_we = '1' then case ... end case; end if;`
- Simulation never shows this; only synthesis (or a linter) does, so run `ghdl --synth`.
- Spec: IEEE 1076.6 (VHDL RTL synthesis): a signal not assigned on every path of a combinational process infers a latch.

---

## Bug 11 - Not a bug: mcause follows irq, as the course asks (a RISC-V "fix" was reverted)

### Symptom

- With an interrupt pending and enabled in mie but masked (mstatus.MIE = 0), mcause already holds that
  interrupt's cause, although no trap happens. The audit called it a bug, because RISC-V writes mcause
  only when a trap is taken, and the branch changed the CPU to do the same.
- That change brought a real bug of its own. Its first version wrote mcause in state `S_IT`, one cycle
  after `S_Fetch` decided the trap; the interrupt request can fall in exactly that cycle (after a store
  to mtime), and the handler then read mcause = 0. A probe that tried 36 timer settings took 10 traps,
  and 5 of them read 0. It was moved into `S_Fetch`.
- Then the final review read the course text: it asks for the original behaviour. The change was
  reverted, and the entry stays as a lesson.

### How found

- `bash scripts/run_autotest.sh mcause_mie0`: a timer interrupt is pending and enabled in mie, with
  MIE = 0. No trap may be taken (mtvec points at a failure marker), and mcause must already have bit 31
  set. Revert to the RISC-V idea: at `vhd/CPU_CSR.vhd:105` replace `if irq = '1' then` by
  `if irq = '1' and mstatus_q(3) = '1' then`: the test FAILS with
  `pout expect : 0x00000001  get : 0x00000000`.
- `bash scripts/run_autotest.sh c_mcause_window`: makes irq fall right after the trap decision, so it
  catches an mcause written too late or cleared when irq falls. Revert: at `vhd/CPU_CSR.vhd:106` write
  `mcause_d <= mcause; else mcause_d <= (others => '0');`: the test FAILS with
  `pout expect : 0x00000000  get : 0x00000005` (5 traps read mcause = 0).

### Root cause

Of the false alarm: the audit judged the CPU by the RISC-V privileged spec, but the course defines
mcause its own way, on purpose. §3.2.2: "Les registres mip et mcause sont mis à jour par les
périphériques : mip à chaque cycle [...] et mcause lorsqu'une interruption est reçue (signal irq)", and
figure 5 has no mcause write signal. The original `vhd/CPU_CSR.vhd:102-104`,
`if irq = '1' then mcause_d <= mcause;`, did exactly that. It matters for the grade: the staff run their
own tests on this CPU for every tag in `program/sequence_tag` (annex A.2.2), and a staff test that reads
mcause with MIE = 0 expects the course's behaviour.

### Fix

- `vhd/CPU_CSR.vhd:101-107` is back to `if irq = '1' then mcause_d <= mcause; end if;`. The command
  `MCAUSE_we` that the RISC-V version had added to `vhd/PKG.vhd` and `vhd/CPU_PC.vhd` is gone.
- `program/autotest/mcause_mie0.s` pins the course rule. It checks only bit 31, so it also passes with
  the course kit's IP_CLINT, and it is in `program/sequence_tag`. It replaces `mcause_notrap.s`, which
  tested the RISC-V rule.
- `c_mcause_window` stays: this CPU passes it, and it still catches a late or cleared mcause. It is in
  `program/sequence_tag_local`, not in the course list: a CPU that registers irq, as course §5.4 asks,
  but not the cause it copies (figure 5 draws no register) writes mcause = 0 one cycle after irq falls
  and fails it (Bug 28).
- Mutants M74 (mcause written only while MIE = 1) and M85 (mcause cleared when irq falls) are killed.

### Lesson

- Before "fixing" a behaviour toward the general standard, read how the course defines it: here the course simplifies RISC-V on purpose, and the grader tests the course's version.
- Capture the cause of a decision no later than the cycle that takes it: a level sampled later may already have changed (that is what broke the RISC-V attempt).
- With the course rule, mcause changes inside a handler whenever the highest-priority enabled source that is pending changes: a higher-priority one becomes pending (external over timer), or the handler clears its own source while another enabled one is pending or becomes pending. Read it first thing in the handler.
- `if irq = '1' then mcause_d <= mcause; end if;  -- course: written on every irq, even with MIE = 0`
- Spec: course §3.2.2 and figure 5, §5.4, annex A.2.2; RISC-V Privileged ISA, "Machine Cause Register (mcause)", for the difference.

---

## Bug 12 - Not a bug: MRET sets MIE to 1, as the course asks (the MPIE "fix" was reverted)

### Symptom

- After any `mret`, mstatus.MIE is 1, whatever it was before the trap. The audit called it a bug,
  because RISC-V restores MIE from MPIE (bit 7), and the branch changed the CPU to the RISC-V stack.
- The final review measured what that changed for software: after an `mret` from reset, mstatus read
  0x80 instead of 0x08; a handler read 0x80 instead of 0x00; and a program that enters `main` through
  `mret` to turn interrupts on never got its interrupt (TIMEOUT), because MPIE is 0 after reset. A CPU
  that follows the course failed the branch's own test, mret_mpie. The change was reverted.

### How found

`bash scripts/run_autotest.sh mret_mie`: after clearing mstatus, an `mret` must give MIE = 1
(x31 = 0x108); inside a timer handler mstatus & 0x88 must read 0x00 (MIE cleared, bit 7 untouched:
x31 = 0x200); after the handler's `mret`, 0x08 again (x31 = 0x308). If `mret` followed the RISC-V rule
for these bits (MIE ← MPIE and MPIE ← 1), step 1 would read 0x180: after the clear, MPIE is 0, so MIE
stays 0 and bit 7 becomes 1. The test fails at that first check, and the timer trap of step 2 would
never come. Revert to the RISC-V rule for MIE alone: at `vhd/CPU_CSR.vhd:135` replace
`mstatus_d(3) <= '1';` by `mstatus_d(3) <= mstatus_q(7);`: the test FAILS with
`pout expect : 0x00000108  get : 0x00000100`.

### Root cause

Of the false alarm: the course states the simplification and asks for it. Annex F.4 defines `mret` as
`pc ← mepc ; mstatus3 ← 1`, and footnote 18 says "On utilisera cette simplification, en vrai la valeur
du bit mie prend la valeur d'un bit mpie"; annex C.3 says `MSTATUS_mie_set` writes 1 into bit 3 and
`MSTATUS_mie_reset` writes 0. The original `vhd/CPU_CSR.vhd:128-132` (with `S_Mret` at
`vhd/CPU_PC.vhd:964`) did exactly that. The staff run their tests on this CPU for the MRET and IT tags,
and run this repository's tests on their own CPUs (annex A.2.2): both directions must match the course.

### Fix

- `vhd/CPU_CSR.vhd:130-138`: `mret` writes 1 into bit 3, trap entry writes 0, and bit 7 is a plain
  read/write bit (`vhd/PKG.vhd:160-163` documents the two commands).
- `program/autotest/mret_mie.s` replaces `mret_mpie.s`. It clears mstatus before its first `mret`
  (`:12`): the course gives no reset value (Bug 28).
- Mutants M70, M71 and M84 now inject the RISC-V behaviour (MIE ← MPIE, MPIE ← MIE, MPIE ← 1); each
  one is killed by mret_mie.

### Lesson

- When the course says "On utilisera cette simplification", the simplification is the spec: the staff's reference CPU and their tests follow it.
- In real RISC-V, MIE/MPIE is a one-entry stack (trap entry pushes MIE into MPIE, `mret` pops it back); the course keeps only MIE.
- `if cmd.MSTATUS_mie_set = '1' then mstatus_d(3) <= '1'; elsif cmd.MSTATUS_mie_reset = '1' then mstatus_d(3) <= '0'; end if;`
- Spec: course annex F.4 (footnote 18), annex C.3, §5.4, annex A.2.2; RISC-V Privileged ISA, mstatus "Global Interrupt-Enable Stack", for the real thing.

---

## Bug 13 - FENCE restarted the program

### Symptom

Any `fence` instruction (compilers emit one for `__sync_synchronize()` and C11 fences; drivers put them
around device registers) sent the CPU back to 0x1000, as if it were illegal.

### How found

`bash scripts/run_autotest.sh fence`; `fence_i.s` checks the other side (FENCE.I must still restart).
Revert: at `vhd/CPU_PC.vhd:304` replace `if status.IR(14 downto 12) = "000" then` by `if false then`:
`fence` FAILS with `pout expect : 0x00002000  get : 0x00001000` (the program restarted).

### Root cause

`vhd/CPU_PC.vhd:302-303`: the MISC-MEM opcode 0001111 was missing from the `S_Decode` chain, so it fell
through to the final `else state_d <= S_Error`. **This was correct for the course**: annex F lists no
FENCE, and §3.1 says an unimplemented instruction restarts at 0x1000. It was a gap only with respect to
RV32I, which includes FENCE.

### Fix

`vhd/CPU_PC.vhd:303-315`: MISC-MEM with funct3 = 000 does PC + 4 and goes to `S_Pre_Fetch`, whatever
pred, succ, fm, rs1 and rd hold. Any other funct3 (FENCE.I is 001, extension Zifencei) still goes to
`S_Error`. **Here the project follows RISC-V**: the course does not ask for FENCE, and RV32I includes it.
A CPU that follows the course restarts on FENCE, so the test `fence` is in `program/sequence_tag_local`,
not in the list the course's grader runs (Bug 28).

### Lesson

- FENCE only orders memory accesses. A CPU that does one access at a time, in program order, with no cache, has nothing to reorder, so PC + 4 is a correct FENCE here.
- Decode it on opcode + funct3 only: RISC-V reserves the other fields and says to ignore them.
- `elsif status.IR(6 downto 0) = "0001111" then if status.IR(14 downto 12) = "000" then ... -- FENCE`
- Spec: RISC-V Unprivileged ISA, "Memory Ordering Instructions" (FENCE) and the "Zifencei" chapter; course §3.1 and annex F.

---

## Bug 14 - mcause held a one-hot bit instead of the cause code

### Symptom

In a trap handler, `csrr mcause` returned 0x80000800 for a button (external) interrupt and 0x80000080 for
the timer. Software that tests `mcause == 0x8000000B` (external) or `0x80000007` (timer), or uses the low
bits as an index into a table of handlers, never matched.

### How found

`bash scripts/run_autotest.sh mcause_ext` and `mcause_timer`, and `bash scripts/run_unit_tests.sh tb_IP_CLINT`
(check 2). Revert: at `vhd/IP_CLINT.vhd:181` replace `mcause <= MCAUSE_MEI;` by
`mcause <= x"8000_0800";`: `mcause_ext` FAILS with `pout expect : 0x8000000B  get : 0x80000800`.

### Root cause

`vhd/IP_CLINT.vhd:167-173`: `mcause(11) <= '1'; mcause(31) <= '1';` and `mcause(7) <= '1'; ...`. The
code copied the POSITION of the mip bit (bit 11 or bit 7) into mcause, as a one-hot mask, instead of
writing the NUMBER 11 or 7.

### Fix

`vhd/IP_CLINT.vhd:35-36` define the constants `MCAUSE_MEI` (`x"8000_000B"`) and `MCAUSE_MTI` (`x"8000_0007"`).
`vhd/IP_CLINT.vhd:175-187` select one of them, external before timer (the RISC-V priority order).
IP_CLINT is on the course's "à ne pas modifier" list (annex C.1): editing it was a deliberate choice of
this audit, for the software on the board. The course's own IP_CLINT still gives the one-hot values, so
the tests that read cause codes are in `program/sequence_tag_local` (Bug 28).

### Lesson

- mip and mie are bit masks: one bit per interrupt. mcause is a NUMBER: bit 31 says "it was an interrupt" and the low bits say which one.
- "Bit 11" and "code 11" are the same number used in two different ways:
- `mip = 0x00000800 (bit 11)   mcause = 0x8000000B (code 11)`
- When a register answers "which one?", look up its encoding table in the spec.
- Spec: course §5.4 (mcause: bit 31 = interrupt, the rest = cause); RISC-V Privileged ISA, mcause table (7 = machine timer, 11 = machine external).

---

## Bug 15 - mtimecmp had no reset, so a timer interrupt was pending from boot

### Symptom

As soon as software set MTIE and MIE, a timer interrupt fired, before it had programmed mtimecmp. In
GHDL, mip read 0x80 right after reset. On the FPGA, flip-flops power up at 0, so mtime >= mtimecmp = 0
and MTIP is 1 at once.

### How found

`bash scripts/run_autotest.sh p_timer_boot` and `bash scripts/run_unit_tests.sh tb_IP_CLINT` (check 1).
Revert: at `vhd/IP_CLINT.vhd:101` replace `mtimecmp_q  <= ( others => '1' );` by `null;`:
`p_timer_boot` FAILS with `pout expect : 0x00000000  get : 0x00000080`, and `tb_IP_CLINT` fails.

### Root cause

`vhd/IP_CLINT.vhd:89-92`: the reset branch resets `mtime_q`, `mtip_q` and `tmp_datao_q` but not
`mtimecmp_q`, which is only loaded at line 95. Its value after reset is undefined: `U` in simulation
(the compare then sets MTIP) and 0 on the board.

### Fix

`vhd/IP_CLINT.vhd:97-101`: `mtimecmp_q <= (others => '1')` in the reset branch, meaning "never": mtime
starts at 0 and cannot reach it.

### Lesson

- Every register whose value matters belongs in the reset branch.
- An unreset register is `U` in simulation and 0 (or anything) on the board, so simulation and hardware can disagree.
- Reset a compare register to "never": `mtimecmp_q <= (others => '1');`
- Spec: RISC-V Privileged ISA, "Machine Timer Registers (mtime and mtimecmp)": MTIP = (mtime >= mtimecmp); course §5.2 (CLINT).

---

## Bug 16 - Writing the PLIC claim register also acknowledged, so presses were lost

### Symptom

If a button was pressed while the handler of the previous press was still running, the second press was
silently lost: no second interrupt ever came.

### How found

`bash scripts/run_autotest.sh plic_lost` (a press arrives during the handler) and
`bash scripts/run_unit_tests.sh tb_IP_PLIC` (check B: a complete write must not acknowledge;
`p_plic_claim.s` checks the same through the CPU). Revert: at `vhd/IP_PLIC.vhd:158` replace
`if we = '0' then` by `if true then`: `plic_lost` FAILS with `pout expect : 0x00000002  get : 0x600D0000`,
and `tb_IP_PLIC` fails.

### Root cause

`vhd/IP_PLIC.vhd:126-155`, the case for address `x"0C20_0004"`: the claim side effects (clear the
pending bit and reload the claim register, lines 136-155) ran whenever `ce = '1'`, for a read OR a
write. Lines 129-131 handled the write, but line 136 overwrote it. So the usual handler,
`lw claim ... sw complete`, acknowledged twice, and the store cleared the pending bit of a press that
had arrived during the handler.

### Fix

`vhd/IP_PLIC.vhd:149-165`: the claim side effects happen only under `if we = '0'` (a read). A write to
0x0C20_0004 is accepted and ignored: this PLIC has no "in service" state to release. The CPU keeps
`ce = '1'` for exactly one cycle per load (state `S_lecture_Mem`), so each read claims once. Like
IP_CLINT, IP_PLIC is on the course's "à ne pas modifier" list, so the PLIC tests are in
`program/sequence_tag_local` (Bug 28).

### Lesson

- A register with side effects must decode the DIRECTION, not only the address: `ce = '1'` means "the bus is talking to me", not "someone is reading me".
- Claim (a read) and complete (a write) share an address but are two different operations.
- Course memory map: `0x0C200004  Doit être lu pour acquitter la demande d'interruption en cours`
- Test with an event that arrives DURING the handler: that is where lost interrupts hide.
- Spec: course §5.2 (memory map: the claim register "doit être lu pour acquitter"); RISC-V PLIC spec, claim = read, completion = write.

---

## Bug 17 - PLIC claim and pending bits could disagree, and a long pulse gave several interrupts

### Symptom

With interrupts on, the CPU could get stuck re-entering the external-interrupt trap: meip = 1 (pending
AND enabled) but the claim register read 0, so the handler acknowledged nothing and `mret` went straight
back into the trap until the next press. Separately, the gateway was level-sensitive: a claim during a
long pulse was undone at once, so one 15-cycle pulse could be claimed twice (55 claims for 40 presses).

### How found

`bash scripts/run_autotest.sh p_plic_desync` makes a claim read land on every cycle of the press pulse
(a branch-free 37-cycle poll loop, presses 101 cycles apart; 101 is prime), and
`bash scripts/run_unit_tests.sh tb_IP_PLIC` (checks C and D). Revert the gateway: at
`vhd/IP_PLIC.vhd:175` replace `if push = '1' and push_q = '0' then` by `if push = '1' then`:
`tb_IP_PLIC` fails.

### Root cause

- `vhd/IP_PLIC.vhd:33`: the claimed ID was kept in its own register (`PLIC_claim`), next to the pending
  bits. At lines 136-153 and 162-175, a claim read set it to 0, while a press in the same cycle set
  pending again but re-armed the claim only `if PLIC_claim_q = 0`, which is false in that cycle (it
  still holds the ID being read). Result: pending = 1, claim = 0. meip (lines 178-182) came from
  pending AND enable, so nothing noticed.
- Line 162, `if push = '1'`, is level-sensitive, so a claim during a long pulse was immediately undone.

### Fix

- `vhd/IP_PLIC.vhd:95-103`: `claim_id` is COMPUTED from pending AND enable (ID 1 = UART first, then ID 2 =
  push buttons), and `meip <= '1' when claim_id /= 0`. They can never disagree, and a disabled source
  is never claimable.
- `vhd/IP_PLIC.vhd:171-180`: edge-triggered gateways (`uart_q`/`push_q`, lines 113-120). A rising edge
  sets the pending bit; this code comes after the claim, so an edge in the claim cycle wins.

### Lesson

- Never store the same fact in two registers updated under different conditions: in some corner-case cycle they WILL drift apart. Derive one from the other.
- `meip <= '1' when claim_id /= 0 else '0';  -- one fact, one source`
- An interrupt line whose pulse length you do not control must become exactly ONE event at the gateway (edge detect).
- Spec: RISC-V PLIC spec (a gateway turns each request into one pending bit; claim returns the highest-priority pending AND enabled source, or 0); course §5.2 and §5.4.

---

## Bug 18 - Push buttons and switches were used raw

### Symptom

On the board, one press could count as several: contacts bounce for a few milliseconds, which is
hundreds of thousands of cycles at 100 MHz. A pin that changes close to a clock edge can also leave a
flip-flop metastable, so different parts of the logic see different values in the same cycle. In a
PROC-level simulation with 2 bouncing presses and a 12-cycle glitch, the old design fired the PLIC push
line 7 times, and IP_PIN showed every bounce.

### How found

`bash scripts/run_unit_tests.sh tb_sync_debounce` (a glitch shorter than the debounce gives no edge; a
bouncing press or release gives exactly one; the synchronizer alone has a latency of exactly 2 edges)
and `bash scripts/run_unit_tests.sh tb_PROC_wiring` (the real PROC: glitches give no PLIC pulse, a
bouncing press gives exactly one, each of the 3 buttons reaches the PLIC, IP_PIN, IP_LED and the PLIC
see changes only on clock edges, and a button held across a reset reads 0 until a full debounce time
after it).
Revert: at `vhd/PROC.vhd:313` replace `DEBOUNCE_CYCLES => DEBOUNCE_CYCLES` by `DEBOUNCE_CYCLES => 0`:
`tb_PROC_wiring` fails.

### Root cause

`vhd/PROC.vhd:382-385`: `push_tmp <= ... push ... switch`, `push_or <= push(0) or push(1) or push(2)`,
`pppp <= push_or and not previous_push_or`. The pins went straight into IP_PIN, into the PLIC interrupt
line and (line 358) into the LED nibble select, with no flip-flop and no debounce. `previous_push_or`
came from the IP_PIN register (line 384), mixing a raw signal with a registered one.

### Fix

- New `vhd/sync_debounce.vhd`: a 2-flip-flop synchronizer (lines 51-57, with `ASYNC_REG`), then, if
  `DEBOUNCE_CYCLES > 0`, a per-bit counter (lines 63-88): an output bit changes only after its input
  has held the new level for `DEBOUNCE_CYCLES` cycles in a row.
- `vhd/PROC.vhd:15-19`: generic `DEBOUNCE_CYCLES` = 1_000_000 cycles = 10 ms at 100 MHz on the board,
  16 cycles in simulation (`val_simu` in `PKG.vhd`).
- `vhd/PROC.vhd:310-332`: `C_PUSH_SYNC` (3 buttons, debounced) and `C_SWITCH_SYNC` (4 switches,
  synchronizer only). IP_LED (`:447`), IP_PIN (`:471`) and the PLIC line (`:475-488`, with a real
  `previous_push_or` flip-flop) all use the clean signals.

### Lesson

- A button has two separate problems: it is asynchronous (timing) and it bounces (mechanics). Two flip-flops fix the first; a debounce counter fixes the second.
- Synchronize ONCE, then give the same clean copy to every user, so all the logic agrees.
- `meta_q <= din; sync_q <= meta_q;  -- ASYNC_REG on both`
- Spec: course §5.4 ("tout signal provenant de l'extérieur doit être resynchronisé par une bascule D"); AMD UG901, `ASYNC_REG`.

---

## Bug 19 - Resets released asynchronously, and the AXI side never reset

### Symptom

- `rst <= reset or not dcm_lock` was used directly as the synchronous reset of the CPU and the
  peripherals. Its release (button let go, or MMCM lock) can happen at any time relative to clk_proc, so
  some flip-flops can leave reset one cycle before others, and a state machine can start out of step
  with its datapath.
- PS_Link's `axi_rst` was tied to `'0'`: the SmartConnects, PROC_AXI and HDMI_AXI (which invert it into
  their aresetn) were never reset, even at power-up.
- While fixing this, a first version also reset the AXI side with the button. A review measured why that
  is wrong: the HDMI DDR reader restarted at the top of the frame while the raster kept running, and the
  picture stayed rolled for good. In a bench with the real HDMI_AXI, a press during line 300 rolled it by
  about 271 lines and 961 pixels; a press at line 600 gave another offset. It also reset the
  SmartConnects while the PS side could still have reads in flight.

### How found

By reading `vhd/PROC.vhd` and `config/ps_link.tcl` during the audit (`axi_rst` feeds PROC_AXI's rst and,
through a NOT, every aresetn of the block design). The button policy came from a bench with the real
HDMI_AXI, Slave and Master: a button press that also resets the AXI side leaves the picture rolled for
good. Breaking `vhd/PROC.vhd` on purpose (mutants) then showed that the first wiring bench still passed
with wrong clocks and resets, so it was rewritten. Three unit benches guard the result:

- `bash scripts/run_unit_tests.sh tb_PROC_wiring`: the real PROC, with its own clk_proc (10 ns, edges at
  x.5 ns) beside an 8 ns board clock, so a spied block or a synchronizer on the wrong clock shows at
  once. It checks that the CPU, the bus, IP_PIN, IP_LED, the PLIC and the CLINT share one rst, released
  on the 16th clk_proc edge; that rst_axi (PS_Link, HDMI) follows only the MMCM lock; that axi_clk is
  clk_proc; that PROC's MMCM is fed by the board clock and PS_Link's `hdmi_pixel_clk` is the HDMI pixel
  clock; and that a button held across a reset reads 0 during it. Of the 52 wiring mutants tried, only
  one passes: a wrong clock on the program RAM, which this bench cannot see (its header lists what it
  does not check).
- `bash scripts/run_unit_tests.sh tb_hdmi_axi_rst`: the real HDMI_simple and HDMI_AXI. It checks that
  the frames after power-up, a button press and a loss of lock (pixel clock stopped, as on the board)
  are aligned. `tb_hdmi_axi_rst_neg` runs it with the rejected policy (the button also resets the AXI
  side) and passes only if the bench's own misalignment check catches the shifted picture.
- `bash scripts/run_unit_tests.sh tb_reset_sync`: the synchronizer itself (asserted at once with no
  clock, released after exactly STAGES edges, on a rising edge).

Revert: at `vhd/PROC.vhd:296` replace `rst_axi_async <= not dcm_lock;` by
`rst_axi_async <= reset or not dcm_lock;`: `tb_PROC_wiring` fails.

### Root cause

- `vhd/PROC.vhd:250`: `rst <= reset or not dcm_lock;`, an asynchronous signal used as a synchronous reset
  everywhere.
- `vhd/PROC.vhd:454`: `axi_rst => '0',` and `vhd/PROC.vhd:476`: HDMI_simple's `rst => '0'`.

### Fix

- New `vhd/reset_sync.vhd`: a chain of `STAGES` (16) flip-flops, all preset at once by `rst_in`; a `'0'`
  shifts in on each rising edge, so `rst_out` is released on a clock edge, 16 edges later.
- `vhd/PROC.vhd:275-285`: `rst` = button or MMCM not locked, through `C_RST_SYNC`. It drives the CPU and
  the peripherals.
- `vhd/PROC.vhd:287-306`: `rst_axi` = MMCM not locked ONLY (power-up or clock loss), through its own
  `C_RST_AXI_SYNC`. It drives PS_Link's `axi_rst` (`:560`) AND HDMI_simple's `rst` (`:585`), so the
  raster can only start after the DDR reader is out of reset, and both start from the top of a frame
  (HDMI_PC also waits for `reset_mem_ack`, an empty FIFO). The button no longer touches the AXI side.
- `vhd/PROC.vhd` instantiates `reset_sync` and Bug 18's `sync_debounce` as `entity work.<name>`, so both
  must be compiled before it, in every file list that builds PROC: `config/PROC.prj:13-14` (synthesis),
  `config/tb_PROC_beh.prj:14-15` (the course's Vivado simulation), `scripts/run_sim.sh:68-69` (the GHDL
  video simulation) and the `-- deps:` line of `vhd/bench/unit/tb_PROC_wiring.vhd:1`, today the only
  unit bench that uses PROC (a new one needs the same).

### Lesson

- Assert a reset at once, but release it on a clock edge, through at least 2 flip-flops (16 here: AMD asks for at least 16 aclk cycles on AXI IP).
- Do not ask "is every block reset?" but "do the blocks that must agree restart together?": two ends of a stream aligned only by counting pixels must restart together, or not at all.
- Never reset one side of an AXI link while the other side can still have transactions in flight.
- `rst_axi_async <= not dcm_lock;  -- not the button`
- Spec: course §5.4 (external signals through flip-flops); AMD PG247 (SmartConnect), "Resets"; AMD UG949, reset synchronizers.

---

## Bug 20 - AXI VALID dropped before the handshake

### Symptom

Pixels the game writes to the DDR framebuffer could be lost, written with another store's data, or
written again and again. Against an AXI slave that is sometimes not ready, 60 CPU stores gave up to 241
AXI writes; 54 of 60 words were wrong when READY came only 90% of the time, and 59 of 60 were never
written during a long stall. The problem shows only when the bus is not instantly ready, so a quick
board test can look fine.

### How found

`bash scripts/run_unit_tests.sh tb_procaxi_rand`: a randomized bench with an AXI slave model
(`vhd/bench/unit/axi_wr_slave_model.vhd`) that raises READY at random, delays responses at random,
checks the AXI rules and compares the stream of writes with the stream of stores. The old PROC_AXI
failed all 9 scenarios (measured with a `busy = '0'` stand-in and a one-line fix without which GHDL
cannot simulate the old master: its line 424 calls `to_unsigned` on -1 when the burst length is 1;
neither is in the repository, and the revert below reproduces a failure on the current code). Revert: at `vhd/axi/PROC_AXI.vhd:298` replace `if m_axi_awready = '1' then` by
`if true then` (AWVALID dropped one cycle after it rose, ready or not): the bench fails.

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

- A store is taken when `we = '1'` and `busy = '0'` (`:222`), goes into an input register, then a
  16-entry FIFO. `busy` is 1 when the FIFO and the input register hold 16 stores (`:280`).
- The output stage (`:289-304`) raises AWVALID and WVALID together and drops each one only on its own
  READY; the address and data change only when the next write is loaded.
- BREADY is always 1 (`:342`), at most 8 writes are in flight, and a BRESP other than OKAY sets the
  sticky flag `bresp_error` (`:313`), which the simulation checks.
- The CPU waits: `vhd/CPU_PC.vhd:797-801` stays in `S_ecriture_Mem` while `mem_busy = '1'`, and
  `vhd/PROC.vhd:376` sets `mem_busy` from the block design's `ddr_busy` for DDR addresses only.
- `mem_busy` is an input added to the CPU (`vhd/CPU.vhd:39`), whose interface the course says must not
  change (annex A.2: "l'interface du composant CPU ne doit pas être modifiée"). It defaults to `'0'` in
  the entity and in the CPU component of `vhd/PKG.vhd:312`. The course's own `tb_autotest.vhd`
  instantiates the CPU through that component and leaves `mem_busy` out of its port map, so the
  component's default keeps it compiling and passing (README, "CPU interface"). The entity's default
  covers a direct `entity work.CPU` instantiation, and a component without the port, like the kit's
  `PKG.vhd`.
- Known limitation: the store size does not reach PROC_AXI, so WSTRB is always 1111 and `sb`/`sh` to
  the framebuffer write the whole word. The game only uses word stores.

Still open, on the read side: the HDMI reader `vhd/hdmi/HDMI_AXI_Master.vhd`, a course-kit file this
audit did not change, restarts the same way. On a restart (`master_start_read`), `:219-220` drop ARVALID
whether or not ARREADY came, and a read burst already accepted still delivers its data, into the next
frame. Only a loss of lock of the HDMI MMCM alone does that, and the picture then stays shifted for good
(README, "Known limitations", "HDMI-only loss of lock").

### Lesson

- On AXI, VALID is a promise: once it is high, keep it high, with the same address and data, until READY:
- `if m_axi_awready = '1' then awvalid_q <= '0'; end if;  -- no other way to drop AWVALID`
- The AW and W channels are independent and each write gets exactly one B response: never restart a bus master in the middle of a transfer.
- If the bus can be slower than the CPU, add a FIFO and a busy signal so the CPU waits; test the master against a slave that says "not ready" at random.
- An input port added to an entity that others instantiate needs a default value, in the entity and in every component declaration of it, or the instantiations that leave it out stop compiling: `mem_busy : in std_logic := '0';` (`vhd/CPU.vhd:39`, `vhd/PKG.vhd:312`).
- Spec: ARM IHI0022 (AMBA AXI), §A3.2.1 "Handshake process", §A3.3.1 "Dependencies between channel handshake signals", §A3.1.2 "Reset".

---

## Bug 21 - The picture was shifted 2 pixels to the right

### Symptom

Every line started with 2 wrong pixels: black on the first line after reset, and leftovers of the
previous line after that. The whole picture sat 2 pixels to the right, and the last 2 pixels of each
line were never shown in their place.

### How found

`bash scripts/run_unit_tests.sh tb_hdmi_align` runs the real HDMI_AXI and HDMI_simple with a
cycle-accurate model of the standard FIFO, holding a framebuffer where each colour encodes (x, y). It
TMDS-decodes every video character and compares it with the expected pixel. Old code: columns 0 and 1
of line 0 were black and column k showed pixel k-2 (922,888 errors). Reverting only one of the two
halves of the fix still leaves a 1-pixel shift. Revert: at `vhd/hdmi/HDMI_PO.vhd:326` replace
`data_type_d` by `data_type_q`: the bench fails. Its check 4 also resets the HDMI side in the middle of
a line while the FIFO holds data, which tests the `reset_mem` term of HDMI_AXI's pixel reset.

### Root cause

Two 1-cycle slips add up:

1. `vhd/hdmi/HDMI_AXI.vhd:321` and `:338-339`: the FIFO is a *standard* FIFO
   (`config/ps_link.tcl:313`, `Performance_Options {Standard_FIFO}`): its dout shows a word only the
   cycle AFTER rd_en. The code read the next word when the even pixel was taken and meanwhile showed half
   of the OLD word, so a stale pixel came out first. `valid <= not fifo_empty` also said "ready" before
   the word was in dout.
2. `vhd/hdmi/HDMI_PO.vhd:222-225`: the pixel was requested (ack) when `data_type_q = DATA_VIDEO`. But
   r/g/b go through the `video_q` register and are encoded one cycle after they are sampled, so the first
   character of each line showed whatever was on r/g/b one cycle before the first ack.

### Fix

- `vhd/hdmi/HDMI_AXI.vhd:324-372` reads one word ahead: `word_ok` means "dout holds a word whose 2
  pixels are not both shown yet". It reads a new word when none is held, or in the cycle the odd pixel
  is taken. The even pixel is now the low half, bits 31..0, the first one in memory (AXI is
  little-endian; the old code showed bits 63..32 first), at `:337`. `valid <= word_ok` (`:372`), and
  there are no reads during reset (`:345`, `pix_rst`, which is `reset_mem` alone since Bug 27).
- `vhd/hdmi/HDMI_PO.vhd:322-328` raises ack from `data_type_d`, one cycle before
  `data_type_q = DATA_VIDEO`, gated by valid and reset.

### Lesson

- A standard FIFO is not "show-ahead": dout is valid one cycle AFTER rd_en (first-word-fall-through mode is the one that shows the data early).
- If the consumer needs the data before it acknowledges, add a prefetch flag (`word_ok`).
- In a pipeline, raise the request one stage BEFORE the register the data goes through:
- `if data_type_d = DATA_VIDEO and valid = '1' then ack <= '1'; end if;  -- not data_type_q`
- Spec: AMD PG057 (FIFO Generator), standard read operation vs first-word fall-through; HDMI 1.4b §5.2.2 (video data period).

---

## Bug 22 - The 8th preamble character had the wrong CTL

### Symptom

Before every video line and every data island, the last (8th) preamble character carried CTL = 0000
instead of 0001 (video) or 0101 (data island). HDMI needs 8 identical preamble characters, so a strict
receiver can miss the start of a video period or of a data island.

### How found

`bash scripts/run_unit_tests.sh tb_hdmi_stream`: its sink model counts the run of identical control
characters just before each guard band. Old code: all 721 video preambles and both data-island
preambles failed (PREAMBLE = 723). Revert: at `vhd/hdmi/HDMI_PO.vhd:289-290` replace `ctl_q` by
`cmd.ctl` (both lines): the bench fails.

### Root cause

`vhd/hdmi/HDMI_PO.vhd:219-220`: the output mux is selected by `data_type_q`, which is registered (one
cycle late), but the CTL bits came from `cmd.ctl`, which is not. In the cycle after the last preamble
character, `data_type_q` still says `DATA_CONTROL` while HDMI_PC is already in the guard state with
ctl = 0000: 7 good characters, then 1 with CTL = 0000.

### Fix

`vhd/hdmi/HDMI_PO.vhd:80` declares `ctl_q`; line 166 registers `ctl_q <= cmd.ctl` on the same edge as
`data_type_q` (reset value at line 158); lines 289-290 use `ctl_q`. Still open: hsync/vsync are not
registered either, so they lead the data by one character (porches of 109/221 characters instead of
110/220). This is a known, pre-existing issue, left for a follow-up (see the TODO at
`vhd/bench/unit/tb_hdmi_stream.vhd:120-127`).

### Lesson

- Everything that describes the SAME output character must go through the SAME number of flip-flops.
- If one field of a command is registered, register the others too:
- `data_type_q <= data_type_d;  ctl_q <= cmd.ctl;  -- same edge, same delay`
- Spec: HDMI 1.4b §5.2.1.1 "Preamble" (8 identical control characters: CTL0..3 = 1,0,0,0 before video, 1,0,1,0 before a data island).

---

## Bug 23 - The AVI InfoFrame was unreadable

### Symptom

The receiver read the header as `8B 06 01 C1` instead of `82 02 0D` + ECC. Every BCH check failed and the
bytes did not sum to 0, so the AVI InfoFrame (colour space, aspect ratio, VIC) was thrown away and the
TV had to guess the format.

### How found

`bash scripts/run_unit_tests.sh tb_hdmi_stream` rebuilds the packet from its 32 TERC4 characters,
recomputes the checksum and divides every codeword by g(x) = x^8 + x^7 + x^6 + 1, independently of the
encoder. Old code: INFOFRAME = 46 errors. Revert: at `vhd/hdmi/HDMI_PO.vhd:247` write
`AVI_HEADER <= AVI_HB(0) & AVI_HB(1) & AVI_HB(2) & AVI_HB(3);`: the bench fails.

### Root cause

Three mistakes in `vhd/hdmi/HDMI_PO.vhd`:

1. Line 181: `AVI_HEADER <= AVI_HB(0) & AVI_HB(1) & AVI_HB(2) & AVI_HB(3)` puts HB0 in bits 31..24, but
   bit k goes out on character k, so the ECC byte went out first and HB0 last.
2. Line 133: `step <= countdown_max_q - countdown_q` follows HDMI_PC's CURRENT state, while the output
   follows `data_type_q`, one cycle later, so the characters went out as 1, 2, ..., 31, 0.
3. Hard-coded check bytes, none valid for the bytes actually sent: line 170 PB0 (checksum) = 0x42,
   should be 0x2C; line 167 header ECC = 0x17, should be 0xE4; lines 173 and 175 subpacket 0/1 ECC =
   0x35 / 0xE3, should be 0xBF / 0x17.

### Fix

- `vhd/hdmi/HDMI_PO.vhd:85-112` adds the functions `bch_ecc` and `avi_checksum`; lines 213-235 compute
  the check bytes from the real AVI fields and register them.
- Line 247 sends the header in order: `AVI_HB(3) & AVI_HB(2) & AVI_HB(1) & AVI_HB(0)` (HB0 first).
- A character counter `avi_char_q` follows `data_type_q` and drives `step` (lines 52, 159, 167-172, 181).
- `vhd/hdmi/HDMI_pkg.vhd:107-120`: the record no longer claims bar data. `B = "11"` told the TV to use
  four bar positions (30, 751, 370, 1651) that mean nothing for this picture; now `B = "00"` and the
  bars are 0. The check bytes follow by themselves, since they are computed (PB0 0x33, subpacket 0 ECC
  0x6F); `tb_hdmi_stream` checks the new bytes against an independent Python model.

### Lesson

- In `a & b & c & d`, `a` lands in the MOST significant bits: build the vector so that bit k is what goes out k-th.
- Never hard-code a checksum: compute it with a function (free in hardware when the data is constant).
- BCH ECC sent LSB first is a CRC-8 shift register: `fb := ecc(0) xor bit; ecc := '0' & ecc(7 downto 1); if fb = '1' then ecc := ecc xor "10000011"; end if;`
- Spec: HDMI 1.4b §5.2.3.4-5.2.3.5 (packet construction, BCH ECC with G(x) = 1 + x^6 + x^7 + x^8) and §5.3.5 (checksum: HB0 + HB1 + HB2 + PB0..PBn = 0 mod 256); CEA-861-D §6.4 (AVI InfoFrame).

---

## Bug 24 - The HDMI reset was released asynchronously

### Symptom

After a reset, or when the HDMI clock generator locked, the output could stay without a picture. If
the release landed just before a pixel_clk edge, HDMI_PC could leave reset one cycle before HDMI_PO.
The first countdown load was then lost and no video came out for about 2^32 cycles, about 58 s at
74.25 MHz. The OSERDESE2 serializers could also leave reset on different edges. It happens at random,
and plain RTL simulation cannot show it.

### How found

`bash scripts/run_unit_tests.sh tb_hdmi_reset` releases rst at 6 phases of pixel_clk, two of them less
than 0.5 ns before an edge, with a small wrapper around HDMI_PO that models a flip-flop missing a
release that close to the edge. It checks that assertion is immediate, that the release happens on a
pixel_clk edge at least 2 edges after rst, and that video starts within one frame. Old code: 14 errors.
Revert: at `vhd/hdmi/HDMI_simple.vhd:86` replace `rst_controller <= rst_sync;` by
`rst_controller <= rst_async;`: the bench fails.

### Root cause

`vhd/hdmi/HDMI_simple.vhd:57`: `rst_controller <= rst or (not dcm_lock)`. Both inputs are asynchronous
to pixel_clk, but this net is a SYNCHRONOUS reset for HDMI_PC, HDMI_PO and the TMDS encoders, and it
drives the OSERDESE2 reset. HDMI_PC moves to its next state only when `status.countdown = 1`
(`vhd/hdmi/HDMI_PC.vhd:49`); if HDMI_PO is still in reset on the edge where HDMI_PC asks it to load the
countdown, the countdown runs 0, -1, -2, ... and comes back to 1 only after 2^32 cycles.

### Fix

`vhd/hdmi/HDMI_simple.vhd:54-86` adds a 2-flip-flop reset synchronizer in the pixel_clk domain:
asynchronous assert, synchronous release, `ASYNC_REG`, initial value 1. `rst_controller <= rst_sync`
(line 86) now drives HDMI_Controller (HDMI_PC, HDMI_PO, encoders, OSERDESE2) and, through it, reset_mem.
Since Bug 19, its `rst` input is `rst_axi` (power-up and clock loss only).

Bug 27 adds the timing exceptions for this synchronizer and for the other reset crossings.

### Lesson

- Assert a reset whenever you like, but RELEASE it synchronously, in the clock domain that uses it.
- Pass any asynchronous source (button, MMCM lock, another clock domain) through at least 2 flip-flops of the destination clock:
- `if arst = '1' then r <= "11"; elsif rising_edge(clk) then r <= r(0) & '0'; end if;  rst <= r(1);`
- Spec: AMD UG471 (7 Series SelectIO), OSERDESE2 reset released synchronously to CLKDIV; AMD UG949, reset synchronizers; AMD UG901, `ASYNC_REG`.

---

## Bug 25 - Game over kept the old game's counters

### Symptom

After a game over, the new game could show the WIN screen while aliens were still alive. Example: shoot
one alien, lose, and in the next game the WIN screen comes after only 4 hits, with one alien still on
screen.

### How found

`bash scripts/invaders_host/run.sh` builds `program/invaders/invaders.c` for the host (no RISC-V tools,
GHDL or board needed), with the hardware registers replaced by plain variables and the fire button
held, and plays 200,000 loop iterations in about 2 seconds. It exits 1 if a WIN screen appears while
aliens are still alive. Current code: 8,333 game overs, 0 wins, exit 0. Old code:
`git show 7f5f6ea:program/invaders/invaders.c > /tmp/invaders_old.c`, then
`bash scripts/invaders_host/run.sh /tmp/invaders_old.c`: 8,333 game overs and 2,777 wins, every one
with aliens still alive, exit 1. Revert: at `program/invaders/invaders.c:221` replace `goto init;` by
`initialize();`: 1,398 WIN screens with 4 aliens still alive, exit 1.

### Root cause

`program/invaders/invaders.c:207`: the game-over branch called `initialize()`. That resets the objects
(positions, alive flags) but not `main`'s local variables `n_aliens`, `alien_state` and `edge_reached`,
which are set only under the `init:` label (lines 142-149). After one hit and a game over, `n_aliens`
stayed 4 while 5 aliens came back, so the win test (`n_aliens == 0`) fired after only 4 hits.

### Fix

`program/invaders/invaders.c:215-221`: game over now does `goto init`, like the win path already did,
so every counter restarts.

### Lesson

- "Restart" must reset ALL the state, not only the part you see: keep the reset of each piece of state in one place and always go through it.
- `goto init;  /* not just initialize(): n_aliens, alien_state, edge_reached too */`
- Spec: none (game logic); same idea as Bug 15: state left out of the reset path.

---

## Bug 26 - Alien 6 started off screen in the simulation layout

### Symptom

In the GHDL video simulation (320x240), on the first frame, alien 6 was drawn whole at the left edge,
one pixel row too low: its cell x = 10 is past the last column (MAX_X = 9), so its pixels wrapped onto
the next line. From its first move on, the clamp (`invaders.c:197-198`) put it at x = 9.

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

`program/invaders/invaders.c:378`: `object[i].x = 2 + (i - 5) * 4`, so the second line is at x = 2 and 6,
centred under the first line (x = 1, 4, 7), as in the 720p layout.

### Lesson

- Check that initial positions satisfy the same limits the game logic enforces later (here 0 <= x <= MAX_X).
- A clamp that runs only when the object moves does not fix its first frame.
- `2 + (6 - 4) * 4 = 10 > MAX_X = 9`  (alien 6, old formula)
- Spec: none (game logic).

---

## Bug 27 - Reset crossings between the AXI and pixel clocks had no synchronizer and no timing exception

### Symptom

Nothing shows in simulation. In Vivado, the timing report would show failing paths between clk_proc
(100 MHz, also the AXI clock) and the HDMI pixel clock (74.256 MHz): both come from MMCMs fed by the board
clock, so Vivado times every path between them as if the clocks were synchronous, and the tightest
launch-to-capture gap is about 20 ps (computed from the clock ratio, 499/672; Vivado was not run). One
of the crossings also had a single flip-flop, so a metastable value could reach the DDR reader.

### How found

A review of every signal that crosses between the two clocks; no simulation can show a missing
synchronizer, because RTL simulation has no metastability. Three crossings, all live since Bug 19's
`rst_axi` drives HDMI_simple and PS_Link's `axi_rst`:

1. `rst_axi` (a clk_proc flip-flop) reaches the asynchronous preset of HDMI_simple's reset synchronizer,
   which Vivado times as a recovery check against the pixel clock;
2. `rst_axi`, inverted in the block design into `s00_axi_aresetn`, reset HDMI_AXI's pixel-side logic
   (`pix_rst`) with no synchronizer;
3. `reset_mem` (pixel clock) was sampled by one flip-flop on the AXI clock (`master_start_read`).

After the next Vivado build, `report_clock_interaction` and `report_cdc` must agree (README checklist).

### Root cause

`vhd/hdmi/HDMI_AXI.vhd:326` reset a pixel-clock process with `s00_axi_aresetn`, an AXI-clock signal;
`vhd/hdmi/HDMI_AXI_Slave.vhd:242` used `reset_mem` straight from the pixel clock; and
`config/PROC_xc7z010clg400-1.xdc:10` was the only timing constraint (one `create_clock`, no exception).
Crossings 1 and 2 came with Bug 19: in the old design `axi_rst` and HDMI_simple's `rst` were tied to
'0'. Crossing 3 was older: `reset_mem` came straight from the HDMI MMCM's lock output and the debug
buttons, with no clock at all, and a single flip-flop sampled it.

### Fix

- `vhd/hdmi/HDMI_AXI.vhd:339-345`: `pix_rst <= reset_mem`, the FIFO's own reset, on the pixel clock.
  `s00_axi_aresetn` is never low on its own anyway: PROC drives it and HDMI_simple's reset from the same
  `rst_axi`.
- `vhd/hdmi/HDMI_AXI_Slave.vhd:149-158` and `:251-255`: two flip-flops (ASYNC_REG) on the AXI clock
  before `reset_mem` is used. The reader restarts 2 cycles later, which is harmless.
- `config/PROC_xc7z010clg400-1.xdc:149-164`: false paths to the two presets of HDMI_simple's reset
  synchronizer and to the first flip-flop of the new one. There is no blanket `set_clock_groups`: it
  would also override the FIFO generator's own constraints.
- All five HDMI benches and `tb_PROC_wiring` still pass.

### Lesson

- Every signal that crosses clocks needs a synchronizer (2 flip-flops, ASYNC_REG) or a safe structure (an asynchronous FIFO, a reset synchronizer), and a timing exception on its first stage.
- Two MMCMs fed by one oscillator give related clocks: the tool times paths between them unless you say they are asynchronous.
- `set_false_path -to [get_pins -hier -filter {NAME =~ *HDMI_AXI_Slave_inst/reset_mem_meta_reg/D}]`
- Spec: AMD UG903 (timing exceptions), UG906 (`report_cdc`, `report_clock_interaction`), UG949 (clock-domain crossing).

---

## Bug 28 - Tests listed for the course's grader depended on this repository's own files and choices

### Symptom

`program/sequence_tag` is what the course's grader reads (annex A.2.2): it runs those tests on the
staff's processors, which are mutants of their corrected design, to measure how good the tests are. A
test that fails on the corrected design fails on every mutant and measures nothing. Yet:

- 11 of the listed tests failed with the course kit's `tb_autotest.vhd`, `IP_CLINT.vhd` and
  `IP_PLIC.vhd` in place of this repository's, and the staff's design uses the kit's.
- 2 more passed there but check choices the course text leaves open, so a corrected design that chose
  otherwise fails them: `csr_unknown` (Bug 9) and `c_mcause_window` (Bug 11).
- `mcause_irq` failed for the same reason as `c_mcause_window`, but only because it read mcause after
  its own store had cleared the interrupt.

The tests of Bugs 11 to 13 (mret_mpie, mcause_notrap, fence) had the same problem.

A later review found two more tests that leaned on this CPU: `mret_mie` (Bug 12) read mstatus bit 7
without writing it first, so it expected this CPU's reset value, 0, and `mcause_mie0` (Bug 11) relied
on MIE being 0 at reset. The course gives no reset value for any CSR, and `CPU_CSR.vhd` is one of the
two components (with `CPU_CND.vhd`) that each team adds itself (§3.2), so the staff's corrected design
may reset mstatus differently. On a copy of this CPU that resets mstatus to 0x80, the old `mret_mie`
FAILED with `pout expect : 0x00000108  get : 0x00000188`; on one that resets MIE to 1, the old
`mcause_mie0` FAILED with `pout expect : 0x00000080  get : 0xBAD00000` (it took the trap it checks
against).

### How found

Final review, in two passes. The first put the course kit's three files (as they were at `7f5f6ea`) in
a separate worktree, with its own cache, and ran each list there. With today's lists:

```bash
git worktree add ../cep-kit HEAD && cd ../cep-kit
for f in vhd/bench/tb_autotest.vhd vhd/IP_CLINT.vhd vhd/IP_PLIC.vhd; do git show 7f5f6ea:$f > $f; done
export CEP_TMP_DIR=$(mktemp -d)/.CEPcache
TAG_LISTS=program/sequence_tag bash scripts/run_autotest.sh        # Total: 65, Passed: 65
TAG_LISTS=program/sequence_tag_local bash scripts/run_autotest.sh  # Total: 14, Passed: 3
```

The 3 local tests that pass there are `fence`, `csr_unknown` and `c_mcause_window`: the kit's files do
not change the CPU, and those tests check choices this CPU makes. The second pass compared the tests with
the course text, and tried a CPU that registers irq, as §5.4 asks ("Le signal de demande d'interruption
irq doit passer par un registre"), with the registered irq feeding both the mcause enable and `it`, as
figure 5 wires them. To repeat it, in the same worktree, change `vhd/CPU_CSR.vhd` (line numbers before
the edit):

1. declare `signal irq_q : std_logic := '0';` with the other signals (`:59-65`);
2. add `irq_q <= irq;` to the clocked process `csr_register_clock` (`:69-88`);
3. use `irq_q` in place of `irq` in `if irq = '1' then` (`:105`, the mcause enable) and in
   `it <= irq AND mstatus_q(3);` (`:183`).

Then `TAG_LISTS=program/sequence_tag bash scripts/run_autotest.sh` passes all 65 tests, and
`bash scripts/run_autotest.sh c_mcause_window` fails. The script hides the simulator's output; the
`pout expect` lines are in `$CEP_TMP_DIR/sim/c_mcause_window/test_default.test`:

- `c_mcause_window` fails with `pout expect : 0x00000000  get : 0x00000005`: five handlers read
  mcause = 0. When irq falls, `irq_q` is still '1' for one cycle and copies the cause input, already 0.
- the old `mcause_irq` failed with `pout expect : 0x00000001  get : 0x00000000`.

Registering the cause in the same stage as irq (`cause_q <= mcause` next to `irq_q <= irq`, and
`mcause_d <= cause_q`) keeps the two in step: with that change, `c_mcause_window` and the old
`mcause_irq` pass. Remove the worktree when done: `cd - && git worktree remove --force ../cep-kit`.

### Root cause

The 11 tests check this audit's own changes: to IP_CLINT and IP_PLIC (Bugs 14 to 17), which are on the
course's "à ne pas modifier" list (annex C.1), and to the bench's DDR test device (Bug 20).
`csr_unknown` checks a reading of the text: annex F.3 lists six CSRs and says nothing about the others.
`c_mcause_window` checks that mcause is written in step with the cause it copies, a timing the course
text does not pin: figure 5 draws irq straight to the mcause enable, and §5.4 asks for a register on irq
without saying whether the cause gets one too. All were listed in `program/sequence_tag` like every
other test, as if that file only fed the local suite.

### Fix

- `program/sequence_tag` keeps the 65 tests that pass on this CPU with the course kit's files and whose
  expected values follow from the course text. `program/sequence_tag_local` lists the 14 others, grouped
  by reason, and each of those tests says why in its second line.
- `program/autotest/mcause_irq.s:28` reads mcause before the store at `:30` disarms the timer, so the
  test passes on both CPUs and stays in the course's list.
- `program/autotest/mret_mie.s:12` and `program/autotest/mcause_mie0.s:10` clear mstatus first
  (`csrrw x0, mstatus, x0`). Both now pass on this CPU, with the kit's three files, and on the copy that
  resets mstatus to 0x80 (`mret_mie`) or MIE to 1 (`mcause_mie0`).
- `scripts/run_autotest.sh` reads both lists, so the local suite, CI and the mutation tool still run all
  79 tests. A listed tag that matches no test now stops the run (exit 2) instead of being dropped.
- `config/autotest.mk:26-34` (the course's flow, `make autotest`) joins the tags into one
  case-insensitive pattern, `#\s*TAG\s*=\s*ADD|#\s*TAG\s*=\s*ANDI|...`, with no end anchor, so a tag
  also selects every TAG that starts with it. Expanded with GNU make 4.4, it selects exactly the 65
  course tests: no local test gets in through a prefix.

### Not covered: the other direction

The grader also runs the staff's own tests whose TAG starts with a tag of `program/sequence_tag` (IT,
MRET and others) on this design, and it may build them with this repository's `vhd/IP_CLINT.vhd` and
`vhd/IP_PLIC.vhd`: the course's `config/tb_autotest_beh.prj:8-9` compiles them, and annex A.2 says only
the VHDL files in `vhd/` (with `program/autotest` and `program/sequence_tag`) are analysed. A staff test
written for the kit's peripherals then fails here if it:

- checks mcause values: the kit gives 0x80000800 and 0x80000080, this repository 0x8000000B and
  0x80000007 (Bug 14);
- relies on the timer interrupt being pending from boot (Bug 15);
- counts handler runs per push-button pulse: 2 with the kit's PLIC, 1 here (Bug 17);
- acknowledges by writing the claim register: here the request stays pending, the handler runs again
  and again, and the test times out (Bug 16).

The final review checked each case with a short test written for the kit's files: it passes there and
fails here. Those changes fix real bugs on the board, so the trade-off is the repository owner's call.
One way out: keep the kit's two files in `vhd/` for the grader, and use this repository's versions for
the board build only.

### Lesson

- Know who reads a file: `program/sequence_tag` is the grader's input, not only your suite's list.
- A test you hand to someone else must pass on their reference design; tests of your own extensions stay in your own list.
- The same holds for a choice the spec leaves open: a test that checks it assumes the reference made the same choice.
- A test must not rely on a reset value the spec does not give: that value is the implementer's choice, so set the state first (`csrrw x0, mstatus, x0`).
- Watch prefix matches: with an unanchored pattern, the tag `MCAUSE` would also select `mcause_timer`.
- Spec: course annex A.2.2 (validation flow), annex C.1 (files not to modify), annex F.3 (CSRs) and §5.4 (irq register).

---

## Bug 29 - run_sim.sh counted frame markers as pixel writes

### Symptom

`scripts/run_sim.sh` ends with a summary of `sim/vram_writes.txt`, the log of the video simulation
(Bug 26 shows how to run it). The summary was wrong in two ways, and so was the header:

- every frame marker counted as a pixel write: on a 5 ms run the count was 13129, but the log held
  13128 writes and one line `FRAME_TICK 0`;
- a run shorter than 4 ms, with no marker yet, printed its frame count on two lines:
  `Done. 2619 pixel writes, 0` and then `0 frame ticks.`;
- the header promised "~25 game frames at 50 MHz" for the default 50 ms, but the simulation writes one
  marker every 4 ms, so 12. Its "50 MHz" was right: `vhd/bench/tb_video_dump.vhd:69` drives a 20 ns
  clock, and the MMCM model of `vhd/sim/unisim_mock.vhd:142` passes it through unchanged. This
  simulation is the only one at 50 MHz: the board runs the CPU at 100 MHz (Bug 30), and so do the
  autotest bench and the unit benches that contain the CPU, with their 10 ns clocks.

### How found

The final review read the two counters and ran them on the logs of a 1 ms and a 5 ms run (the numbers
above). Both effects also show without GHDL:

```bash
printf '00001000 0000ffff\nFRAME_TICK 1\n' | grep -c '^[0-9a-fA-F]'   # 2: the marker counts as a write
grep -c '^FRAME_TICK' /dev/null || echo 0                             # prints 0, then 0 again
```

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

`scripts/run_sim.sh:118-126`:

- a write is 8 hex digits and a space: `grep -cE '^[0-9a-fA-F]{8} '`;
- `|| true` keeps grep's own `0` without adding one, and `${NWRITES:-0}` covers a missing file, for
  which grep prints nothing;
- the header (`:13-14`) says 12 markers, about 13 frames.

A first version of this fix removed the `|| echo 0` and put nothing in its place. Under `set -e`
(`:16`), a run with no marker then stopped with exit status 1 right after a good simulation, before its
summary. The final review caught that too.

### Lesson

- `grep -c` exits with status 1 when it counts 0. Under `set -e`, `X=$(grep -c ...)` stops the script, and `X=$(grep -c ... || echo 0)` holds two lines. Write `X=$(grep -c ... || true)`, then `${X:-0}` for a missing file.
- Match the whole format of a record, not just its first character: a marker or a header that starts like the data is counted with it.
- `printf 'FRAME_TICK 1\n' | grep -c '^[0-9a-fA-F]'   # 1: "F" is a hex digit`
- Spec: POSIX `grep` (exit status 1 means no line was selected; `-c` still writes the count); bash manual, `set -e`.

---

## Bug 30 - The documentation described a different processor

### Symptom

At `7f5f6ea`, ARCHITECTURE.md described a processor that is not the one in `vhd/`. A reader who trusted
it would compute timer delays for half the real clock, look for pipeline hazards that cannot happen,
program PLIC registers at addresses that nothing decodes, and expect `mret` to copy MIE back from an
MPIE bit that this CPU does not have (its bit 7 is a plain read/write bit).

| ARCHITECTURE.md at `7f5f6ea` | The code (today's line numbers) |
|---|---|
| Clock 50 MHz (`:3`, `:158`, `:184`) | 100 MHz on the board: the MMCM multiplies the 125 MHz board clock by 8 and divides it by 10 (`vhd/PROC.vhd:255-257`). Only the GHDL video simulation runs at 50 MHz: its bench drives 20 ns, and the MMCM model passes that clock through (Bug 29) |
| A "2-stage pipeline" (`:29`, `:184`) | No pipeline: a multi-cycle state machine runs one instruction at a time, through `S_Fetch`, `S_Decode` and the instruction's own states. The only overlap: some instructions send the next fetch address in their last state (e.g. `S_Lui`, `vhd/CPU_PC.vhd:358`); the others go through `S_Pre_Fetch` first |
| 37 states (`:57`) | 53 states in `State_type` (`vhd/CPU_PC.vhd:26`) |
| MRET does `MIE ← MPIE`, and mstatus has MPIE at bit 7 (`:117`, `:135`) | MRET sets MIE to 1, as the course asks, and bit 7 is a plain read/write bit (`vhd/CPU_CSR.vhd:133-135`, Bug 12). The code at `7f5f6ea` did the same |
| 640×480 at 60 Hz, 25 MHz pixel clock (`:158`) | 1280×720 at 60 Hz: VIC 4 (`vhd/hdmi/HDMI_pkg.vhd:114`), which `vhd/hdmi/VIC_Interpreter.vhd:62-64` turns into 1280 × 720 |
| PLIC registers at base +0x00, +0x04 and +0x08 (`:123`) | pending at 0x0C00_1000, enable at 0x0C00_2000, claim at 0x0C20_0004 (`vhd/IP_PLIC.vhd:135`, `:142`, `:149`) |
| Write the claim register back, which "prevents interrupt loss" (`:124`, `:189`) | Today's PLIC accepts that write and ignores it (`vhd/IP_PLIC.vhd:154-158`); the kit's also acknowledged on it, which lost presses (Bug 16) |
| The `mutant` generic does "systematic fault injection" (`:190`) | Nothing reads it: it is only declared and passed down. The course keeps it so that the staff can build buggy versions ("mutants") of their corrected processor, which score the students' tests (annex A.2.2) |

### How found

The audit compared each number in the documentation with the code. The first command prints the old
lines; the others read today's code:

```bash
git show 7f5f6ea:ARCHITECTURE.md | cat -n | sed -n '3p;29p;57p;117p;123,124p;135p;158p;184p;189,190p'
grep -n -e CLKFBOUT_MULT_F -e CLKOUT0_DIVIDE_F vhd/PROC.vhd                          # 8.0 and 10.0
awk '/type State_type is/,/\);/' vhd/CPU_PC.vhd | grep -o 'S_[A-Za-z0-9_]*' | wc -l  # 53
grep -n 'x"0C' vhd/IP_PLIC.vhd                                     # 0C00_1000, 0C00_2000, 0C20_0004
grep -rn mutant vhd                                                # declarations and generic maps only
```

### Root cause

`ARCHITECTURE.md:3`, `:29`, `:57`, `:117`, `:123-124`, `:135`, `:158`, `:184`, `:189` and `:190`.
Nothing ties that file to the code: no build step and no test reads it, so a wrong number fails nowhere.
The MRET and PLIC lines describe the general RISC-V design (an MPIE bit; a handler that completes an
interrupt by writing its ID back), not the course's, where `mret` sets MIE to 1 (annex F.4) and reading
the claim register acknowledges (§5.2, "Doit être lu pour acquitter").

### Fix

`ARCHITECTURE.md`: the clock at `:3`, the key specs at `:33`, the state machine at `:61-62`, MRET and
mstatus at `:152` and `:196`, the PLIC registers and protocol at `:165-177`, the video mode at `:255`,
and the design table at `:284` (no pipeline), `:289` (claim on read) and `:295` (the `mutant` generic:
kept for the course's interface, unused here).

### Lesson

- Derive each number in the docs from the code, and say where it comes from: "100 MHz (MMCM × 8 / 10)" can be checked, a bare "50 MHz" cannot.
- Wrong docs turn into wrong code: on the board, `mtime` counts 100 MHz clk_proc cycles (`vhd/IP_CLINT.vhd:120`), so a delay computed for 50 MHz lasts half as long.
- `125 MHz × 8 / 10 = 100 MHz   -- CLKFBOUT_MULT_F => 8.0, CLKOUT0_DIVIDE_F => 10.0`
- Spec: AMD UG472 v1.14 (7 Series FPGAs Clocking Resources), Equation 3-2: F_OUT = F_CLKIN × M / (D × O), with M = CLKFBOUT_MULT_F, D = DIVCLK_DIVIDE (default 1, Table 3-7) and O = CLKOUT_DIVIDE; course annex A.2.2 (the `mutant` generic), annex F.4 (`mret`) and §5.2 (memory map).
