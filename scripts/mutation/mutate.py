#!/usr/bin/env python3
"""Mutant table of run_mutants.sh, and the code that applies one mutant.

mutate.py --list | --table           all mutant IDs | ID, suite, file, description
mutate.py --suite ID | --desc ID     one field of a mutant
mutate.py --check [DIR]              do all mutants apply to DIR (default: this repo)?
mutate.py ID DIR                     apply a mutant to the copy of the repo in DIR

Exit status: 0 done, 1 usage error, 2 unknown ID or mutant not applied.
"""

import os
import re
import sys

AUTOTEST = "autotest"
# PROC_AXI is not in the autotest bench: unit benches check it
AXI_BENCHES = "tb_procaxi_rand tb_proc_axi_cpu"

# (ID, file, state, regex, replacement, description, suite)
# The regex must match exactly once: in the branch "when <state> =>" of the CPU_PC
# state machine, or in the whole file if state is None. If it does not, the VHDL
# has changed: update the regex. Do not match comments, they change more often.
# fmt: off
MUTANTS = [
    # CPU control (CPU_PC): one wrong command in one state
    ("M01", "vhd/CPU_PC.vhd", "S_Add", r"ALU_op <= ALU_plus", "ALU_op <= ALU_minus", "ADD computes SUB", AUTOTEST),
    ("M02", "vhd/CPU_PC.vhd", "S_Sub", r"ALU_op <= ALU_minus", "ALU_op <= ALU_plus", "SUB computes ADD", AUTOTEST),
    ("M03", "vhd/CPU_PC.vhd", "S_Addi", r"ALU_op <= ALU_plus", "ALU_op <= ALU_minus", "ADDI subtracts", AUTOTEST),
    ("M04", "vhd/CPU_PC.vhd", "S_Andi", r"LOGICAL_op <= LOGICAL_and", "LOGICAL_op <= LOGICAL_or", "ANDI computes OR", AUTOTEST),
    ("M05", "vhd/CPU_PC.vhd", "S_Ori", r"LOGICAL_op <= LOGICAL_or", "LOGICAL_op <= LOGICAL_xor", "ORI computes XOR", AUTOTEST),
    ("M06", "vhd/CPU_PC.vhd", "S_Xori", r"LOGICAL_op <= LOGICAL_xor", "LOGICAL_op <= LOGICAL_or", "XORI computes OR", AUTOTEST),
    ("M07", "vhd/CPU_PC.vhd", "S_Xor", r"LOGICAL_op <= LOGICAL_xor", "LOGICAL_op <= LOGICAL_or", "XOR computes OR", AUTOTEST),
    ("M08", "vhd/CPU_PC.vhd", "S_And", r"LOGICAL_op <= LOGICAL_and", "LOGICAL_op <= LOGICAL_or", "AND computes OR", AUTOTEST),
    ("M09", "vhd/CPU_PC.vhd", "S_Srl", r"SHIFTER_op <= SHIFT_rl", "SHIFTER_op <= SHIFT_ra", "SRL is arithmetic", AUTOTEST),
    ("M10", "vhd/CPU_PC.vhd", "S_Srli", r"SHIFTER_op <= SHIFT_rl", "SHIFTER_op <= SHIFT_ra", "SRLI is arithmetic", AUTOTEST),
    ("M11", "vhd/CPU_PC.vhd", "S_Sra", r"SHIFTER_op <= SHIFT_ra", "SHIFTER_op <= SHIFT_rl", "SRA is logical", AUTOTEST),
    ("M12", "vhd/CPU_PC.vhd", "S_Sll", r"SHIFTER_Y_sel <= SHIFTER_Y_rs2", "SHIFTER_Y_sel <= SHIFTER_Y_ir_sh", "SLL shifts by the rs2 field (register number), not rs2's value", AUTOTEST),
    ("M13", "vhd/CPU_PC.vhd", "S_Jal", r"PC_X_sel <= PC_X_pc", "PC_X_sel <= PC_X_cst_x00", "JAL link value = 4", AUTOTEST),
    ("M14", "vhd/CPU_PC.vhd", "S_Jalr", r"PC_X_sel <= PC_X_pc", "PC_X_sel <= PC_X_cst_x00", "JALR link value = 4", AUTOTEST),
    ("M15", "vhd/CPU_PC.vhd", "S_Auipc", r"PC_X_sel <= PC_X_pc", "PC_X_sel <= PC_X_cst_x00", "AUIPC behaves like LUI", AUTOTEST),
    ("M16", "vhd/CPU_PC.vhd", "S_Csrrs", r"CSR_WRITE_mode <= WRITE_mode_set", "CSR_WRITE_mode <= WRITE_mode_simple", "CSRRS overwrites (acts as CSRRW)", AUTOTEST),
    ("M17", "vhd/CPU_PC.vhd", "S_Csrrc", r"CSR_WRITE_mode <= WRITE_mode_clear", "CSR_WRITE_mode <= WRITE_mode_set", "CSRRC sets bits (acts as CSRRS)", AUTOTEST),
    ("M18", "vhd/CPU_PC.vhd", "S_Csrrwi", r"TO_CSR_sel <= TO_CSR_from_imm", "TO_CSR_sel <= TO_CSR_from_rs1", "CSRRWI writes register rs1 instead of uimm", AUTOTEST),
    ("M19", "vhd/CPU_PC.vhd", "S_Csrrsi", r"CSR_WRITE_mode <= WRITE_mode_set", "CSR_WRITE_mode <= WRITE_mode_clear", "CSRRSI clears bits", AUTOTEST),
    ("M20", "vhd/CPU_PC.vhd", "S_Csrrci", r"CSR_WRITE_mode <= WRITE_mode_clear", "CSR_WRITE_mode <= WRITE_mode_simple", "CSRRCI overwrites", AUTOTEST),
    ("M21", "vhd/CPU_PC.vhd", "S_Mret", r"cmd\.cs\.MSTATUS_mie_set <= '1';", "null;", "MRET does not re-enable interrupts", AUTOTEST),
    ("M22", "vhd/CPU_PC.vhd", "S_IT", r"cmd\.cs\.MSTATUS_mie_reset <= '1';", "null;", "trap entry does not disable interrupts", AUTOTEST),
    # branch / SLT condition unit (CPU_CND)
    ("M30", "vhd/CPU_CND.vhd", None, r"ext_logic <= \(not IR\(12\) and not IR\(6\)\)", "ext_logic <= (not IR(6))", "SLTU/SLTIU compare signed", AUTOTEST),
    ("M31", "vhd/CPU_CND.vhd", None, r"or \(IR\(6\) and not IR\(13\)\);", "or (IR(6));", "BLTU/BGEU compare signed", AUTOTEST),
    ("M32", "vhd/CPU_CND.vhd", None, r"jcond <= \(\(IR\(12\) xor z\)", "jcond <= ((z)", "BNE behaves like BEQ", AUTOTEST),
    ("M33", "vhd/CPU_CND.vhd", None, r"or \(\(IR\(12\) xor s\) and IR\(14\)\);", "or ((IR(12) xor (s or z)) and IR(14));", "BLT taken / BGE not taken when equal", AUTOTEST),
    # datapath (CPU_PO)
    ("M40", "vhd/CPU_PO.vhd", None, r"PC_d <= ALU_res\(31 downto 1\) & '0';", "PC_d <= ALU_res;", "JALR does not clear target bit 0", AUTOTEST),
    ("M41", "vhd/CPU_PO.vhd", None, r"RF_q\(0\) <= w32_zero;", "null;", "x0 not hardwired to zero", AUTOTEST),
    ("M42", "vhd/CPU_PO.vhd", None, r"immI <= \(31 downto 11 => IR_q\(31\) \)", "immI <= (31 downto 11 => '0' )", "I-immediate zero-extended", AUTOTEST),
    ("M43", "vhd/CPU_PO.vhd", None, r"\(31 downto 11 => IR_q\(31\) \) & IR_q\(30 downto 25\)", "(31 downto 11 => '0' ) & IR_q(30 downto 25)", "S-immediate (store offset) zero-extended", AUTOTEST),
    ("M44", "vhd/CPU_PO.vhd", None, r"\(31 downto 12 => IR_q\(31\) \) & IR_q\(7\)", "(31 downto 12 => IR_q(31) ) & '0'", "B-immediate bit 11 dropped", AUTOTEST),
    ("M45", "vhd/CPU_PO.vhd", None, r"& IR_q\(19 downto 12\)\s*& IR_q\(20\)", "& IR_q(19 downto 12) & '0'", "J-immediate bit 11 dropped", AUTOTEST),
    ("M46", "vhd/CPU_PO.vhd", None, r"sign_bit := mem_datain\(7\) and RF_SIGN_enable;", "sign_bit := '0';", "LB byte 0 not sign-extended", AUTOTEST),
    ("M47", "vhd/CPU_PO.vhd", None, r"sign_bit := mem_datain\(15\) and RF_SIGN_enable;(\s*res\(7 downto 0\))", r"sign_bit := '0';\1", "LB byte 1 not sign-extended", AUTOTEST),
    ("M48", "vhd/CPU_PO.vhd", None, r"res\(15 downto 0\)  := mem_datain\(31 downto 16\);", "res(15 downto 0)  := mem_datain(15 downto 0);", "LH/LHU at offset 2 read the low half", AUTOTEST),
    ("M49", "vhd/CPU_PO.vhd", None, r"RF_value <= \(31 downto 1 => '0'\) & SLT;", "RF_value <= (31 downto 1 => '0') & '1';", "SLT* always returns 1", AUTOTEST),
    # CSR unit (CPU_CSR)
    ("M50", "vhd/CPU_CSR.vhd", None, r"it    <= irq AND mstatus_q\(3\);", "it    <= irq;", "interrupts ignore mstatus.MIE", AUTOTEST),
    ("M51", "vhd/CPU_CSR.vhd", None, r"mcause_d <= mcause;", "null;", "mcause never written", AUTOTEST),
    ("M52", "vhd/CPU_CSR.vhd", None, r"mepc_d <= CSR_write\(pc, mepc_q", "mepc_d <= CSR_write(pc + 4, mepc_q", "trap saves PC+4 in mepc", AUTOTEST),
    ("M53", "vhd/CPU_CSR.vhd", None, r"mie_d <= CSR_write\(TO_CSR, mie_q, cmd\.CSR_WRITE_mode\);", "null;", "mie CSR never written", AUTOTEST),
    # program memory (RAM32)
    ("M60", "vhd/RAM32.vhd", None, r"DATA_tmp\( 15 downto 8 \) <= di\( 7 downto 0 \);", "DATA_tmp( 15 downto 8 ) <= di( 15 downto 8 );", "SB to byte 1 stores the wrong byte", AUTOTEST),
    ("M61", "vhd/RAM32.vhd", None, r"DATA_tmp\( 31 downto 16 \) <= di\( 15 downto 0 \);", "DATA_tmp( 31 downto 16 ) <= di( 31 downto 16 );", "SH to offset 2 stores the wrong half", AUTOTEST),
    # decode and CSR fixes (BUGBUSTER Bugs 7, 8, 9, 11-13)
    ("M70", "vhd/CPU_CSR.vhd", None, r"mstatus_d\(3\) <= '1';", "mstatus_d(3) <= mstatus_q(7);", "MRET copies MIE from bit 7 (RISC-V MPIE) instead of setting it (course F.4)", AUTOTEST),
    ("M71", "vhd/CPU_CSR.vhd", None, r"mstatus_d\(3\) <= '0';", "mstatus_d(7) <= mstatus_q(3); mstatus_d(3) <= '0';", "trap entry also saves MIE into bit 7 (RISC-V MPIE, not the course)", AUTOTEST),
    ("M72", "vhd/CPU_PC.vhd", "S_Decode", r"state_d <= S_Pre_Fetch;", "state_d <= S_Error;", "FENCE restarts the program", AUTOTEST),
    ("M73", "vhd/CPU_PC.vhd", None, r'or csr = x"344";', 'or csr = x"342";', "CSR whitelist misses mip (0x344)", AUTOTEST),
    ("M74", "vhd/CPU_CSR.vhd", None, r"if irq = '1' then", "if irq = '1' and mstatus_q(3) = '1' then", "mcause written only while MIE = 1, not on every irq (course §3.2.2)", AUTOTEST),
    ("M75", "vhd/CPU_PC.vhd", "S_Decode", r'(= "0001111" then.*\s+)if status\.IR\(14 downto 12\) = "000" then', r"\1if true then", "FENCE decode ignores funct3 (FENCE.I runs as a no-op)", AUTOTEST),
    ("M76", "vhd/CPU_PC.vhd", "S_Decode", r'if status\.IR = x"30200073" then', 'if status.IR(31 downto 20) = x"302" then', "MRET matched on funct12 only (rd/rs1 fields ignored)", AUTOTEST),
    ("M77", "vhd/CPU_PC.vhd", "S_Decode", r'if status\.IR = x"30200073" then', 'if true then', "every SYSTEM funct3=000 word runs as MRET (Bug 7 reverted)", AUTOTEST),
    ("M78", "vhd/CPU_PC.vhd", "S_Decode", r"elsif not CSR_implemented\(status\.IR\(31 downto 20\)\) then", "elsif false then", "unknown CSRs accepted again, read mepc (Bug 9 reverted)", AUTOTEST),
    ("M79", "vhd/CPU_PC.vhd", "S_Decode", r"(state_d <= S_Bgeu;\s*else\s*(?:--.*\s*)*)state_d <= S_Error;", r"\1null;", "reserved branch funct3 010/011 hangs again (Bug 8 reverted)", AUTOTEST),
    # store back-pressure (mem_busy) in S_ecriture_Mem (Bug 20)
    ("M80", "vhd/CPU_PC.vhd", "S_ecriture_Mem", r"if mem_busy = '1' then", "if false then", "store ignores mem_busy (issued while the DDR store FIFO is full: lost)", AUTOTEST),
    ("M81", "vhd/CPU_PC.vhd", "S_ecriture_Mem", r"state_d <= S_ecriture_Mem;", "cmd.mem_ce <= '1'; cmd.mem_we <= '1'; state_d <= S_ecriture_Mem;", "store offered on every cycle while mem_busy = 1 (then once more when it falls)", AUTOTEST),
    ("M82", "vhd/CPU_PC.vhd", "S_lecture_Mem", r"cmd\.mem_ce <= '1';\s*cmd\.mem_we <= '0';\s*state_d <= S_charger_Mem;", "cmd.mem_we <= '0'; if mem_busy = '1' then state_d <= S_lecture_Mem; else cmd.mem_ce <= '1'; state_d <= S_charger_Mem; end if;", "loads wait for mem_busy too", AUTOTEST),
    ("M83", "vhd/CPU_PC.vhd", "S_ecriture_Mem", r"if mem_busy = '1' then", "if mem_busy = '1' and status.IT then state_d <= S_IT; elsif mem_busy = '1' then", "interrupt taken while a store waits (the store is dropped)", AUTOTEST),
    # trap entry / MRET / FENCE details
    ("M84", "vhd/CPU_CSR.vhd", None, r"mstatus_d\(3\) <= '1';", "mstatus_d(3) <= '1'; mstatus_d(7) <= '1';", "MRET also sets bit 7 (RISC-V MPIE <- 1, not the course)", AUTOTEST),
    ("M85", "vhd/CPU_CSR.vhd", None, r"mcause_d <= mcause;", "mcause_d <= mcause; else mcause_d <= (others => '0');", "mcause follows irq: cleared as soon as irq falls (the handler can read 0)", AUTOTEST),
    ("M86", "vhd/CPU_PC.vhd", "S_Decode", r"cmd\.PC_we <= '1';(\s*state_d <= S_Pre_Fetch;)", r"null;\1", "FENCE does not advance the PC (runs forever)", AUTOTEST),
    # PLIC (IP_PLIC)
    ("M90", "vhd/IP_PLIC.vhd", None, r"if we = '0' then", "if true then", "a WRITE to claim/complete acknowledges too (Bug 16 reverted)", AUTOTEST),
    ("M91", "vhd/IP_PLIC.vhd", None, r"elsif claim_id = ID_PUSH then", "end if; if ( PLIC_pending_q(ID_PUSH) and PLIC_enable_q(ID_PUSH) ) = '1' then", "one claim read acknowledges two sources (UART claimed: a pending button is cleared too)", AUTOTEST),
    ("M92", "vhd/IP_PLIC.vhd", None, r"PLIC_pending_d\(ID_PUSH\) <= '0';", "null;", "claiming the button does not clear its pending bit", AUTOTEST),
    ("M93", "vhd/IP_PLIC.vhd", None, r"if push = '1' and push_q = '0' then", "if push = '1' then", "level-triggered gateway: pending set on every cycle the button line is high", AUTOTEST),
    # CLINT (IP_CLINT)
    ("M94", "vhd/IP_CLINT.vhd", None, r'constant MCAUSE_MEI : w32 := x"8000_000B" ;', 'constant MCAUSE_MEI : w32 := x"8000_0800" ;', "external interrupt mcause back to a one-hot bit (0x80000800, not code 11)", AUTOTEST),
    ("M95", "vhd/IP_CLINT.vhd", None, r"mtimecmp_q  <= \( others => '1' \);", "mtimecmp_q  <= ( others => '0' );", "mtimecmp resets to 0: timer interrupt pending from boot", AUTOTEST),
    ("M96", "vhd/IP_CLINT.vhd", None, r"if mtime_q < mtimecmp_q then", "if mtime_q <= mtimecmp_q then", "timer compare off by one: MTIP when mtime > mtimecmp, not >=", AUTOTEST),
    ("M97", "vhd/IP_CLINT.vhd", None, r"if \( mie\(11\) and mip\(11\) \) = '1' then", "if ( mie(11) and mip(11) ) = '1' and ( mie(7) and mip(7) ) = '0' then", "timer interrupt wins over external when both are pending (priority swapped)", AUTOTEST),
    # DDR store master (vhd/axi/PROC_AXI.vhd): not in the autotest bench
    ("MA1", "vhd/axi/PROC_AXI.vhd", None, r"busy <= full_q;", "busy <= '0';", "PROC_AXI never sets busy (stores offered to a full FIFO are lost)", AXI_BENCHES),
    ("MA2", "vhd/axi/PROC_AXI.vhd", None, r"if m_axi_awready = '1' then", "if true then", "AWVALID dropped after one cycle, before AWREADY", AXI_BENCHES),
    ("MA3", "vhd/axi/PROC_AXI.vhd", None, r" and outstanding < MAX_OUTSTANDING", "", "no bound on writes in flight", AXI_BENCHES),
    ("MA4", "vhd/axi/PROC_AXI.vhd", None, r" and \(not wvalid_q or m_axi_wready\);", ";", "next write loaded while W is still waiting for WREADY", AXI_BENCHES),
    ("MA5", "vhd/axi/PROC_AXI.vhd", None, r"if n = FIFO_DEPTH or \(n = FIFO_DEPTH-1 and accept = '1'\) then", "if n = FIFO_DEPTH then", "busy ignores the store in the input register (FIFO can overflow)", AXI_BENCHES),
    ("MA6", "vhd/axi/PROC_AXI.vhd", None, r"resize\(unsigned\(C_M_AXI_TARGET_SLAVE_BASE_ADDR\), C_M_AXI_ADDR_WIDTH\)\s*\+ ", "", "base address not added to AWADDR", AXI_BENCHES),
]
# fmt: on


def apply(mutant, root, write=True):
    """Apply a mutant to the tree at root; return None, or why it does not apply."""
    _, name, state, regex, replacement, _, _ = mutant
    path = os.path.join(root, name)
    if not os.path.isfile(path):
        return f"file {name} not found"
    with open(path, encoding="utf-8") as f:
        src = f.read()
    start, end = 0, len(src)
    if state:
        branch = re.search(
            rf"when\s+{state}\s*=>.*?(?=\n\s*when\s+(?:S_\w+|others)\s*=>|\Z)",
            src,
            re.DOTALL,
        )
        if not branch:
            return f"state {state} not found in {name}"
        start, end = branch.span()
    block, n = re.subn(regex, replacement, src[start:end])
    if n != 1:
        where = f"state {state} of {name}" if state else name
        return f"pattern found {n} times in {where} (expected exactly 1)"
    if block == src[start:end]:
        return "replacement changes nothing"
    if write:
        with open(path, "w", encoding="utf-8") as f:
            f.write(src[:start] + block + src[end:])
    return None


def check(root):
    bad = 0
    for mutant in MUTANTS:
        why = apply(mutant, root, write=False)
        if why:
            bad += 1
            print(f"{mutant[0]} NOT_APPLIED: {why}")
    print(f"{len(MUTANTS) - bad} of {len(MUTANTS)} mutants apply exactly once")
    return 2 if bad else 0


def main(args):
    if args == ["--list"]:
        for mutant in MUTANTS:
            print(mutant[0])
        return 0
    if args == ["--table"]:
        for ident, name, _, _, _, description, suite in MUTANTS:
            print(f"{ident:<4} | {suite:<31} | {name:<20} | {description}")
        return 0
    if args[:1] == ["--check"] and len(args) <= 2:
        repo = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
        return check(args[1] if len(args) == 2 else repo)
    if len(args) != 2 or (
        args[0].startswith("-") and args[0] not in ("--suite", "--desc")
    ):
        print(
            "usage: mutate.py --list | --table | --check [DIR] | --suite ID | --desc ID | ID DIR",
            file=sys.stderr,
        )
        return 1

    ident = args[1] if args[0].startswith("-") else args[0]
    mutant = next((m for m in MUTANTS if m[0] == ident), None)
    if not mutant:
        print(f"unknown mutant {ident}")
        return 2
    description, suite = mutant[5:]
    if args[0] == "--suite":
        print(suite)
        return 0
    why = None if args[0] == "--desc" else apply(mutant, args[1])
    print(why or description)
    return 2 if why else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
