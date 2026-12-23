
# Machine-specific settings (toolchain and libfemto paths, ...) live in the
# untracked file config/local.mk, so personal paths never get committed.
# See config/local.mk.example.
-include config/local.mk

VHD_DIR := vhd
CFG_DIR := config

APP_DIR := logiciel/apps
SRC_DIR := program

USR_DIR := $(shell echo $$USER)/.CEPcache

ifneq ($(CEP_TMP_DIR),)
  # Explicit cache location: lets several checkouts run tests side by side
  # without overwriting each other's simulation files.
  TMP_DIR := $(CEP_TMP_DIR)
else
  ifneq ($(wildcard /scratch), )
    # Only use /scratch if the user slot is a directory (not a stale file)
    ifeq ($(shell test -d /scratch/$$USER -o ! -e /scratch/$$USER && echo ok), ok)
      TMP_DIR := /scratch/$(USR_DIR)
    else
      TMP_DIR := /tmp/$(USR_DIR)
    endif
  else
    TMP_DIR := /tmp/$(USR_DIR)
  endif
endif

# RISC-V toolchain prefix: the tools are $(RVDIR)/bin/riscv64-unknown-elf-*.
# Default: /usr when the Linux packages are installed (apt install
# gcc-riscv64-unknown-elf: school machines, CI), else Homebrew on macOS.
RVDIR         ?= $(if $(wildcard /usr/bin/riscv64-unknown-elf-as),/usr,/opt/homebrew)
TOOLCHAIN_DIR := $(RVDIR)/bin

# libfemto, only for LIB=libfemto builds (Space Invaders on the FPGA): the
# folder that holds libfemto.a and cep_riscv/{crt.o,setup.o}.
LIBFEMTO_DIR  ?= $(RVDIR)/lib

SIM_DIR := $(TMP_DIR)/sim
BIT_DIR := $(TMP_DIR)/bit
MEM_DIR := $(TMP_DIR)/mem
SYN_DIR := $(TMP_DIR)/synth
MUT_DIR := $(TMP_DIR)/mut
#RES_DIR := /tmp/CEP-$(shell whoami)

DIR ?= # Empty by default
DIR += $(SIM_DIR)
DIR += $(SYN_DIR)
DIR += $(BIT_DIR)
DIR += $(MEM_DIR)
#DIR += $(RES_DIR)

# Optional
#SYN_REPORT_DIR     := $(SYN_DIR)/report
#SYN_CHECKPOINT_DIR := $(SYN_DIR)/checkpoint
#$(SYN_REPORT_DIR) $(SYN_CHECKPOINT_DIR)

$(TMP_DIR):
	@mkdir -p $@
	@-ln -s $@ .
	@# Make symbolic link (if it doesn't already exist). -n (not GNU-only -T)
	@# so that BSD ln on macOS accepts it too.
	@-ln -s -n $(abspath $(VHD_DIR)) $@/$(VHD_DIR)
	@-ln -s -n $(abspath $(CFG_DIR)) $@/$(CFG_DIR)

$(DIR):|$(TMP_DIR)
	@mkdir -p $@

