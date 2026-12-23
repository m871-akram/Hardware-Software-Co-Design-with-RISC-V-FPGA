# TAG = csr_unknown
# Listed in program/sequence_tag_local: the course does not say what a CSR instruction does with a CSR number annex F.3 does not list; restarting (section 3.1) is this repo's reading, and a processor that ignores it fails here.
# This CPU has six CSRs (course appendix F.3): mstatus 0x300, mie 0x304,
# mtvec 0x305, mepc 0x341, mcause 0x342 and mip 0x344. A CSR instruction that
# names any other CSR is unimplemented: it must restart the program at 0x1000
# (§3.1) and write nothing (neither rd nor a CSR).
# Old bug: an unknown CSR silently read mepc and dropped the write.
#
# Registers survive a restart (S_Error/S_Init only reload PC), so x10 counts
# the passes. Pass k writes k to x31, then runs check k:
#   check 0   : the six real CSRs must NOT restart       -> 5AFE0000
#   check 1-6 : one unknown CSR each, one per CSR instruction form, each must
#               restart. rd = x31, so a wrongly executed read shows up as an
#               extra x31 value (00BAD000 is mepc, what the old CPU returned)
#   check 7   : every unknown CSR restarted              -> 600D0000
# A check that does not restart falls into 'escaped'      -> E5C00000
    .text
start:
    addi  x31, x10, 0           # pass number: 0, 1, 2, ...
    lui   x1, 0xBAD
    csrrw x0, mepc, x1          # mepc = 00BAD000
    addi  x11, x10, 0           # x11 = check to run in this pass
    addi  x10, x10, 1           # the next pass runs the next check
    beq   x11, x0, check0
    addi  x11, x11, -1
    beq   x11, x0, check1
    addi  x11, x11, -1
    beq   x11, x0, check2
    addi  x11, x11, -1
    beq   x11, x0, check3
    addi  x11, x11, -1
    beq   x11, x0, check4
    addi  x11, x11, -1
    beq   x11, x0, check5
    addi  x11, x11, -1
    beq   x11, x0, check6
    lui   x31, 0x600D0          # check 7: all six unknown CSRs restarted
    j     .

check0:                         # the six real CSRs, rd != x0, no write
    csrrs  x5, mstatus, x0
    csrrs  x5, mie, x0
    csrrs  x5, mtvec, x0
    csrrs  x5, mepc, x0
    csrrs  x5, mcause, x0
    csrrs  x5, mip, x0
    csrrsi x5, mcause, 0        # the immediate forms too (uimm = 0: no write)
    csrrci x5, mip, 0
    lui   x31, 0x5AFE0          # 5AFE0000: no restart so far
    j     start                 # next pass, without a restart

check1:
    csrrw  x31, 0x340, x5       # mscratch (one bit away from mepc 0x341)
    j      escaped
check2:
    csrrs  x31, 0xF14, x0       # mhartid
    j      escaped
check3:
    csrrc  x31, 0x343, x5       # mtval (between mcause 0x342 and mip 0x344)
    j      escaped
check4:
    csrrwi x31, 0x301, 5        # misa (one bit away from mstatus 0x300)
    j      escaped
check5:
    csrrsi x31, 0x744, 1        # same low byte as mip (0x344)
    j      escaped
check6:
    csrrci x31, 0xB05, 1        # mhpmcounter5 (same low byte as mtvec 0x305)
    j      escaped
escaped:
    lui    x31, 0xE5C00
    j      .

    # max_cycle 2000
    # pout_start
    # 00000000
    # 5AFE0000
    # 00000001
    # 00000002
    # 00000003
    # 00000004
    # 00000005
    # 00000006
    # 00000007
    # 600D0000
    # pout_end
