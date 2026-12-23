
# Program to compile & run
PROG ?= lui

# Par défault on n'embarque pas de libraries (cas des autotests et mutants)
# On peut embarquer libfemto pour un programme donné en passant LIB=libfemto en ligne de commande (cas des programmes comme riscv_invader)
LIB ?=

# Main rule
all: mem_files

# A failed recipe must not leave a half-written target (e.g. a truncated .mem)
.DELETE_ON_ERROR:

#regles pour creer les repertoires utiles
include config/directory.mk

# Log level
VERB ?= 0
LOG_FILE := $(abspath $(LOG))
include config/quiet.mk

VERBOSE :=-intstyle xflow # mettre xflow ou silent

## RISCV Toolchain (TOOLCHAIN_DIR: see config/directory.mk)
PREFIX        := riscv64-unknown-elf-

AS            := $(TOOLCHAIN_DIR)/$(PREFIX)as
CC            := $(TOOLCHAIN_DIR)/$(PREFIX)gcc
LD            := $(TOOLCHAIN_DIR)/$(PREFIX)ld
OBJDUMP       := $(TOOLCHAIN_DIR)/$(PREFIX)objdump

## Flags
# RV32I + Zicsr is all the CPU implements: with these flags, an instruction it
# cannot run is a build error, not a silent restart at 0x1000.
RV_ARCH       := -march=rv32i_zicsr -mabi=ilp32

ASFLAGS       := $(RV_ARCH) -Ienv/common/rv32

CFLAGS        := -Os $(RV_ARCH) -mcmodel=medany -ffunction-sections -fdata-sections -g
# -DLIBFEMTO tells the C code that crt.o provides _start (see invaders.c).
LIBFEMTO_INC  := $(LIBFEMTO_DIR)/../include
CFLAGS_FEMTO  := -I$(LIBFEMTO_INC) -I$(LIBFEMTO_INC)/arch/riscv -DENV_FPGA=1 -DLIBFEMTO=1

LDFLAGS       :=
# The link goes through gcc: without $(RV_ARCH) it would assume rv64 (lp64)
# and pick the 64-bit libgcc, so the 32-bit objects could not be linked.
LDFLAGS_FEMTO := $(RV_ARCH) -nodefaultlibs -nostartfiles -nostdlib -static -Wl,--nmagic -Wl,--gc-sections -L$(LIBFEMTO_DIR) -L$(LIBFEMTO_DIR)/cep_riscv
# ld has no -march: -m elf32lriscv selects the 32-bit RISC-V target explicitly
LDFLAGS_ASM   := -m elf32lriscv -b elf32-littleriscv

ODFLAGS := --section=.text
ODFLAGS += --section=.data
ODFLAGS += --section=.rodata
ODFLAGS += --section=.sdata
ODFLAGS += --section=.bss
ODFLAGS += --section=.irq_vec
ODFLAGS += -s

# Linker scripts
LDS_FEMTO := config/libfemto.ld
LDS_ASM   := config/link.ld

# Selection des flags, outils et linker script on fonction de si on utilise libfemto ou non
ifeq ($(LIB),libfemto)
  # libs    := $(femtolibs)
  LDS     := $(LDS_FEMTO)
  CFLAGS  += $(CFLAGS_FEMTO)
  LDFLAGS += $(LDFLAGS_FEMTO) -T $(LDS)
  LD      := $(CC) # avec libfemto on link avec le frontend gcc et non directement avec ld
  FEMTO_CHECK := check_libfemto
else
  libs    :=
  LDS     := $(LDS_ASM)
  LDFLAGS += $(LDFLAGS_ASM) -T $(LDS)
endif

OBTOMEM := bin/objtomem.awk

# make compares file dates only: a changed flag or toolchain path must rebuild
# the programs, not reuse the cache.
BUILD_DEPS := config/compile_RISCV.mk config/directory.mk $(wildcard config/local.mk)

# Pas de fichier .s à la racine
ifneq ($(wildcard *.s),)
  $(error Merci de ranger vos .s dans le répertoire '$(SRC_DIR)/')
endif

# Fichier PROG.s bien présent dans program/
#SRC :=
#SRC += $(wildcard $(SRC_DIR)/*.s)
#SRC += $(wildcard $(SRC_DIR)/*.c)
#SRC += $(wildcard $(SRC_DIR)/*.elf)
#SRC += $(wildcard $(SRC_DIR)/*/*.s)
#SRC += $(wildcard $(SRC_DIR)/*/*.c)


#ifeq ($(filter $(PROG), $(basename $(notdir $(SRC) ) ) ),)
#  $(error $(PROG) est introuvable dans le répertoire '$(SRC_DIR)/' ou un de ses sous-répertoires directs)
#endif
SRC_SUBDIRS := $(subst $(space),:,$(shell find $(SRC_DIR) -type d))
#SRC_SUBDIRS += $(subst $(space),:,$(shell find $(APP_DIR) -type d))
vpath %.s $(SRC_SUBDIRS)
vpath %.c $(SRC_SUBDIRS)

PROG_mem := $(MEM_DIR)/$(notdir $(basename $(PROG))).mem
SIMU_config := $(SIM_DIR)/$(notdir $(basename $(PROG)))

# Rules
# The testbench reads the copy in $(SIM_DIR), which must be made on every compile:
# inside the cached rule of $(SIMU_config), a re-run silently simulated the
# previous test's program (BUGBUSTER.md, Bug 1).
mem_files: $(MEM_DIR)/prog.mem $(SIMU_config)
	@cp $(addprefix $(SIMU_config)/test_default.,mem irq out setup) $(SIM_DIR)/

# Select mem file
$(MEM_DIR)/prog.mem: $(PROG_mem)
	@echo "Selecting mem file $(PROG_mem)"
	@cp $< $@

$(SIM_DIR)/%: %.s $(MEM_DIR)/%.mem
	@echo "Generate test : '$@'"
	@mkdir -p $@
	cp $(MEM_DIR)/$(PROG).mem $@/test_default.mem
	# Generate .irq
	@sed -e 's/#/# /g' < $< |  tr -d '\r' | awk '$$1=="#" && $$2=="irq_start", $$1=="#" && $$2=="irq_end" {if ($$2!~"irq") print $$2}' > $@/test_default.irq
	# generate .out
	@sed -e 's/#/# /g' < $< |  tr -d '\r' | awk '$$1=="#" && $$2=="pout_start", $$1=="#" && $$2=="pout_end" {if ($$2!~"pout") print $$2 " " $$3}' | sed -e 's/  *$$//' > $@/test_default.out
	# generate .setup
	@sed -e 's/#/# /g' < $< |  tr -d '\r' | awk '$$1=="#" && $$2=="max_cycle" {print $$3}' > $@/test_default.setup ;\
	if [ ! -s $@/test_default.setup ] ; then echo "100" > $@/test_default.setup ; fi ;\
	if [ ! -s $@/test_default.irq ] ; then echo "false" >> $@/test_default.setup ;else echo "true" >> $@/test_default.setup ;fi

$(SIM_DIR)/%: %.c $(MEM_DIR)/%.mem
	@echo "Generate test : '$@'"
	@mkdir -p $@
	cp $(MEM_DIR)/$(PROG).mem $@/test_default.mem
	# Generate .irq
	@echo "" > $@/test_default.irq
	# generate .out
	@echo "" > $@/test_default.out
	# generate .setup
	@echo "100" > $@/test_default.setup
	@echo "false" >> $@/test_default.setup

.PRECIOUS: $(MEM_DIR)/%.elf

.PHONY: clean clean_femto realclean mem_files $(MEM_DIR)/prog.mem check_libfemto check_toolchain

# Clear message when RVDIR is wrong, e.g. a shell that still exports the course's
# riscv32 toolchain. Order-only: checked on every compile, never for help or clean.
check_toolchain:
	@if [ ! -x "$(TOOLCHAIN_DIR)/$(PREFIX)as" ]; then \
	  echo "ERROR: $(TOOLCHAIN_DIR)/$(PREFIX)as not found. RVDIR ($(origin RVDIR)) must be the" >&2; \
	  echo "       prefix of a riscv64-unknown-elf toolchain: unset it to use the default," >&2; \
	  echo "       or set it in config/local.mk (see config/local.mk.example)." >&2; \
	  exit 1; \
	fi

# Clear message instead of the linker's "cannot find crt.o"
check_libfemto:
	@if [ ! -f "$(LIBFEMTO_DIR)/libfemto.a" ] || [ ! -f "$(LIBFEMTO_DIR)/cep_riscv/crt.o" ]; then \
	  echo "ERROR: libfemto not found in '$(LIBFEMTO_DIR)' (needs libfemto.a and cep_riscv/crt.o)."; \
	  echo "       Set LIBFEMTO_DIR in config/local.mk: see config/local.mk.example."; \
	  exit 1; \
	fi

#La libfemto est préinstallée sur nos postes
#$(femtolibs):
#ifeq ($(LIB),libfemto)
#	bin/rebuild_femto.sh ENV=ENV_FPGA
#endif

$(MEM_DIR)/%.o: %.c $(BUILD_DEPS) |$(MEM_DIR) check_toolchain
	$(call quiet-command,\
	$(CC) $(CFLAGS) -c $< -o $@ , "  CC $(CC)  $(CFLAGS) -c -o $@  $<")

$(MEM_DIR)/%.o: %.s $(BUILD_DEPS) |$(MEM_DIR) check_toolchain
	$(call quiet-command,\
	$(AS) $(ASFLAGS) -o $@ $<, "  AS $(AS) $(ASFLAGS) -o $@     $<")

$(MEM_DIR)/%.elf: $(MEM_DIR)/%.o $(femtolibs) $(LDS) $(BUILD_DEPS) | check_toolchain $(FEMTO_CHECK)
	$(call quiet-command,\
	$(LD) $(LDFLAGS) $< $(libs) -o $@ , "  LD $(LD)    $(LDFLAGS) -o $@ $(libs) $<")

$(MEM_DIR)/%.mem: $(MEM_DIR)/%.elf $(OBTOMEM) |$(MEM_DIR) check_toolchain
	$(call quiet-command,\
	$(OBJDUMP) $(ODFLAGS) $< | awk -f $(OBTOMEM) > $@,)

#$(MEM_DIR)/%.mem: $(SRC_DIR)/$(PROG).elf | $(MEM_DIR)
#	$(call quiet-command, $(OBJDUMP) $(ODFLAGS) $< | awk -f $(OBTOMEM) > $@ ,)


$(TMP_DIR)/prog: force |$(TMP_DIR)
	@if [ ! -e $@ ] || [ $(PROG) != `cat $@` ] ; then echo "$(PROG)" > $@  ;fi


## Cleaning
# Only what the build creates: CEP_TMP_DIR may point at a folder that holds more
TOCLEAN  := $(SIM_DIR) $(BIT_DIR) $(MEM_DIR) $(SYN_DIR) $(MUT_DIR) \
            $(TMP_DIR)/prog $(LOG)

clean:
	@echo "Removing the build files in $(TMP_DIR) & $(LOG)"
	@rm -rf $(TOCLEAN)
	@for l in $(TMP_DIR)/$(VHD_DIR) $(TMP_DIR)/$(CFG_DIR) .CEPcache; do \
		if [ -L "$$l" ]; then rm -f "$$l"; fi; done
	@rmdir $(TMP_DIR) 2>/dev/null || true

# LIBFEMTO_DIR is often another project's folder: never delete anything there
clean_femto:
	@echo "libfemto is prebuilt in $(LIBFEMTO_DIR): nothing to clean"

realclean: clean clean_femto

