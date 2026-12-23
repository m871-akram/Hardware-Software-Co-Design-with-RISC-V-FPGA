# TAG = csrrwi
# CSRRWI rd, csr, uimm : rd <- old value of csr, then csr <- uimm.
# uimm is a 5-bit immediate (0..31), zero-extended, stored in the rs1 field.
# The CSR is always written, even when uimm = 0.
# The registers NAMED by the uimm values (x20 for 0x14, x28 for 0x1C, x8 for
# 0x08, x16 for 0x10) hold other values: a CPU that writes register rs1
# instead of the immediate is caught.
# Only mtvec and mepc are used, with values whose two low bits are 0.
    .text
    li     x1, 0x12345678
    li     x20, 0x0000ABC0
    li     x28, 0x0000DEF0
    li     x8,  0x00000F00
    li     x16, 0x0000DE00
    csrrw  x0,  mtvec, x1      # start value: mtvec = 12345678
    csrrwi x31, mtvec, 0x14    # old: 12345678, mtvec = 00000014
    csrrwi x31, mtvec, 0x1C    # old: 00000014, mtvec = 0000001C (bit 4 set, still positive)
    csrrwi x31, mtvec, 0       # old: 0000001C, mtvec = 0 (uimm = 0 still writes)
    csrrwi x31, mtvec, 0x08    # old: 00000000 (proves the zero write), mtvec = 00000008
    csrrwi x0,  mtvec, 0x10    # rd = x0: write only, mtvec = 00000010
    csrrs  x31, mtvec, x0      # 00000010
    # mepc
    csrrw  x0,  mepc, x1       # mepc = 12345678
    csrrwi x31, mepc, 0x1C     # old: 12345678, mepc = 0000001C
    csrrwi x31, mepc, 0x14     # old: 0000001C, mepc = 00000014
    csrrs  x31, mepc, x0       # 00000014
    csrrs  x31, mtvec, x0      # 00000010: the mepc writes left mtvec alone
done:
    j      done
    # max_cycle 300
    # pout_start
    # 12345678
    # 00000014
    # 0000001C
    # 00000000
    # 00000010
    # 12345678
    # 0000001C
    # 00000014
    # 00000010
    # pout_end
