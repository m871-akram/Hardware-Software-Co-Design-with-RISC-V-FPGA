
# Paths of this machine, not in git (see config/local.mk.example)
-include config/local.mk

VHD_DIR := vhd
CFG_DIR := config

APP_DIR := logiciel/apps
SRC_DIR := program

USR_DIR := $(shell echo $$USER)/.CEPcache

ifneq ($(strip $(CEP_TMP_DIR)),)
  # Explicit cache folder, so that several checkouts can run tests side by side.
  # `make clean` deletes the build's folders in it.
  TMP_DIR := $(strip $(CEP_TMP_DIR))
  ifneq ($(words $(TMP_DIR)),1)
    $(error CEP_TMP_DIR must not contain spaces: make would split it into several paths)
  endif
  ifeq ($(realpath $(TMP_DIR)),$(CURDIR))
    $(error CEP_TMP_DIR is the repository itself: pick a folder used only for the cache)
  endif
else
  TMP_DIR := /tmp/$(USR_DIR)
  ifneq ($(wildcard /scratch), )
    # /scratch/$USER can also be a stale file
    ifeq ($(shell test -d /scratch/$$USER -o ! -e /scratch/$$USER && echo ok), ok)
      TMP_DIR := /scratch/$(USR_DIR)
    endif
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

# Targets of their own, so that a build restores a link that is missing or that
# dangles because its checkout moved. BSD ln (macOS) has -n but not GNU's -T.
CACHE_LINKS := $(TMP_DIR)/$(VHD_DIR) $(TMP_DIR)/$(CFG_DIR)
$(CACHE_LINKS): | $(TMP_DIR)
	@-if [ -L $@ ] || [ ! -e $@ ]; then ln -s -n -f $(abspath $(notdir $@)) $@; fi

# Always named .CEPcache, the name .gitignore knows, whatever CEP_TMP_DIR is
ifneq ($(abspath $(TMP_DIR)),$(CURDIR)/.CEPcache)
ROOT_LINK := .CEPcache
$(ROOT_LINK): | $(TMP_DIR)
	@if [ -L $@ ] || [ ! -e $@ ]; then ln -s -n -f $(TMP_DIR) $@; fi
endif

$(DIR):|$(TMP_DIR) $(CACHE_LINKS) $(ROOT_LINK)
	@mkdir -p $@

