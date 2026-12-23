# TAG = jal_far
# Offset bit 11 sits apart in a JAL, in instruction bit 20. Two jumps have it
# set: one forward by more than 2 KiB, one backward by 8 bytes.
# The gap is filled with "lui x31, 0xBAD", so a wrong landing fails at once.
    .text
    lui   x31, 0x1             # 00001000: start marker
    la    x2, link1            # address the link register must receive
    jal   x1, far              # forward jump of about 0x844 bytes
link1:
    .rept 0x210                # 0x840 bytes of "lui x31, 0xBAD"
    lui   x31, 0xBAD
    .endr
far:
    sub   x31, x1, x2          # 00000000: link = address after the JAL
    j     fwd                  # short forward jump
back:
    lui   x31, 0x600D0         # 600D0000: reached through the backward jump
done:
    j     done
fwd:
    j     back                 # backward jump, offset -8
    # max_cycle 300
    # pout_start
    # 00001000
    # 00000000
    # 600D0000
    # pout_end
