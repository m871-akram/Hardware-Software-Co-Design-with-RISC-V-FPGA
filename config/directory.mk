
# Machine-specific settings (toolchain and libfemto paths, ...) live in the
# untracked file config/local.mk, so personal paths never get committed.
# See config/local.mk.example.
-include config/local.mk

VHD_DIR := vhd
CFG_DIR := config

APP_DIR := logiciel/apps
SRC_DIR := program

USR_DIR := $(shell echo $$USER)/.CEPcache

ifneq ($(strip $(CEP_TMP_DIR)),)
  # Explicit cache location: lets several checkouts run tests side by side
  # without overwriting each other's simulation files. Use a folder that holds
  # nothing but the cache: `make clean` deletes the build's folders in it. A
  # blank value means the default below.
  TMP_DIR := $(strip $(CEP_TMP_DIR))
  ifneq ($(words $(TMP_DIR)),1)
    $(error CEP_TMP_DIR must not contain spaces: make would split it into several paths)
  endif
  # CURDIR is already the physical path; realpath gives nothing for a folder
  # that does not exist yet, which is then never the repository.
  ifeq ($(realpath $(TMP_DIR)),$(CURDIR))
    $(error CEP_TMP_DIR is the repository itself: pick a folder used only for the cache)
  endif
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

# The links are targets of their own, so a build makes a link again when it
# is missing (a clean removed it but kept the folder) or dangling (the
# checkout that made it has moved); a real folder is never replaced. -n (not
# GNU-only -T) so that BSD ln on macOS accepts it too.
CACHE_LINKS := $(TMP_DIR)/$(VHD_DIR) $(TMP_DIR)/$(CFG_DIR)
$(CACHE_LINKS): | $(TMP_DIR)
	@-if [ -L $@ ] || [ ! -e $@ ]; then ln -s -n -f $(abspath $(notdir $@)) $@; fi

# The link at the repository root always has the git-ignored name .CEPcache,
# whatever CEP_TMP_DIR is. Only a missing or dangling link is (re)made, never
# over a real folder; no link at all if the cache folder is ./.CEPcache.
ifneq ($(abspath $(TMP_DIR)),$(CURDIR)/.CEPcache)
ROOT_LINK := .CEPcache
$(ROOT_LINK): | $(TMP_DIR)
	@if [ -L $@ ] || [ ! -e $@ ]; then ln -s -n -f $(TMP_DIR) $@; fi
endif

$(DIR):|$(TMP_DIR) $(CACHE_LINKS) $(ROOT_LINK)
	@mkdir -p $@

