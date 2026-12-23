# TAG = csrrsi
# CSRRSI rd, csr, uimm : rd <- old value of csr, then csr <- csr OR uimm.
# uimm is a 5-bit zero-extended immediate held in the rs1 field. The write is
# skipped only when uimm = 0; rd = x0 does NOT skip it.
# The registers named by the uimm values (x20, x28, x8) hold other values, so
# a CPU that uses register rs1 instead of the immediate is caught too.
# Only mtvec and mepc are used, with values whose two low bits are 0.
    .text
    li     x1, 0x12345600      # bits 2..4 clear, so the uimm bits show up
    li     x20, 0x0000ABC0
    li     x28, 0x0000DEF0
    li     x8,  0x00000F00
    csrrw  x0,  mtvec, x1      # start value: mtvec = 12345600
    csrrsi x31, mtvec, 0x14    # old: 12345600, mtvec = 12345614
    csrrsi x31, mtvec, 0x1C    # old: 12345614, mtvec = 1234561C (bits 2 and 4 stay set)
    csrrsi x31, mtvec, 0       # uimm = 0: reads 1234561C
    csrrsi x31, mtvec, 0       # uimm = 0 left mtvec unchanged: 1234561C (here a write of
                               # the same value would be invisible; the no-write rule matters
                               # for CSRs with side effects or read-only CSRs)
    csrrw  x0,  mtvec, x1      # back to 12345600
    csrrsi x0,  mtvec, 0x08    # rd = x0 still writes: mtvec = 12345608
    csrrsi x31, mtvec, 0       # 12345608
    # mepc
    csrrw  x0,  mepc, x0       # mepc = 0
    csrrsi x31, mepc, 0x1C     # old: 00000000, mepc = 0000001C
    csrrsi x31, mepc, 0x08     # old: 0000001C, bit 3 already set: mepc unchanged
    csrrsi x31, mepc, 0        # 0000001C
    csrrsi x31, mtvec, 0       # 12345608: the mepc writes left mtvec alone
done:
    j      done
    # max_cycle 300
    # pout_start
    # 12345600
    # 12345614
    # 1234561C
    # 1234561C
    # 12345608
    # 00000000
    # 0000001C
    # 0000001C
    # 12345608
    # pout_end
