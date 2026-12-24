# Testing

| Command | What it runs |
|---|---|
| `bash scripts/run_autotest.sh` | every test of the two lists below, in GHDL; redraws the README's badges (`badges/`) |
| `bash scripts/run_autotest.sh add` | one test, `program/autotest/add.s` |
| `TAG_LISTS=program/sequence_tag bash scripts/run_autotest.sh` | the course's list only |
| `bash scripts/run_unit_tests.sh [tb_IP_PLIC]` | the VHDL benches of `vhd/bench/unit/`, or one of them |
| `bash scripts/mutation/run_mutants.sh [-j 3] [M01]` | the mutants of `scripts/mutation/mutate.py`, or one of them (needs `rsync`) |
| `bash scripts/invaders_host/run.sh` | the game's logic on the host, with no RISC-V tools or GHDL |

Each script's header has its options, and the format of a bench. On every push, CI runs the tests and the benches,
checks that each mutant still applies to the VHDL, and plays the game on the host; the logs, with the expected and
obtained values of each test, are the run's `test-logs` artifact. `make autotest` is the course's Vivado flow and
reads only the course's list. `make -f config/compile_RISCV.mk clean` empties the build cache (`make clean` does too,
but its last step needs Vivado).

## Writing a test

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

Writes to `x31` are compared, in order, with the values between `pout_start` and `pout_end`. The run stops at the last
expected value, so a write after it is never seen. `max_cycle` is the timeout. Numbers between `# irq_start` and
`# irq_end` press the push button: each one is a delay in clock cycles after the previous press. Pick inputs where a
wrong operation gives a different answer: SUB, OR and XOR do not give the values above, but all of them pass a test
that adds 0. Keep a program under 8 KB, because `tb_autotest.vhd` decodes the RAM only up to `0x2FFF`.

A test runs in the full suite only if its TAG is in one of two lists:

- `program/sequence_tag` is the grader's input: the course runs those tests on its own processors (annex A.2.2). A
  test belongs there only if the course text gives its expected values and it passes with the course kit's
  `tb_autotest.vhd`, `IP_CLINT.vhd` and `IP_PLIC.vhd`. Comments in this file may hold only letters, digits and
  spaces, because `config/autotest.mk` strips nothing else.
- `program/sequence_tag_local` is for the others: tests that need this repository's versions of those three files,
  and tests of cases the course leaves open.

A listed TAG that matches no test stops the run. BUGBUSTER Bug 28 explains the two lists, and what can go wrong when
the staff's tests run with this repository's `IP_CLINT.vhd` and `IP_PLIC.vhd`.

## Adding an instruction

1. Add the control signal values it needs to `vhd/PKG.vhd`.
2. Decode it in state `S_Decode` of `vhd/CPU_PC.vhd` and add its states. Every decode chain ends with
   `else state_d <= S_Error;`.
3. Add its operation to `vhd/CPU_PO.vhd`.
4. Write `program/autotest/<insn>.s` and list its TAG. For a badge, add its image to the
   README: the next full run draws it.
