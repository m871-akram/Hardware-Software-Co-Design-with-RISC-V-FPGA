# On utilise désormais objdump -s pour se faciliter la vie
# Contenu de la section .text :
#  1000 930f0000 930f7000 930fc0ff 93004000  ......p.......@.
#  1010 938f0000 938f3000 938fd0ff 1301c0ff  ......0.........
#  1020 930f3100 930fd1ff 9301f07f 938f1100  ..1.............
#  1030 13020080 930ff2ff 13030001 930f0301  ................
#  1040 930300ff 938f03ff 37040080 1304f4ff  ........7.......
#  1050 930f1400 9304f0ff 938f1400 938f2403  ..............$.
#  1060 eff05ffa                             .._.
# Contenu de la section .data :
#  1064 78563412 cacaefbe adde0000 00000000  xV4.............
#  1074 00000000 0000                        ......
#
# Each data line is: a space, the address, a space, then 1 to 4 groups of
# hex bytes separated by ONE space (the last group of a section may hold
# 2, 4 or 6 digits), then at least TWO spaces and the ASCII column.
# The ASCII column is not data, but it can contain words that look like hex
# ("10", "face", "12345678"), so it must be cut off before parsing: the hex
# area ends at the first double space.
#
# Output, per section: "@<word address>", one 32-bit word per line, then the
# FFFFFFFF end marker that the memory loaders expect.

function swapbytes(drow) {
    return substr(drow, 7, 2) substr(drow, 5, 2) substr(drow, 3, 2) substr(drow, 1, 2)
}

# POSIX-compatible hex string to integer (replaces gawk's strtonum)
function hex2int(h,    i, c, v) {
    v = 0
    h = tolower(h)
    for (i = 1; i <= length(h); i++) {
        c = substr(h, i, 1)
        v = v * 16 + index("0123456789abcdef", c) - 1
    }
    return v
}

# Stop with an error: no partial .mem must look valid
function fail(msg) {
    print("objtomem.awk: line " NR ": " msg) > "/dev/stderr"
    failed = 1
    exit 1
}

function writemem(addr, section,    i) {
    printf("@%08x\n", addr) # Adresse formatée
    # On a aligné sur un multiple de 8, let's go
    for (i = 1; i < length(section); i += 8) {
        print(substr(section, i, 8));
    }
    print "FFFFFFFF" # Balise de fin de section (constante)
}

BEGIN {
    # Anchored: exactly 8 hex digits, nothing before or after
    HEX8 = "^[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]$"
}

# Ligne donnant l'info de la section
# Toujours trouvée avant le reste
/^Contenu|^Contents/ {
    if (content) {
        writemem(start_addr, content)
    }
    # En toute logique on pourrait mettre là le nom de section, mais
    # ça dépend de la locale, donc pour l'instant on laisse tomber
    seen_section = 1
    in_section = 1
    first_line = 1
    last_was_partial = 0
    content = ""
    next
}

# Data line: leading blank, address, blank (the "file format" header line
# starts with the file name, which may begin with hex letters: "add.elf")
in_section && /^[ \t]+[0-9a-f]+[ \t]/ {
    addr = hex2int($1)
    if (first_line) {
        # Section start must be word aligned: the .mem holds whole words
        if (addr % 4 != 0) {
            fail(sprintf("section starts at 0x%x, not a multiple of 4", addr))
        }
        start_addr = addr / 4
        next_addr = addr
        first_line = 0
    }
    if (addr != next_addr || last_was_partial) {
        fail(sprintf("unexpected address 0x%x (expected 0x%x)", addr, next_addr))
    }

    # Keep only the hex area: drop the address, then cut at the first
    # double space, where the ASCII column begins
    hex = $0
    sub(/^[ \t]+[0-9a-f]+ /, "", hex)
    cut = index(hex, "  ")
    if (cut > 0) {
        hex = substr(hex, 1, cut - 1)
    }
    n = split(hex, word, " ")
    if (n < 1 || n > 4) {
        fail("expected 1 to 4 hex words, got " n)
    }

    for (i = 1; i <= n; i++) {
        v = word[i]
        if (v !~ HEX8) {
            # Only the last word of a section may be short: 2, 4 or 6 digits
            if (i < n || v !~ /^[0-9a-f]+$/ || length(v) % 2 != 0 || length(v) > 8) {
                fail("bad hex word '" v "'")
            }
            last_was_partial = 1
            while (length(v) < 8) {
                v = v "00"
            }
        }
        content = content swapbytes(v)
        next_addr += 4
    }
}

END {
    if (failed) {
        exit 1
    }
    # No section at all: empty or foreign input, typically an objdump that
    # failed. In "objdump ... | awk -f objtomem.awk > x.mem" the pipeline's
    # status is awk's (no pipefail), so awk must fail here, otherwise make
    # keeps an empty .mem as if the build had worked.
    if (!seen_section) {
        print("objtomem.awk: no section found in objdump output") > "/dev/stderr"
        exit 1
    }
    if (content) {
        writemem(start_addr, content)
    }
}
