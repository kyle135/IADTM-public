# Author: Kyle D. Gilsdorf
# Included by unit Makefiles and again by iadtm_fpga/inc/tools.mk; the guard keeps
# a second include from redefining every rule (make's "overriding recipe" warnings).
ifndef IADTM_IP_TOOLS_MK
IADTM_IP_TOOLS_MK := 1

#----------------------------------------------------------------------------------------
# Time-Stamp Generation
#----------------------------------------------------------------------------------------
_DATE_STR       := $(shell date +'%H.%M.%S_%m.%d.%Y')
HOUR            := $(word 1,$(subst ., ,$(_DATE_STR)))
MINUTE          := $(word 2,$(subst ., ,$(word 1,$(subst _, ,$(_DATE_STR)))))
SECOND          := $(word 3,$(subst ., ,$(word 1,$(subst _, ,$(_DATE_STR)))))
CLOCK_TIME      := $(HOUR).$(MINUTE).$(SECOND)
MONTH           := $(word 1,$(subst ., ,$(word 2,$(subst _, ,$(_DATE_STR)))))
DAY             := $(word 2,$(subst ., ,$(word 2,$(subst _, ,$(_DATE_STR)))))
YEAR            := $(word 3,$(subst ., ,$(word 2,$(subst _, ,$(_DATE_STR)))))
CALENDAR_DATE   := $(YEAR).$(MONTH).$(DAY)
TIME_STAMP      := $(CALENDAR_DATE)_$(CLOCK_TIME)

#----------------------------------------------------------------------------------------
# Macros
#----------------------------------------------------------------------------------------
uniq = $(eval _uniq := $1)$(strip $(foreach _,$(_uniq),$(if $(filter $_,$(_uniq)),$(eval _uniq := $(filter-out $_,$(_uniq)))$_)))
empty :=
space := $(empty) $(empty)

#----------------------------------------------------------------------------------------
# Xilinx Tools
#----------------------------------------------------------------------------------------
# Every Xilinx tool lives under XILINX_HOME, by tool and then release:
#   $(XILINX_HOME)/ISE/<version>/ISE_DS/ISE           ISE (and its .lic files in ISE/<version>)
#   $(XILINX_HOME)/Vivado/<version>/Vivado/<version>  the unified installer's tree, unchanged
#                                                     (Vitis, Vitis_HLS, SharedData beside it)
export XILINX_HOME        ?= /NAS/tools/xilinx
export XILINX_ISE_VERSION ?= 14.7
export XILINX_ISE_ROOT    ?= $(XILINX_HOME)/ISE/$(XILINX_ISE_VERSION)
export XILINX_ISE_HOME    ?= $(XILINX_ISE_ROOT)/ISE_DS/ISE
# Vivado releases to look for, preferred first; the first one installed is used, and
# XILINX_VERSION names it.
XILINX_VIVADO_VERSIONS    ?= 2024.2 2023.2
XILINX_VIVADO_CANDIDATES  := $(foreach _v,$(XILINX_VIVADO_VERSIONS),$(XILINX_HOME)/Vivado/$(_v)/Vivado/$(_v))
export XILINX_VIVADO_HOME := $(firstword $(foreach _c,$(XILINX_VIVADO_CANDIDATES),$(if $(wildcard $(_c)/bin/vivado),$(_c))) $(firstword $(XILINX_VIVADO_CANDIDATES)))
export XILINX_VERSION     := $(notdir $(XILINX_VIVADO_HOME))
export XILINX_VIVADO_BIN  := $(XILINX_VIVADO_HOME)/bin
export PATH               := $(PATH):$(XILINX_VIVADO_BIN)

export XVLOG := $(XILINX_VIVADO_BIN)/xvlog
export XELAB := $(XILINX_VIVADO_BIN)/xelab
export XSIM  := $(XILINX_VIVADO_BIN)/xsim

#----------------------------------------------------------------------------------------
# Mentor Graphics Questa Simulator
#----------------------------------------------------------------------------------------
# If QUESTA_HOME is not provided by the caller, default to the Windows Questa 2021.1
# install seen from WSL (the default UVM simulator on a Windows+WSL host), else the
# Libero copy. Support both Linux-native and Windows (.exe) binaries.
ifneq ($(wildcard /mnt/c/questasim64_2021.1/win64/vsim.exe),)
QUESTA_HOME ?= /mnt/c/questasim64_2021.1
else
QUESTA_HOME ?= /mnt/c/Microchip/Libero_SoC_2025.1/QuestaSim_Pro
endif
# 64-bit C compiler for DPI export compilation (UVM, C models); Questa 2021.1 here ships
# none. MSYS2 mingw-w64 gcc, passed to vsim as a Windows path.
ifneq ($(wildcard /mnt/c/msys64/mingw64/bin/gcc.exe),)
QUESTA_DPI_CC ?= C:/msys64/mingw64/bin/gcc.exe
# gcc finds cc1, as, ld and its DLLs through PATH, with its directory first. WSL passes
# PATH to a Windows program only when WSLENV lists it (PATH/l translates the list), so
# both are set for vsim alone (QUESTA_VSIM_ENV).
QUESTA_VSIM_ENV := WSLENV=$$WSLENV:PATH/l PATH=/mnt/c/msys64/mingw64/bin:$$PATH
endif

ifneq ($(wildcard $(QUESTA_HOME)/linux_x86_64/vsim),)
QUESTA_HOME_BIN := $(QUESTA_HOME)/linux_x86_64
QUESTA_EXE      :=
QUESTA_AVAILABLE := 1
else ifneq ($(wildcard $(QUESTA_HOME)/win64/vsim.exe),)
QUESTA_HOME_BIN := $(QUESTA_HOME)/win64
QUESTA_EXE      :=.exe
QUESTA_AVAILABLE := 1
else
QUESTA_HOME_BIN :=
QUESTA_EXE      :=
QUESTA_AVAILABLE := 0
endif

ifneq ($(QUESTA_AVAILABLE),0)
export PATH := $(PATH):$(QUESTA_HOME_BIN)
endif

export VLIB := $(QUESTA_HOME_BIN)/vlib$(QUESTA_EXE)
export VMAP := $(QUESTA_HOME_BIN)/vmap$(QUESTA_EXE)
export VLOG := $(QUESTA_HOME_BIN)/vlog$(QUESTA_EXE)
export VSIM := $(QUESTA_HOME_BIN)/vsim$(QUESTA_EXE)

# Path translation: Microchip's QuestaSim_Pro/win64 binaries are native
# Windows .exe's launched via WSL2 binfmt interop. CWD is auto-translated,
# but Linux-style argument paths (/home/..., /mnt/c/...) are passed through
# verbatim and the Windows tools can't resolve them.
#
# Use `wslpath -m` (mixed: forward-slash) rather than `-w` (backslash):
# Windows file APIs accept either, and forward slashes survive Make/shell
# expansion intact. Backslashes (e.g. \\wsl.localhost\Ubuntu\home\...) are
# eaten by the shell as escape sequences before the .exe ever sees them.
# On non-WSL hosts, to_win is the identity so the Linux Xilinx and Verilator
# flows stay unaffected.
WSLPATH := $(shell command -v wslpath 2>/dev/null)
ifeq ($(WSLPATH),)
to_win = $(1)
else
to_win = $(shell $(WSLPATH) -m '$(1)' 2>/dev/null)
endif
to_win_list = $(strip $(foreach _p,$(1),$(call to_win,$(_p))))

# Recursively expanded so unit Makefiles can keep appending to VERILOG_*
# after including tools.mk; the translation runs when the recipe fires.
QUESTA_VERILOG_INCLUDE    = $(call to_win_list,$(VERILOG_INCLUDE))
QUESTA_VERILOG_HDL_FILES  = $(call to_win_list,$(VERILOG_HDL_FILES))
QUESTA_VERILOG_HVL_FILES  = $(call to_win_list,$(VERILOG_HVL_FILES))

# Vsim generic assignments. Historical convention: parameterized tops use a
# single width parameter named N, set via `WIDTH := <bits>` in the unit
# Makefile. Auto-derive -gN=$(WIDTH) when WIDTH is non-empty so those units
# keep working unchanged; units without an N parameter (e.g. axim_bram) get
# an empty flag list instead of the malformed `-gN=` that vsim rejects.
# Units with different generics can override before the include.
VSIM_GENERICS ?= $(if $(strip $(WIDTH)),-gN=$(WIDTH))

# vopt's options in the batch Questa runs. A unit Makefile may set its own.
QUESTA_VOPTARGS ?= +acc

# UVM for the Questa flow. Microchip's QuestaSim_Pro ships a precompiled
# UVM library at uvm-<version>/ (mapped to logical lib name `mtiUvm`) and
# the source tree at verilog_src/uvm-<version>/src. The factory modelsim.ini
# maps mtiUvm at 1.1d; we override to 1.2 to match the Xilinx flow's
# -uvm_version 1.2 and to give UVM-bearing testbenches a consistent target.
# Override QUESTA_UVM_VERSION per-unit if a tb needs a different release.
QUESTA_UVM_VERSION ?= 1.2
QUESTA_UVM_LIB     := $(QUESTA_HOME)/uvm-$(QUESTA_UVM_VERSION)
QUESTA_UVM_SRC     := $(QUESTA_HOME)/verilog_src/uvm-$(QUESTA_UVM_VERSION)/src
QUESTA_UVM_LIB_WIN  = $(call to_win,$(QUESTA_UVM_LIB))
QUESTA_UVM_SRC_WIN  = $(call to_win,$(QUESTA_UVM_SRC))

# Surface the Windows LM_LICENSE_FILE into the make environment so when
# WSL spawns vsim.exe via binfmt interop, the Mentor/Microchip license
# daemon can locate a valid license. Without this, the SV verification
# license check fails ("Unable to checkout verification license") and
# UVM testbenches die at vsim elaboration time, even though vlog
# compiled them cleanly. Probe cmd.exe once at parse time; silently
# no-op on non-WSL hosts (no cmd.exe). MGLS_LICENSE_FILE is Mentor/
# Siemens' preferred env name; LM_LICENSE_FILE is the FlexLM fallback.
ifneq ($(WSLPATH),)
LM_LICENSE_FILE ?= $(shell cmd.exe /c 'echo %LM_LICENSE_FILE%' 2>/dev/null | tr -d '\r')
export LM_LICENSE_FILE
MGLS_LICENSE_FILE ?= $(LM_LICENSE_FILE)
export MGLS_LICENSE_FILE
endif

#----------------------------------------------------------------------------------------
# Synopsys VCS (https://www.synopsys.com/verification/simulation/vcs.html)
# Installed at /tools/synopsys/vcs/<release>/.  One-step compile+elab produces
# `simv` (renamed per top as <top>_tb.simv); runtime takes no extra args.
#
# Licensing: VCS uses FlexLM (LM_LICENSE_FILE) or Synopsys' SNPSLMD_LICENSE_FILE.
# Honor whatever the caller's shell already exports; only set a default if
# neither variable is in the environment, so site-local setups keep working.
#----------------------------------------------------------------------------------------
export VCS_HOME    ?= /tools/synopsys/vcs/X-2025.06-SP2-1
export VCS_BIN     := $(VCS_HOME)/bin
export VCS         := $(VCS_BIN)/vcs
export PATH        := $(PATH):$(VCS_BIN)

# UVM: VCS ships its own UVM kits under $(VCS_HOME)/etc/uvm-<ver> and selects
# them via `-ntb_opts uvm-<ver>`.  Match the 1.2 default used by the Xilinx
# and Questa flows so the same testbenches port across simulators.
VCS_UVM_VERSION ?= 1.2
VCS_NTB_UVM_OPT := uvm-$(VCS_UVM_VERSION)

# Debug switches.  -debug_access+all + -kdb make signals visible to Verdi /
# the post-sim debugger but slow compile and bloat the simv directory.  Set
# VCS_DEBUG := in the unit Makefile (empty) for fast batch runs.
VCS_DEBUG ?= -debug_access+all -kdb

# Top-level parameter overrides.  Mirrors VSIM_GENERICS' WIDTH->N convention:
# units that set WIDTH get `-pvalue+<top>_tb.N=<WIDTH>` automatically.  Units
# that need a different parameter shape override VCS_PARAMS before the
# include (e.g. VCS_PARAMS := N=$(WIDTH) M=$(DEPTH)).  Empty WIDTH is a
# no-op so units without parameters compile cleanly.
VCS_PARAMS ?= $(if $(strip $(WIDTH)),N=$(WIDTH))

# VCS resolves relative `include "..."` strictly against +incdir+ paths and
# does NOT implicitly search the directory of the file doing the include
# (Questa does, which is why the same HVL trees compile under vsim but fail
# under vcs with `Source file "..." cannot be opened`).  Auto-derive a
# +incdir+ list from every directory that contains an HDL or HVL source so
# package files that `include "config/src/foo.svh"` from their own hvl/
# tree resolve transparently.  Recursively expanded so it stays in sync as
# unit Makefiles append to VERILOG_HDL_FILES / VERILOG_HVL_FILES after the
# include of tools.mk.
VCS_SOURCE_DIRS = $(call uniq,$(dir $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)))

# Multi-file compilation unit: treat the entire VCS run as one CU so package
# definitions are visible regardless of file order in VERILOG_*_FILES.  Many
# unit filelists are alphabetically sorted and end up listing `*_tb.sv`
# before its `*_pkg.sv`, which under default per-file CUs throws SV-LCM-PND
# ("Package not defined").  -mfcu is the standard VCS workaround.  Set
# VCS_MFCU := in the unit Makefile (empty) to opt out per-unit.
VCS_MFCU ?= -mfcu

# Even with -mfcu, VCS still parses files in the order they appear on the
# command line and rejects forward references to packages within the same
# CU.  When a unit Makefile sorts ALL_VERILOG_HDL_FILES alphabetically, a
# package under packages/ can end up after its consumer under hdl/, e.g.
# `hdl/foo.sv` < `packages/foo_pkg.sv` lexicographically.  Pre-promote any
# `*_pkg.sv` files to the front of the compile list so package definitions
# always parse first.
vcs_pkg_first = $(filter %_pkg.sv,$(1)) $(filter-out %_pkg.sv,$(1))
VCS_ORDERED_HDL_FILES = $(call vcs_pkg_first,$(VERILOG_HDL_FILES))
VCS_ORDERED_HVL_FILES = $(call vcs_pkg_first,$(VERILOG_HVL_FILES))

#----------------------------------------------------------------------------------------
# Verilator Tools
#----------------------------------------------------------------------------------------
# ccache has returned stale objects for Verilator benches here, including runs that end at
# time 0 with exit status 0 and no PASS line. Every Verilator build compiles from source.
export CCACHE_DISABLE := 1

VERILATOR_HOME ?= /NAS/tools/verilator/5.052
SV2V_HOME      ?= /NAS/tools/sv2v-linux
SURFER_HOME    ?= /NAS/tools/surfer

#----------------------------------------------------------------------------------------
# LibreLane ASIC implementation
#----------------------------------------------------------------------------------------
LIBRELANE_HOME   ?= /NAS/tools/librelane
LIBRELANE_PYTHON ?= $(LIBRELANE_HOME)/venv/bin/python
LIBRELANE_CMD    ?= $(LIBRELANE_PYTHON) -m librelane
LIBRELANE_PDK_ROOT ?= /NAS/asic_libs/librelane/pdk
LIBRELANE_YOSYS_WRAPPER ?= /NAS/asic_libs/librelane/bin/pyosys-wrapper
# LibreLane's bundled Yosys does not include the slang plugin. This standalone
# Yosys build is retained only to normalize SystemVerilog before LibreLane. Older slang
# front ends drop a register assigned only at reset and leave its bits undriven (BUG-091);
# run_librelane_unit.py then ties them to their reset value, found with pyslang, which
# must be installed in LIBRELANE_PYTHON (pip install pyslang).
# slang also drops $$readmemh and $$readmemb without a message (BUG-105): the runner puts the
# files' words into the netlist, and stops if a file is missing or cannot be carried over.
LIBRELANE_PREPROCESS_YOSYS ?= /NAS/tools/openroad/tools/install/yosys/bin/yosys
LIBRELANE_OPENROAD ?= /NAS/tools/openroad/tools/install/OpenROAD/bin/openroad
LIBRELANE_RUNTIME_LIB_DIR ?= /NAS/tools/openroad/dependencies/lib64
LIBRELANE_SIGNOFF_TOOL_BIN ?= /NAS/tools/eda/bin
LIBRELANE_OPENROAD_WRAPPER ?= $(IADTM_IP_DIRECTORY)/tools/run_librelane_openroad.sh
LIBRELANE_RUNNER ?= $(IADTM_IP_DIRECTORY)/tools/run_librelane_unit.py
LIBRELANE_FLOW ?= classic
LIBRELANE_JOBS ?= $(shell nproc 2>/dev/null || echo 4)
LIBRELANE_DIE_AREA ?=
LIBRELANE_EXTRA_LEFS ?=
LIBRELANE_EXTRA_GDS ?=
LIBRELANE_EXTRA_LIBS ?=
LIBRELANE_EXTRA_VERILOG_MODELS ?=
LIBRELANE_REQUIRED_CELLS ?=

# A VERILATOR_HOME set on the command line or in the environment must exist. Only the
# default above may fall back to the verilator on PATH.
ifneq ($(origin VERILATOR_HOME),file)
ifeq ($(wildcard $(VERILATOR_HOME)/bin/verilator),)
$(error VERILATOR_HOME=$(VERILATOR_HOME) has no bin/verilator)
endif
endif

#----------------------------------------------------------------------------------------
# SDCC (Z80 software for zil_z80, sms and Neo Geo)
#----------------------------------------------------------------------------------------
# The default is SDCC 4.6.0 built from source on the host (see consoles/ng/doc/NG_SETUP.md).
# Its bin/ goes first on PATH, so sdcc, sdasz80 and makebin resolve there.
# A SDCC_HOME set on the command line or in the environment must exist.
SDCC_HOME ?= /NAS/tools/sdcc/4.6.0
ifneq ($(origin SDCC_HOME),file)
ifeq ($(wildcard $(SDCC_HOME)/bin/sdcc),)
$(error SDCC_HOME=$(SDCC_HOME) has no bin/sdcc)
endif
endif
ifneq ($(wildcard $(SDCC_HOME)/bin/sdcc),)
ifeq ($(findstring $(SDCC_HOME)/bin:,$(PATH)),)
export PATH := $(SDCC_HOME)/bin:$(PATH)
endif
endif

export VERILATOR := $(firstword $(wildcard $(VERILATOR_HOME)/bin/verilator) $(shell which verilator 2>/dev/null))
export SV2V      := $(firstword $(wildcard $(SV2V_HOME)/sv2v) $(shell which sv2v 2>/dev/null))
export SURFER    := $(firstword $(wildcard $(SURFER_HOME)/bin/surfer) $(shell which surfer 2>/dev/null))
export GDB       := $(shell which gdb 2>/dev/null)

# Optional UVM source tree for Verilator flows.
# Override per-invocation if needed: make UVM_SRC=/path/to/uvm/src .verilator.compile.timestamp
UVM_SRC ?= $(IADTM_IP_DIRECTORY)/doc/Languages/UVM/1800.2-2020.3.0/src

# Toggle explicit UVM package compilation in Verilator flows.
# Set to 0 to skip auto-adding uvm_pkg.sv and its include directory.
# Example: make VERILATOR_USE_UVM=0 .verilator.compile.timestamp
VERILATOR_USE_UVM ?= 1
VERILATOR_UVM_INC := $(if $(and $(filter 1,$(VERILATOR_USE_UVM)),$(wildcard $(UVM_SRC)/uvm_pkg.sv)),-I$(UVM_SRC),)
VERILATOR_UVM_PKG := $(if $(and $(filter 1,$(VERILATOR_USE_UVM)),$(wildcard $(UVM_SRC)/uvm_pkg.sv)),$(UVM_SRC)/uvm_pkg.sv,)

# Timing mode can require coroutine-capable C++ toolchains.
# Override per-invocation if needed: make VERILATOR_TIMING=--no-timing ...
VERILATOR_TIMING ?= --timing

# Additional Verilator preprocessor defines.
# Default disables UVM DPI C symbol linkage for pure-SV smoke runs.
VERILATOR_DEFINES ?= -DUVM_NO_DPI

# Optional C/C++ compiler flags passed through Verilator to generated builds.
# Example: make VERILATOR_CFLAGS='-O0 -g' .verilator.uvm_smoke.timestamp
VERILATOR_CFLAGS ?=

# Number of compile jobs used by Verilator-generated builds. Each takes up to
# about 2 GB: one per core (24) let a single build, beside other sessions'
# builds, exhaust WSL's 31 GB on 2026-10-25 and 2026-11-01. Override per
# invocation when the machine is otherwise idle; batch runners set it per unit.
VERILATOR_BUILD_JOBS ?= 4

# Optional extra C/C++ files to compile/link into Verilator binaries.
# UVM DPI backends are simulator-vendor specific; keep this empty unless
# you provide a Verilator-compatible DPI implementation.
VERILATOR_UVM_DPI_SRCS ?=
VERILATOR_EXTRA_SRCS ?= $(C_FILES) $(VERILATOR_UVM_DPI_SRCS)

# Enable debugger-wrapped Verilator UVM smoke run when set to 1.
# Default keeps smoke runs non-debug for deterministic pass/fail behavior.
VERILATOR_UVM_SMOKE_USE_GDB ?= 0

# Route known clockless UVM benches through Questa when invoking
# `verilator_uvm_smoke_stable` to avoid Verilator/UVM_NO_DPI runtime deadlocks.
VERILATOR_UVM_QUESTA_FALLBACK_UNITS ?= logical unary

#----------------------------------------------------------------------------------------
# Source Files
# Consumers append to these via +=.  ALL_VERILOG_* are the canonical names
# used by every simulator flow below.
#----------------------------------------------------------------------------------------
ALL_VERILOG_HDL_INCLUDE +=
ALL_C_INCLUDE           +=
ALL_C_FILES             +=
ALL_VERILOG_HDL_FILES   +=
ALL_VERILOG_HVL_FILES   +=

# Derive convenience aliases so older Makefiles that set VERILOG_INCLUDE,
# VERILOG_HDL_FILES, or VERILOG_HVL_FILES still feed into every flow.
# `ALL_VERILOG_INCLUDE` is what the unit filelists actually populate;
# `ALL_VERILOG_HDL_INCLUDE` is a legacy alias kept for older filelists that
# distinguished HDL and HVL include paths.  Concatenate both so a unit that
# only adds to one still gets a usable +incdir+ list.
ALL_VERILOG_HVL_DIRS = $(sort $(patsubst %/,%,$(dir $(ALL_VERILOG_HVL_FILES))))
ALL_VERILOG_INCLUDE += $(ALL_VERILOG_HVL_DIRS)
VERILOG_INCLUDE   ?= $(ALL_VERILOG_INCLUDE) $(ALL_VERILOG_HDL_INCLUDE)
VERILOG_HDL_FILES ?= $(ALL_VERILOG_HDL_FILES)
VERILOG_HVL_FILES ?= $(ALL_VERILOG_HVL_FILES)
C_INCLUDE         ?= $(ALL_C_INCLUDE)
C_FILES           ?= $(ALL_C_FILES)

#----------------------------------------------------------------------------------------
# .PHONY declarations
#----------------------------------------------------------------------------------------
.PHONY: clean clean_global display_tools display_directories display_files \
        display_design_information open_waveforms \
	verilator_all questa_all xilinx_all vcs_all vcs_gui synthesize_design \
		librelane_inputs librelane_prepare librelane_synth librelane clean_librelane \
		xilinx_synth xilinx_ise_synth xilinx_ise_bit xilinx_ise_program altera_synth fpga_synth clean_fpga_synth \
		xilinx_impl xilinx_bit xilinx_program altera_impl ice40_impl fpga_impl clean_fpga_impl \
		verilator_uvm_smoke layout \
        rdl-regblock rdl-header rdl-html rdl-ipxact rdl-all rdl-clean

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
ip_clean_global : clean
	@rm -rf .questa* .xilinx* .altera* .ice40* .vivado* .vitis* .xvlog* .xelab* .xsim* .iverilog* .verilator* .vcs* .yosys* *.log *.timestamp
	@rm -rf $(IP_NAME)_$(UNIT_NAME)_work
	@rm -rf obj_dir*
	@rm -rf csrc *.daidir *.simv *.simv.daidir ucli.key vc_hdrs.h novas.* verdiLog DVEfiles modelsim.ini .sv_lib_dpi.flag dpi.so
	@rm -rf .librelane_prep

ip_display_tools : ip_clean_global
	@echo "[Verilator]           $(VERILATOR)"
	@echo "[LibreLane]           $(LIBRELANE_CMD)"
	@echo "[LibreLane PDK Root]  $(LIBRELANE_PDK_ROOT)"
	@echo "[Slang Yosys]         $(LIBRELANE_PREPROCESS_YOSYS)"
	@echo "[GTKWave]             $(shell which gtkwave  2>/dev/null)"
	@echo "[Vivado]              $(shell which vivado   2>/dev/null)"
	@echo "[QuestaSim Home]      $(QUESTA_HOME)"
	@echo "[QuestaSim VSIM]      $(VSIM)"
	@echo "[QuestaSim VLOG]      $(VLOG)"
	@echo "[VCS]                 $(VCS)"

ip_display_directories: ip_display_tools
	@echo "[IADTM_IP_DIRECTORY]  $(IADTM_IP_DIRECTORY)"

ip_display_files: ip_display_directories
	@echo "[C_INCLUDE]           $(C_INCLUDE)"
	@echo "[C_FILES]             $(C_FILES)"
	@echo "[VERILOG_INCLUDE]     $(VERILOG_INCLUDE)"
	@echo "[VERILOG_HDL_FILES]   $(VERILOG_HDL_FILES)"
	@echo "[VERILOG_HVL_FILES]   $(VERILOG_HVL_FILES)"

ip_display_design_information: ip_display_files
	@echo "[UNIT_NAME]           $(UNIT_NAME)"
	@echo "[TOPS]                $(TOPS)"
	@echo "[TOP_NAME]            $(TOP_NAME)"

#----------------------------------------------------------------------------------------
# LibreLane ASIC flow
#----------------------------------------------------------------------------------------
# A unit that names its top module(s) for FPGA synthesis before including this file gets
# the same top(s) here: its UNIT_NAME is often not a module (mips32_1's sub-blocks, the
# fixed_point and floating_point units, libraries of several modules).
ifeq ($(origin LIBRELANE_TOP)$(origin FPGA_SYNTH_TOP),undefinedfile)
LIBRELANE_TOP = $(FPGA_SYNTH_TOP)
endif
LIBRELANE_TOP ?= $(UNIT_NAME)
# The clocks are traced from the registers (librelane_clocks.py, BUG-097): every port that
# clocks something is constrained, whatever its name, and so is a clock divided by a flip-flop.
# LIBRELANE_CLOCK_PORT puts a port first, and is the clock of a design with no registers. A
# unit whose clocks need more than that names its own LIBRELANE_SDC_FILE, used as it is.
LIBRELANE_CLOCK_PORT ?= clk
LIBRELANE_CLOCK_PERIOD ?= 10
LIBRELANE_SDC_FILE ?=
# Extra LibreLane variables for one unit, as KEY=VALUE words (VALUE parsed as JSON),
# e.g. RUN_POST_GRT_RESIZER_TIMING=true
LIBRELANE_CONFIG_OVERRIDES ?=
# A JSON file of LibreLane variables for one unit, for what does not fit there: macro placement
# (MACROS), power hookup. dir:: is the unit's directory, pdk_dir:: the PDK's. LIBRELANE_CONFIG_OVERRIDES
# wins over it.
LIBRELANE_CONFIG_FILE ?=
# Optional unit-specific timing/report command after synthesis or the full flow.
LIBRELANE_POST_RUN_COMMAND ?=
# Optional visualization command after the full physical flow.
LIBRELANE_POST_FULL_COMMAND ?=
LIBRELANE_RENDER_PYTHON ?= $(shell for python in "$(HOME)/.venv/bin/python" "/NAS/users/$(USER)/.venv/bin/python" "$$(command -v python3)"; do if [ -x "$$python" ] && "$$python" -c 'import PIL' >/dev/null 2>&1; then printf '%s' "$$python"; exit 0; fi; done; printf python3)
LIBRELANE_HDL_FILES = $(strip $(foreach f,$(VERILOG_HDL_FILES),$(if $(findstring /hvl/,$(f)),,$(if $(filter %_hvl_pkg.sv %_tb.sv,$(f)),,$(f)))))
LIBRELANE_INCLUDE_DIRS = $(strip $(foreach inc,$(VERILOG_INCLUDE),$(if $(findstring /hvl/,$(inc)),,$(if $(filter %/hvl,$(inc)),,$(inc)))))
LIBRELANE_PREP_DIR ?= .librelane_prep
LIBRELANE_SOURCE_LIST := $(LIBRELANE_PREP_DIR)/sources.f
LIBRELANE_INCLUDE_LIST := $(LIBRELANE_PREP_DIR)/includes.f

define run_librelane
	$(LIBRELANE_PYTHON) $(LIBRELANE_RUNNER) \
		--design-dir "$(CURDIR)" \
		--top "$(1)" \
		--source-list "$(LIBRELANE_SOURCE_LIST)" \
		--include-list "$(LIBRELANE_INCLUDE_LIST)" \
		--clock-port "$(LIBRELANE_CLOCK_PORT)" \
		--clock-period "$(LIBRELANE_CLOCK_PERIOD)" \
		$(if $(LIBRELANE_SDC_FILE),--sdc-file "$(LIBRELANE_SDC_FILE)") \
		--run-tag "$(1)_native" \
		--flow "$(LIBRELANE_FLOW)" \
		--jobs "$(LIBRELANE_JOBS)" \
		--pdk-root "$(LIBRELANE_PDK_ROOT)" \
		--librelane-python "$(LIBRELANE_PYTHON)" \
		--yosys "$(LIBRELANE_PREPROCESS_YOSYS)" \
		--yosys-wrapper "$(LIBRELANE_YOSYS_WRAPPER)" \
		--openroad "$(LIBRELANE_OPENROAD)" \
		--openroad-wrapper "$(LIBRELANE_OPENROAD_WRAPPER)" \
		--runtime-lib-dir "$(LIBRELANE_RUNTIME_LIB_DIR)" \
		--signoff-tool-bin "$(LIBRELANE_SIGNOFF_TOOL_BIN)" \
		--die-area "$(LIBRELANE_DIE_AREA)" \
		$(addprefix --extra-lef ,$(LIBRELANE_EXTRA_LEFS)) \
		$(addprefix --extra-gds ,$(LIBRELANE_EXTRA_GDS)) \
		$(addprefix --extra-lib ,$(LIBRELANE_EXTRA_LIBS)) \
		$(addprefix --extra-verilog-model ,$(LIBRELANE_EXTRA_VERILOG_MODELS)) \
		$(addprefix --require-cell ,$(LIBRELANE_REQUIRED_CELLS)) \
		$(if $(LIBRELANE_CONFIG_FILE),--config-file "$(LIBRELANE_CONFIG_FILE)") \
		$(addprefix --config-override ,$(LIBRELANE_CONFIG_OVERRIDES)) \
		--slang-options="$(LIBRELANE_SLANG_OPTS)" $(2)
endef

librelane_inputs:
	@mkdir -p $(LIBRELANE_PREP_DIR)
	@printf '%s\n' $(LIBRELANE_HDL_FILES) > $(LIBRELANE_SOURCE_LIST)
	@printf '%s\n' $(LIBRELANE_INCLUDE_DIRS) > $(LIBRELANE_INCLUDE_LIST)

# One run per top, chained so a unit with several tops runs them all and fails on the
# first that fails
librelane_prepare: librelane_inputs
	@$(foreach top,$(LIBRELANE_TOP),$(call run_librelane,$(top),--prepare-only) &&) true

librelane_synth: librelane_inputs
	@$(foreach top,$(LIBRELANE_TOP),$(call run_librelane,$(top),--to Yosys.Synthesis) &&) true
	$(if $(strip $(LIBRELANE_POST_RUN_COMMAND)),@$(LIBRELANE_POST_RUN_COMMAND))

# Synthesis, then static timing on the mapped netlist, before placement.
librelane_sta: librelane_inputs
	@$(foreach top,$(LIBRELANE_TOP),$(call run_librelane,$(top),--to OpenROAD.STAPrePNR) &&) true

librelane: librelane_inputs
	@status=0; post_status=0; result=0; \
	$(foreach top,$(LIBRELANE_TOP),$(call run_librelane,$(top),) || { result=$$?; if [ $$status -eq 0 ]; then status=$$result; fi; }; ) \
	$(if $(strip $(LIBRELANE_POST_RUN_COMMAND)),$(LIBRELANE_POST_RUN_COMMAND) || { result=$$?; if [ $$status -eq 0 ]; then status=$$result; fi; }; ) \
	$(if $(strip $(LIBRELANE_POST_FULL_COMMAND)),$(LIBRELANE_POST_FULL_COMMAND) || post_status=$$?; ) \
	if [ $$status -ne 0 ]; then exit $$status; fi; \
	exit $$post_status

clean_librelane:
	@rm -rf $(LIBRELANE_PREP_DIR) runs

#----------------------------------------------------------------------------------------
# FPGA synthesis (Xilinx Vivado, Altera Quartus)
# Synthesis only, no place-and-route: it shows that a unit's top elaborates and
# maps on each vendor's front end.  The top and the HDL selection are shared
# with the LibreLane flow; a unit Makefile can override any FPGA_SYNTH_*,
# XILINX_SYNTH_* or ALTERA_SYNTH_* variable.
#----------------------------------------------------------------------------------------
FPGA_SYNTH_TOP          ?= $(LIBRELANE_TOP)
FPGA_SYNTH_DEFINES      ?= SYNTHESIS
# Both tools compile in list order, so packages go first as in the VCS flow.
FPGA_SYNTH_HDL_FILES     = $(call vcs_pkg_first,$(LIBRELANE_HDL_FILES))
# The unit directory comes first: $readmemh data files are named relative to
# it, as the simulation flows run there.
FPGA_SYNTH_INCLUDE_DIRS  = $(CURDIR) $(LIBRELANE_INCLUDE_DIRS)
# Virtual-memory cap per run, in KiB (empty disables it).  A memory that
# cannot be mapped to block RAM is expanded to registers, and a large one
# would otherwise exhaust the host instead of failing.
FPGA_SYNTH_MEMORY_KB    ?= 12000000
FPGA_SYNTH_MEMORY_LIMIT  = $(if $(strip $(FPGA_SYNTH_MEMORY_KB)),ulimit -v $(FPGA_SYNTH_MEMORY_KB) &&)

# The Vivado release named by XILINX_VERSION is preferred; any Vivado on PATH
# is the fallback.
XILINX_SYNTH_VIVADO     ?= $(firstword $(wildcard $(XILINX_VIVADO_BIN)/vivado) $(shell which vivado 2>/dev/null))
XILINX_SYNTH_PART       ?= xc7a35tcpg236-1
XILINX_SYNTH_DEFINES    ?= $(FPGA_SYNTH_DEFINES) XILINX_VIVADO
XILINX_SYNTH_TOP        ?= $(FPGA_SYNTH_TOP)
XILINX_SYNTH_SCRIPT     ?= $(IADTM_IP_DIRECTORY)/tools/run_xilinx_synth.tcl
XILINX_SYNTH_DIR        ?= .xilinx_synth

# Virtex-5 (the ML505's XC5VLX50T) is ISE-only, so xilinx_ise_synth runs sv2v
# then XST as the ml505_xc5vlx50t board flow does; xilinx_synth stays on Vivado.
XILINX_ISE_BIN          ?= $(XILINX_ISE_HOME)/bin/lin64
XILINX_ISE_LICENSE      ?= $(XILINX_ISE_ROOT)/xilinx_ise.lic
XILINX_ISE_SYNTH_SV2V   ?= $(firstword $(wildcard /NAS/tools/sv2v/bin/sv2v) $(SV2V))
XILINX_ISE_SYNTH_PART   ?= xc5vlx50t-1-ff1136
XILINX_ISE_SYNTH_DEFINES ?= $(FPGA_SYNTH_DEFINES) XILINX_ISE
XILINX_ISE_SYNTH_TOP    ?= $(FPGA_SYNTH_TOP)
XILINX_ISE_SYNTH_DIR    ?= .xilinx_ise_synth
# xilinx_ise_bit carries a unit's xilinx_ise_synth netlist through NGDBuild, MAP,
# PAR, TRCE and BitGen with the unit's UCF (XILINX_ISE_UCF), as the Basys 2 board
# flow does; the bitstream is $(XILINX_ISE_SYNTH_DIR)/<top>/<top>.bit.
# xilinx_ise_program loads it over a Digilent USB/JTAG cable with djtgcfg.
XILINX_ISE_UCF          ?=
XILINX_ISE_BITGEN_OPTS  ?= -g StartupClk:JtagClk
XILINX_ISE_DJTGCFG      ?= djtgcfg
XILINX_ISE_DJTG_DEVICE  ?=
XILINX_ISE_DJTG_INDEX   ?= 0
XILINX_ISE_ENV           = env -u LD_LIBRARY_PATH XILINX=$(XILINX_ISE_HOME) $(if $(wildcard $(XILINX_ISE_LICENSE)),LM_LICENSE_FILE=$(XILINX_ISE_LICENSE):$$LM_LICENSE_FILE)

# Quartus Prime Lite: free, needs no licence file, and has every Cyclone IV
ALTERA_HOME             ?= /NAS/tools/altera/18.0lite
ALTERA_SYNTH_QUARTUS_SH ?= $(firstword $(wildcard $(ALTERA_HOME)/quartus/bin/quartus_sh) $(shell which quartus_sh 2>/dev/null))
ALTERA_SYNTH_FAMILY     ?= Cyclone IV GX
ALTERA_SYNTH_DEVICE     ?= EP4CGX75CF23I7
# ALTERA_DUAL_PORT_RAM selects the altsyncram path of true_dual_port_memory, as
# the Quartus board projects do.
ALTERA_SYNTH_DEFINES    ?= $(FPGA_SYNTH_DEFINES) ALTERA_DUAL_PORT_RAM
ALTERA_SYNTH_TOP        ?= $(FPGA_SYNTH_TOP)
ALTERA_SYNTH_SCRIPT     ?= $(IADTM_IP_DIRECTORY)/tools/run_altera_synth.tcl
ALTERA_SYNTH_DIR        ?= .altera_synth

# A unit with no HDL (a stub) has nothing to synthesize and is skipped; a unit
# with HDL but no top is a configuration error.
define check_fpga_synth_inputs
	@if [ -z "$(strip $(FPGA_SYNTH_HDL_FILES))" ]; then \
		echo "[$(1)] SKIP: no HDL sources, nothing to synthesize"; \
	elif [ -z "$(strip $(2))" ]; then \
		echo "[$(1)] ERROR: no top module. Set FPGA_SYNTH_TOP." 1>&2; \
		exit 1; \
	fi
endef

xilinx_synth:
	$(call check_fpga_synth_inputs,xilinx_synth,$(XILINX_SYNTH_TOP))
	@test -x "$(XILINX_SYNTH_VIVADO)" || { \
		echo "[xilinx_synth] ERROR: Vivado not found. Set XILINX_SYNTH_VIVADO." 1>&2; \
		exit 1; \
	}
	@failed=; for top in $(if $(strip $(FPGA_SYNTH_HDL_FILES)),$(XILINX_SYNTH_TOP)); do \
		mkdir -p $(XILINX_SYNTH_DIR)/$$top; \
		printf '%s\n' $(FPGA_SYNTH_HDL_FILES) > $(XILINX_SYNTH_DIR)/$$top/sources.f; \
		printf '%s\n' $(FPGA_SYNTH_INCLUDE_DIRS) > $(XILINX_SYNTH_DIR)/$$top/includes.f; \
		echo "[xilinx_synth] $$top ($(XILINX_SYNTH_PART))"; \
		( $(FPGA_SYNTH_MEMORY_LIMIT) cd $(XILINX_SYNTH_DIR)/$$top && $(XILINX_SYNTH_VIVADO) \
			-mode batch \
			-nojournal \
			-notrace \
			-log $$top.log \
			-source $(XILINX_SYNTH_SCRIPT) \
			-tclargs $$top $(XILINX_SYNTH_PART) sources.f includes.f $(XILINX_SYNTH_DEFINES) ) \
			|| failed="$$failed $$top"; \
	done; \
	if [ -n "$$failed" ]; then echo "[xilinx_synth] FAILED:$$failed" 1>&2; exit 1; fi

xilinx_ise_synth:
	$(call check_fpga_synth_inputs,xilinx_ise_synth,$(XILINX_ISE_SYNTH_TOP))
	@test -x "$(XILINX_ISE_SYNTH_SV2V)" || { \
		echo "[xilinx_ise_synth] ERROR: sv2v not found. Set XILINX_ISE_SYNTH_SV2V." 1>&2; \
		exit 1; \
	}
	@test -x "$(XILINX_ISE_BIN)/xst" || { \
		echo "[xilinx_ise_synth] ERROR: ISE not found. Set XILINX_ISE_HOME." 1>&2; \
		exit 1; \
	}
	@failed=; for top in $(if $(strip $(FPGA_SYNTH_HDL_FILES)),$(XILINX_ISE_SYNTH_TOP)); do \
		mkdir -p $(XILINX_ISE_SYNTH_DIR)/$$top; \
		echo "[xilinx_ise_synth] $$top ($(XILINX_ISE_SYNTH_PART))"; \
		( $(FPGA_SYNTH_MEMORY_LIMIT) cd $(XILINX_ISE_SYNTH_DIR)/$$top \
			&& $(XILINX_ISE_SYNTH_SV2V) $(addprefix -D ,$(XILINX_ISE_SYNTH_DEFINES)) $(addprefix -I ,$(wildcard $(FPGA_SYNTH_INCLUDE_DIRS))) --top $$top -w $$top.v $(FPGA_SYNTH_HDL_FILES) \
			&& sed -i 's/function automatic /function /g' $$top.v \
			&& printf 'verilog work "%s.v"\n' $$top > $$top.prj \
			&& printf 'run\n-ifn %s.prj\n-ifmt mixed\n-ofn %s.ngc\n-ofmt NGC\n-p %s\n-top %s\n-opt_mode Speed\n-opt_level 1\n-iobuf YES\n-keep_hierarchy No\n' $$top $$top $(XILINX_ISE_SYNTH_PART) $$top > $$top.xst \
			&& env -u LD_LIBRARY_PATH XILINX=$(XILINX_ISE_HOME) $(if $(wildcard $(XILINX_ISE_LICENSE)),LM_LICENSE_FILE=$(XILINX_ISE_LICENSE):$$LM_LICENSE_FILE) $(XILINX_ISE_BIN)/xst -ifn $$top.xst -ofn $$top.syr ) \
			|| failed="$$failed $$top"; \
	done; \
	if [ -n "$$failed" ]; then echo "[xilinx_ise_synth] FAILED:$$failed" 1>&2; exit 1; fi

xilinx_ise_bit: xilinx_ise_synth
	@test -n "$(XILINX_ISE_UCF)" && test -f "$(XILINX_ISE_UCF)" || { \
		echo "[xilinx_ise_bit] ERROR: no constraints. Set XILINX_ISE_UCF to the unit's .ucf." 1>&2; \
		exit 1; \
	}
	@failed=; for top in $(if $(strip $(FPGA_SYNTH_HDL_FILES)),$(XILINX_ISE_SYNTH_TOP)); do \
		echo "[xilinx_ise_bit] $$top ($(XILINX_ISE_SYNTH_PART), $(notdir $(XILINX_ISE_UCF)))"; \
		( cd $(XILINX_ISE_SYNTH_DIR)/$$top \
			&& $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/ngdbuild -p $(XILINX_ISE_SYNTH_PART) -uc $(abspath $(XILINX_ISE_UCF)) $$top.ngc $$top.ngd \
			&& $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/map -w -p $(XILINX_ISE_SYNTH_PART) -o $${top}_map.ncd $$top.ngd $$top.pcf \
			&& $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/par -w $${top}_map.ncd $$top.ncd $$top.pcf \
			&& $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/trce -v 10 -o $$top.twr $$top.ncd $$top.pcf \
			&& $(XILINX_ISE_ENV) $(XILINX_ISE_BIN)/bitgen -w $(XILINX_ISE_BITGEN_OPTS) $$top.ncd $$top.bit ) \
			|| failed="$$failed $$top"; \
	done; \
	if [ -n "$$failed" ]; then echo "[xilinx_ise_bit] FAILED:$$failed" 1>&2; exit 1; fi

xilinx_ise_program:
	@test -n "$(XILINX_ISE_DJTG_DEVICE)" || { \
		echo "[xilinx_ise_program] ERROR: Set XILINX_ISE_DJTG_DEVICE (see djtgcfg enum)." 1>&2; \
		exit 1; \
	}
	@test -f "$(XILINX_ISE_SYNTH_DIR)/$(XILINX_ISE_SYNTH_TOP)/$(XILINX_ISE_SYNTH_TOP).bit" || { \
		echo "[xilinx_ise_program] ERROR: no bitstream. Run make xilinx_ise_bit first." 1>&2; \
		exit 1; \
	}
	env -u LD_LIBRARY_PATH $(XILINX_ISE_DJTGCFG) prog -d $(XILINX_ISE_DJTG_DEVICE) -i $(XILINX_ISE_DJTG_INDEX) \
		-f $(XILINX_ISE_SYNTH_DIR)/$(XILINX_ISE_SYNTH_TOP)/$(XILINX_ISE_SYNTH_TOP).bit

altera_synth:
	$(call check_fpga_synth_inputs,altera_synth,$(ALTERA_SYNTH_TOP))
	@test -x "$(ALTERA_SYNTH_QUARTUS_SH)" || { \
		echo "[altera_synth] ERROR: Quartus not found. Set ALTERA_HOME or ALTERA_SYNTH_QUARTUS_SH." 1>&2; \
		exit 1; \
	}
	@failed=; for top in $(if $(strip $(FPGA_SYNTH_HDL_FILES)),$(ALTERA_SYNTH_TOP)); do \
		mkdir -p $(ALTERA_SYNTH_DIR)/$$top; \
		printf '%s\n' $(FPGA_SYNTH_HDL_FILES) > $(ALTERA_SYNTH_DIR)/$$top/sources.f; \
		printf '%s\n' $(FPGA_SYNTH_INCLUDE_DIRS) > $(ALTERA_SYNTH_DIR)/$$top/includes.f; \
		echo "[altera_synth] $$top ($(ALTERA_SYNTH_DEVICE))"; \
		( $(FPGA_SYNTH_MEMORY_LIMIT) cd $(ALTERA_SYNTH_DIR)/$$top && $(ALTERA_SYNTH_QUARTUS_SH) \
			-t $(ALTERA_SYNTH_SCRIPT) \
			$$top "$(ALTERA_SYNTH_FAMILY)" $(ALTERA_SYNTH_DEVICE) sources.f includes.f $(ALTERA_SYNTH_DEFINES) ) \
			|| failed="$$failed $$top"; \
	done; \
	if [ -n "$$failed" ]; then echo "[altera_synth] FAILED:$$failed" 1>&2; exit 1; fi

fpga_synth: xilinx_synth altera_synth

clean_fpga_synth:
	@rm -rf $(XILINX_SYNTH_DIR) $(XILINX_ISE_SYNTH_DIR) $(ALTERA_SYNTH_DIR)

#----------------------------------------------------------------------------------------
# FPGA place-and-route with timing (Xilinx Vivado, Altera Quartus, Lattice iCE40)
# For a unit that provides constraints: XILINX_IMPL_XDC, ALTERA_IMPL_SDC and
# ICE40_IMPL_PCF name the files, which define the clocks and any clock-domain-crossing
# constraints.  The top, HDL, defines, part and device follow the synthesis targets
# above.  I/O are placed by the tools and not timed, so the reports cover
# register-to-register paths; each run leaves <top>_impl_summary.txt (slack per clock
# pair, Fmax per clock) beside the tool reports in XILINX_IMPL_DIR / ALTERA_IMPL_DIR /
# ICE40_IMPL_DIR.
#----------------------------------------------------------------------------------------
XILINX_IMPL_XDC         ?=
XILINX_IMPL_PART        ?= $(XILINX_SYNTH_PART)
XILINX_IMPL_TOP         ?= $(XILINX_SYNTH_TOP)
XILINX_IMPL_SCRIPT      ?= $(IADTM_IP_DIRECTORY)/tools/run_xilinx_impl.tcl
XILINX_IMPL_DIR         ?= .xilinx_impl
# 1: synthesize out of context (no I/O placement) for a top with more ports than pins
XILINX_IMPL_OOC         ?=
export XILINX_IMPL_OOC

ALTERA_IMPL_SDC         ?=
ALTERA_IMPL_FAMILY      ?= $(ALTERA_SYNTH_FAMILY)
ALTERA_IMPL_DEVICE      ?= $(ALTERA_SYNTH_DEVICE)
ALTERA_IMPL_TOP         ?= $(ALTERA_SYNTH_TOP)
ALTERA_IMPL_SCRIPT      ?= $(IADTM_IP_DIRECTORY)/tools/run_altera_impl.tcl
ALTERA_IMPL_STA_SCRIPT  ?= $(IADTM_IP_DIRECTORY)/tools/run_altera_sta.tcl
ALTERA_IMPL_QUARTUS_STA ?= $(dir $(ALTERA_SYNTH_QUARTUS_SH))quartus_sta
ALTERA_IMPL_DIR         ?= .altera_impl
# Port name patterns made virtual pins, for a top with more ports than the device has pins
ALTERA_IMPL_VIRTUAL_PINS ?=
export ALTERA_IMPL_VIRTUAL_PINS

# iCE40 converts the SystemVerilog with sv2v, as xilinx_ise_synth does, then runs Yosys
# (synth_ice40), nextpnr-ice40 and icetime from PATH (the Ubuntu nextpnr-ice40 and
# fpga-icestorm packages).  The PCF sets each clock's target with
# set_frequency <net> <MHz>.  The default device is the largest HX part in its largest
# package (7,680 logic cells, 206 user I/O).
ICE40_SV2V              ?= $(firstword $(wildcard /NAS/tools/sv2v/bin/sv2v) $(SV2V))
ICE40_YOSYS             ?= $(shell which yosys 2>/dev/null)
ICE40_NEXTPNR           ?= $(shell which nextpnr-ice40 2>/dev/null)
ICE40_ICETIME           ?= $(shell which icetime 2>/dev/null)
ICE40_IMPL_PCF          ?=
ICE40_IMPL_DEVICE       ?= hx8k
ICE40_IMPL_PACKAGE      ?= ct256
ICE40_IMPL_DEFINES      ?= $(FPGA_SYNTH_DEFINES) LATTICE_ICE40
ICE40_IMPL_TOP          ?= $(FPGA_SYNTH_TOP)
ICE40_IMPL_SCRIPT       ?= $(IADTM_IP_DIRECTORY)/tools/run_ice40_impl.sh
ICE40_IMPL_DIR          ?= .ice40_impl

xilinx_impl:
	$(call check_fpga_synth_inputs,xilinx_impl,$(XILINX_IMPL_TOP))
	@test -n "$(strip $(XILINX_IMPL_XDC))" || { \
		echo "[xilinx_impl] ERROR: no constraints. Set XILINX_IMPL_XDC." 1>&2; \
		exit 1; \
	}
	@test -x "$(XILINX_SYNTH_VIVADO)" || { \
		echo "[xilinx_impl] ERROR: Vivado not found. Set XILINX_SYNTH_VIVADO." 1>&2; \
		exit 1; \
	}
	@if [ -n "$(strip $(FPGA_SYNTH_HDL_FILES))" ]; then \
		mkdir -p $(XILINX_IMPL_DIR)/$(XILINX_IMPL_TOP); \
		printf '%s\n' $(FPGA_SYNTH_HDL_FILES) > $(XILINX_IMPL_DIR)/$(XILINX_IMPL_TOP)/sources.f; \
		printf '%s\n' $(FPGA_SYNTH_INCLUDE_DIRS) > $(XILINX_IMPL_DIR)/$(XILINX_IMPL_TOP)/includes.f; \
		echo "[xilinx_impl] $(XILINX_IMPL_TOP) ($(XILINX_IMPL_PART), $(notdir $(XILINX_IMPL_XDC)))"; \
		( $(FPGA_SYNTH_MEMORY_LIMIT) cd $(XILINX_IMPL_DIR)/$(XILINX_IMPL_TOP) && $(XILINX_SYNTH_VIVADO) \
			-mode batch \
			-nojournal \
			-notrace \
			-log $(XILINX_IMPL_TOP).log \
			-source $(XILINX_IMPL_SCRIPT) \
			-tclargs $(XILINX_IMPL_TOP) $(XILINX_IMPL_PART) sources.f includes.f \
				$(abspath $(XILINX_IMPL_XDC)) $(XILINX_SYNTH_DEFINES) ); \
	fi

# xilinx_bit runs xilinx_impl and writes $(XILINX_IMPL_DIR)/<top>/<top>.bit when timing
# is met; the unit's XILINX_IMPL_XDC must then place every I/O, as a board XDC does.
# xilinx_program loads that bitstream over JTAG (Vivado hardware manager; hw_server at
# XILINX_PROGRAM_HW_SERVER) into the device matching XILINX_IMPL_PART.
XILINX_PROGRAM_SCRIPT    ?= $(IADTM_IP_DIRECTORY)/tools/run_xilinx_program.tcl
XILINX_PROGRAM_HW_SERVER ?= localhost:3121

xilinx_bit: export XILINX_IMPL_BIT := 1
xilinx_bit: xilinx_impl

xilinx_program:
	@test -f $(XILINX_IMPL_DIR)/$(XILINX_IMPL_TOP)/$(XILINX_IMPL_TOP).bit || { \
		echo "[xilinx_program] ERROR: no $(XILINX_IMPL_DIR)/$(XILINX_IMPL_TOP)/$(XILINX_IMPL_TOP).bit; run make xilinx_bit." 1>&2; \
		exit 1; \
	}
	cd $(XILINX_IMPL_DIR)/$(XILINX_IMPL_TOP) && $(XILINX_SYNTH_VIVADO) \
		-mode batch -nojournal -notrace -log $(XILINX_IMPL_TOP)_program.log \
		-source $(XILINX_PROGRAM_SCRIPT) \
		-tclargs $(XILINX_IMPL_TOP).bit $(XILINX_IMPL_PART) $(XILINX_PROGRAM_HW_SERVER)

altera_impl:
	$(call check_fpga_synth_inputs,altera_impl,$(ALTERA_IMPL_TOP))
	@test -n "$(strip $(ALTERA_IMPL_SDC))" || { \
		echo "[altera_impl] ERROR: no constraints. Set ALTERA_IMPL_SDC." 1>&2; \
		exit 1; \
	}
	@test -x "$(ALTERA_SYNTH_QUARTUS_SH)" -a -x "$(ALTERA_IMPL_QUARTUS_STA)" || { \
		echo "[altera_impl] ERROR: Quartus not found. Set ALTERA_HOME or ALTERA_SYNTH_QUARTUS_SH." 1>&2; \
		exit 1; \
	}
	@if [ -n "$(strip $(FPGA_SYNTH_HDL_FILES))" ]; then \
		mkdir -p $(ALTERA_IMPL_DIR)/$(ALTERA_IMPL_TOP); \
		printf '%s\n' $(FPGA_SYNTH_HDL_FILES) > $(ALTERA_IMPL_DIR)/$(ALTERA_IMPL_TOP)/sources.f; \
		printf '%s\n' $(FPGA_SYNTH_INCLUDE_DIRS) > $(ALTERA_IMPL_DIR)/$(ALTERA_IMPL_TOP)/includes.f; \
		echo "[altera_impl] $(ALTERA_IMPL_TOP) ($(ALTERA_IMPL_DEVICE), $(notdir $(ALTERA_IMPL_SDC)))"; \
		( $(FPGA_SYNTH_MEMORY_LIMIT) cd $(ALTERA_IMPL_DIR)/$(ALTERA_IMPL_TOP) && \
			$(ALTERA_SYNTH_QUARTUS_SH) -t $(ALTERA_IMPL_SCRIPT) \
				$(ALTERA_IMPL_TOP) "$(ALTERA_IMPL_FAMILY)" $(ALTERA_IMPL_DEVICE) sources.f includes.f \
				$(abspath $(ALTERA_IMPL_SDC)) $(ALTERA_SYNTH_DEFINES) && \
			$(ALTERA_IMPL_QUARTUS_STA) -t $(ALTERA_IMPL_STA_SCRIPT) $(ALTERA_IMPL_TOP) ); \
	fi

ice40_impl:
	$(call check_fpga_synth_inputs,ice40_impl,$(ICE40_IMPL_TOP))
	@test -n "$(strip $(ICE40_IMPL_PCF))" || { \
		echo "[ice40_impl] ERROR: no constraints. Set ICE40_IMPL_PCF." 1>&2; \
		exit 1; \
	}
	@test -x "$(ICE40_SV2V)" -a -x "$(ICE40_YOSYS)" -a -x "$(ICE40_NEXTPNR)" -a -x "$(ICE40_ICETIME)" || { \
		echo "[ice40_impl] ERROR: sv2v, Yosys, nextpnr-ice40 or icetime not found. Set ICE40_SV2V, ICE40_YOSYS, ICE40_NEXTPNR or ICE40_ICETIME." 1>&2; \
		exit 1; \
	}
	@if [ -n "$(strip $(FPGA_SYNTH_HDL_FILES))" ]; then \
		mkdir -p $(ICE40_IMPL_DIR)/$(ICE40_IMPL_TOP); \
		printf '%s\n' $(FPGA_SYNTH_HDL_FILES) > $(ICE40_IMPL_DIR)/$(ICE40_IMPL_TOP)/sources.f; \
		printf '%s\n' $(FPGA_SYNTH_INCLUDE_DIRS) > $(ICE40_IMPL_DIR)/$(ICE40_IMPL_TOP)/includes.f; \
		echo "[ice40_impl] $(ICE40_IMPL_TOP) ($(ICE40_IMPL_DEVICE)-$(ICE40_IMPL_PACKAGE), $(notdir $(ICE40_IMPL_PCF)))"; \
		( $(FPGA_SYNTH_MEMORY_LIMIT) cd $(ICE40_IMPL_DIR)/$(ICE40_IMPL_TOP) && \
			bash $(ICE40_IMPL_SCRIPT) $(ICE40_SV2V) $(ICE40_YOSYS) $(ICE40_NEXTPNR) $(ICE40_ICETIME) \
				$(ICE40_IMPL_TOP) $(ICE40_IMPL_DEVICE) $(ICE40_IMPL_PACKAGE) sources.f includes.f \
				$(abspath $(ICE40_IMPL_PCF)) $(ICE40_IMPL_DEFINES) ); \
	fi

fpga_impl: xilinx_impl altera_impl

clean_fpga_impl:
	@rm -rf $(XILINX_IMPL_DIR) $(ALTERA_IMPL_DIR) $(ICE40_IMPL_DIR)


#----------------------------------------------------------------------------------------
# Vivado xsim
# Uses the xvlog / xelab / xsim beside the Vivado that xilinx_synth uses. xsim exits 0
# when a bench reports a failure and then calls $finish, so a top passes only if xsim
# exits 0, the log shows the bench finished (XILINX_SIM_DONE_REGEX: it reached $finish or
# reported a pass), the log has no failure signature, and it matches
# XILINX_SIM_PASS_REGEX (when the unit sets one). XILINX_SIM_TIMEOUT is in seconds;
# empty disables it. A snapshot named exactly like its top makes xsim 2023.2 run nothing
# and exit 0, hence the _snapshot suffix. As in SIM_FAIL_REGEX (below), a failure word
# after a nonzero count fails the run only when no : or = follows it: "3 ERRORS" fails,
# the "320" in a scoreboard's "PASS: 320  FAIL: 0" does not.
#----------------------------------------------------------------------------------------
XILINX_SIM_BIN        ?= $(dir $(XILINX_SYNTH_VIVADO))
XILINX_SIM_TIMEOUT    ?= 3600
XILINX_SIM_PASS_REGEX ?=
XILINX_SIM_DONE_REGEX ?= \$$finish called|\bPASS(ED)?\b
XILINX_SIM_FAIL_REGEX ?= ^UVM_(ERROR|FATAL) +: *[1-9]|^(Error|Fatal|ERROR|FATAL_ERROR):|^ *(\[[^]]*\] *)?(\[FAIL(ED)?\]|FAIL(ED)?\b)|\b[1-9][0-9]* +(FAIL(ED|S|URES?)?|ERRORS?)([^:=A-Za-z]|$$)|\b(FAIL(ED|S|URES)?|ERRORS?|fail(ed|s|ures)?|errors?) *[:=] *[1-9]
XILINX_SIM_LIBS       := uvm unisims_ver unimacro_ver secureip xpm
XILINX_SIM_DPI_DIR    := xsim.dir/work/xsc
# A directed bench that leaves the DPI C models out of its Verilator build (an empty
# VERILATOR_EXTRA_SRCS) leaves them out here too.
XILINX_SIM_C_FILES    ?= $(if $(strip $(VERILATOR_EXTRA_SRCS)),$(C_FILES))

.xilinx.comp_sv.timestamp: display_design_information
	@if [ -z "$(strip $(TOPS))" ]; then echo "[xilinx_all] TOPS is empty: this Makefile names no testbench" 1>&2; exit 1; fi
	@test -x "$(XILINX_SIM_BIN)xvlog" || { \
		echo "[xilinx_all] ERROR: xvlog not found. Set XILINX_SIM_BIN." 1>&2; exit 1; }
	$(XILINX_SIM_BIN)xvlog \
		--sv \
		-L uvm \
		--log $(TOP_NAME)_xvlog.log \
		$(addprefix -i ,$(VERILOG_INCLUDE) $(VCS_SOURCE_DIRS)) \
		-d YEAR=$(YEAR) \
		-d MONTH=$(MONTH) \
		-d DAY=$(DAY) \
		-d HOUR=$(HOUR) \
		-d MINUTE=$(MINUTE) \
		-d SECOND=$(SECOND) \
		$(XILINX_SIM_DEFINES) \
		$(XILINX_SIM_BIN)../data/verilog/src/glbl.v \
		$(VCS_ORDERED_HDL_FILES) \
		$(VCS_ORDERED_HVL_FILES)
	$(if $(strip $(XILINX_SIM_C_FILES)),$(XILINX_SIM_BIN)xsc \
		$(addprefix --gcc_compile_options -I,$(C_INCLUDE)) \
		$(XILINX_SIM_C_FILES))
	touch $@

.xilinx.elab.timestamp: .xilinx.comp_sv.timestamp
	failed=; \
	$(foreach top, $(TOPS), \
		$(XILINX_SIM_BIN)xelab \
			--debug off \
			--timescale 1ns/1ps \
			--relax \
			$(addprefix -L ,$(XILINX_SIM_LIBS)) \
			$(if $(strip $(XILINX_SIM_C_FILES)),--sv_root $(XILINX_SIM_DPI_DIR) --sv_lib dpi) \
			--log $(top)_xelab.log \
			--snapshot $(top)_tb_snapshot \
			$(top)_tb glbl \
			|| failed="$$failed $(top)"; \
	) \
	if [ -n "$$failed" ]; then echo "[xilinx_all] elaboration failed:$$failed" 1>&2; exit 1; fi
	touch $@

.xilinx.simulate.timestamp: .xilinx.elab.timestamp
	failed=; \
	$(foreach top, $(TOPS), \
		if ! $(if $(strip $(XILINX_SIM_TIMEOUT)),timeout $(XILINX_SIM_TIMEOUT)) $(XILINX_SIM_BIN)xsim \
				--runall \
				--log $(top)_xsim.log \
				$(top)_tb_snapshot \
			|| ! grep -E -q '$(XILINX_SIM_DONE_REGEX)' $(top)_xsim.log \
			|| grep -E '$(XILINX_SIM_FAIL_REGEX)' $(top)_xsim.log \
			$(if $(strip $(XILINX_SIM_PASS_REGEX)),|| ! grep -E -q '$(XILINX_SIM_PASS_REGEX)' $(top)_xsim.log); then \
			failed="$$failed $(top)"; \
		fi; \
	) \
	if [ -n "$$failed" ]; then echo "[xilinx_all] simulation failed:$$failed" 1>&2; exit 1; fi
	touch $@

# As with verilator_all, a unit Makefile may repeat this rule.
xilinx_all: .xilinx.simulate.timestamp

#----------------------------------------------------------------------------------------
# Questa Simulator (https://www.questasim.com/)
#----------------------------------------------------------------------------------------
.questa.create_libraries.timestamp: display_design_information
	@if [ "$(QUESTA_AVAILABLE)" = "0" ]; then \
		echo "[questa] ERROR: QuestaSim not found. Set QUESTA_HOME to a valid install root." 1>&2; \
		exit 1; \
	fi
	touch modelsim.ini
	$(VLIB) \
		$(IP_NAME)_$(UNIT_NAME)_work
	touch $@

.questa.map_libraries.timestamp: .questa.create_libraries.timestamp
	$(VMAP) work $(IP_NAME)_$(UNIT_NAME)_work
	$(VMAP) mtiUvm $(QUESTA_UVM_LIB_WIN)
	touch $@

# The unit's include directories go to vlog in an argument file: a unit with
# hundreds of them (mips32_1) passed Windows' 32,767-character command-line
# limit, and vlog.exe then failed with "Invalid argument".
.questa.comp_sv.timestamp: .questa.map_libraries.timestamp
	@printf '%s\n' $(addprefix +incdir+,$(QUESTA_VERILOG_INCLUDE)) > .questa_incdirs.f
	@# The sources go in a file list too: a unit with many (consoles/ps1, all of
	@# mips32_1) made vlog.exe's command line longer than Windows' 32,767 characters
	@# (VER-061). Each path is quoted: under WSL they are //wsl.localhost/... paths,
	@# and vlog reads a line of an argument file that starts with // as a comment,
	@# so unquoted it saw no sources and printed its help.
	@printf '"%s"\n' $(QUESTA_VERILOG_HDL_FILES) $(QUESTA_VERILOG_HVL_FILES) > .questa_files.f
	$(VLOG) \
		-64 \
		-sv \
		-suppress 12110 \
		-L mtiUvm \
		+incdir+$(QUESTA_UVM_SRC_WIN) \
		-f .questa_incdirs.f \
		-L xil_defaultlib \
		-L uvm \
		-L xilinx_vip \
		-L unisims_ver \
		-L unimacro_ver \
		-L secureip \
		-L xpm \
		+define+YEAR=$(YEAR) \
		+define+MONTH=$(MONTH) \
		+define+DAY=$(DAY) \
		+define+HOUR=$(HOUR) \
		+define+MINUTE=$(MINUTE) \
		+define+SECOND=$(SECOND) \
		-f .questa_files.f
	$(if $(strip $(C_FILES)), \
		$(QUESTA_VSIM_ENV) $(VLOG) -64 \
			$(if $(QUESTA_DPI_CC),-dpicpppath $(QUESTA_DPI_CC)) \
			-ccflags "$(addprefix -I,$(call to_win_list,$(C_INCLUDE)))" \
			$(call to_win_list,$(C_FILES)))
	touch $@

.questa.simulate.timestamp: .questa.comp_sv.timestamp
	failed=; \
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(QUESTA_VSIM_ENV) $(VSIM) \
			-work $(IP_NAME)_$(UNIT_NAME)_work \
			-L mtiUvm \
			$(if $(QUESTA_DPI_CC),-dpicpppath $(QUESTA_DPI_CC)) \
			$(VSIM_GENERICS) \
			-c \
			-title "$(IP_NAME)_$(top)" \
			-do "run -all;" \
			-voptargs=$(QUESTA_VOPTARGS) \
			-t ps \
			$(top)_tb \
			| tee $(IP_NAME)_$(top)_vsim.log \
		&& ! $(call sim_log_fails,$(IP_NAME)_$(top)_vsim.log,$(QUESTA_SIM_FAIL_REGEX)) \
		&& grep -aqiE '\b(pass(ed|es)?|ok)\b' $(IP_NAME)_$(top)_vsim.log \
		|| failed="$$failed $(top)"; \
	) \
	if [ -n "$$failed" ]; then echo "[questa] simulation failed:$$failed" 1>&2; exit 1; fi
	touch $@

# As with verilator_all, a unit Makefile may repeat `questa_all:
# .questa.simulate.timestamp`. Without a rule, a unit that left it out printed "Nothing
# to be done" and exited 0 (VER-060). A unit whose benches are not TOPS (a category
# Makefile that runs the units below it, or gate targets with their own file lists)
# sets QUESTA_ALL_TARGETS to the targets that run them instead, and does not repeat
# the rule; questa_all then builds no TOPS. The choice is made when the recipe runs,
# so QUESTA_ALL_TARGETS may be set after this file is included (VER-061). In a unit that
# repeats the rule the benches have run by then, as a prerequisite ($^), and a second make
# would run them all again.
questa_all:
	@if [ -n "$(strip $(QUESTA_ALL_TARGETS))" ]; then \
		$(MAKE) --no-print-directory $(QUESTA_ALL_TARGETS); \
	elif [ -z "$(filter .questa.simulate.timestamp,$^)" ]; then \
		$(MAKE) --no-print-directory .questa.simulate.timestamp; \
	fi

.questa.gui_simulate.timestamp: .questa.comp_sv.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(VSIM) \
			-work $(IP_NAME)_$(UNIT_NAME)_work \
			-L mtiUvm \
			$(VSIM_GENERICS) \
			-title "$(IP_NAME)_$(top)" \
			-do "log -r /*; run -all;" \
			-voptargs=+acc \
			-t ps \
			$(top)_tb \
			| tee $(IP_NAME)_$(top)_vsim_gui.log; \
	)
	touch $@

#----------------------------------------------------------------------------------------
# Synopsys VCS Simulator
# One-step compile+elab: each TOPS entry becomes <top>_tb.simv at the cwd.
# Source files use native Linux paths (no wslpath translation needed).
#----------------------------------------------------------------------------------------
.vcs.compile.timestamp: display_design_information
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(VCS) \
			-sverilog \
			-full64 \
			-timescale=1ns/1ps \
			$(VCS_MFCU) \
			-ntb_opts $(VCS_NTB_UVM_OPT) \
			$(VCS_DEBUG) \
			$(addprefix +incdir+,$(VERILOG_INCLUDE)) \
			$(addprefix +incdir+,$(VCS_SOURCE_DIRS)) \
			+define+YEAR=$(YEAR) \
			+define+MONTH=$(MONTH) \
			+define+DAY=$(DAY) \
			+define+HOUR=$(HOUR) \
			+define+MINUTE=$(MINUTE) \
			+define+SECOND=$(SECOND) \
			$(addprefix -pvalue+$(top)_tb.,$(VCS_PARAMS)) \
			-top $(top)_tb \
			-o $(top)_tb.simv \
			-l $(top)_vcs_compile.log \
			$(VCS_ORDERED_HDL_FILES) \
			$(VCS_ORDERED_HVL_FILES); \
	)
	touch $@

.vcs.simulate.timestamp: .vcs.compile.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		./$(top)_tb.simv \
			-l $(top)_vcs_sim.log; \
	)
	touch $@

.vcs.gui_simulate.timestamp: .vcs.compile.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		./$(top)_tb.simv \
			-gui=verdi \
			-l $(top)_vcs_sim_gui.log; \
	)
	touch $@

# Convenience aliases (parallel to verilator_all / questa_all / xilinx_all above).
# Defined here so a unit can just `make vcs_all` after including tools.mk without
# local plumbing.
vcs_all: .vcs.simulate.timestamp
vcs_gui: .vcs.gui_simulate.timestamp

# Treat these log signatures as smoke failures even when simulator exits 0.
# The UVM error/fatal terms match only a non-zero count in the end-of-test report
# ("UVM_ERROR : 1460"), never the "UVM_FATAL :    0" line every clean run prints.
VERILATOR_UVM_SMOKE_FAIL_REGEX ?= ^UVM_(ERROR|FATAL) +: *[1-9]|\[PH_TIMEOUT\]|RUNPHSTIME|SIMULATION FAIL

#----------------------------------------------------------------------------------------
# Verilator (https://www.veripool.org/verilator/)
#----------------------------------------------------------------------------------------
# The source list is written once per recipe, as the shell's "$$@" (some Makefiles use plain
# sh, which has no arrays): repeated for each top, it took the 32X's 16 benches past Linux's
# 128 KB limit on one argument.
.verilator.lint.timestamp: display_design_information
	set -- $(addprefix -I,$(VERILOG_INCLUDE)) $(VERILATOR_UVM_PKG) $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES); \
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(VERILATOR) \
			--lint-only \
			--Wall \
			-Wno-fatal \
			-sv \
			$(VERILATOR_TIMING) \
			$(VERILATOR_UVM_INC) \
			$(VERILATOR_DEFINES) \
			--top-module $(top) \
			"$$@" \
			2>&1 | tee $(top)_verilator_lint.log; \
	)
	touch $@

# Both recipes run every top, then fail if any of them failed, naming them; the
# timestamp is touched only when all of them succeeded. An empty TOPS fails, so a
# unit with no bench cannot pass by building nothing. A bench that exits 0 without
# printing a PASS line also fails, since it may not have simulated anything.
# A unit whose benches run from its own targets (gate or check targets with their own
# file lists) sets VERILATOR_ALL_TARGETS to them and adds them to verilator_all's
# prerequisites; these two recipes then build no TOPS (VER-059).
VL_ALL_TOPS = $(if $(strip $(VERILATOR_ALL_TARGETS)),,$(TOPS))
.verilator.compile.timestamp: display_design_information
	@if [ -z "$(strip $(VL_ALL_TOPS))$(strip $(VERILATOR_ALL_TARGETS))" ]; then echo "[verilator] TOPS is empty: this Makefile names no testbench" 1>&2; exit 1; fi
	failed=; \
	set -- $(addprefix -I,$(VERILOG_INCLUDE)) $(VERILATOR_UVM_PKG) $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES) $(VERILATOR_EXTRA_SRCS); \
	$(foreach top, $(VL_ALL_TOPS), \
		set -o pipefail; \
		$(VERILATOR) \
			--binary \
			--Wall \
			-Wno-fatal \
			-sv \
			$(VERILATOR_TIMING) \
			--trace \
			-j $(VERILATOR_BUILD_JOBS) \
			$(if $(strip $(VERILATOR_CFLAGS)),-CFLAGS "$(VERILATOR_CFLAGS)",) \
			$(if $(strip $(VERILATOR_EXTRA_SRCS)),$(if $(strip $(C_INCLUDE)),-CFLAGS "$(addprefix -I,$(C_INCLUDE))",),) \
			$(VERILATOR_UVM_INC) \
			$(VERILATOR_DEFINES) \
			-DYEAR=$(YEAR) \
			-DMONTH=$(MONTH) \
			-DDAY=$(DAY) \
			-DHOUR=$(HOUR) \
			-DMINUTE=$(MINUTE) \
			-DSECOND=$(SECOND) \
			--top-module $(top)_tb \
			--Mdir obj_dir_$(top) \
			-o V$(top)_tb \
			"$$@" \
			2>&1 | tee $(top)_verilator_compile.log || failed="$$failed $(top)"; \
	) \
	if [ -n "$$failed" ]; then echo "[verilator] build failed:$$failed" 1>&2; exit 1; fi
	touch $@

# A bench that reports a failure but exits 0 fails (BUG-079). SIM_FAIL_REGEX, shared by
# verilator_all and questa_all, matches: a simulator error or fatal; a nonzero UVM error
# count; SIMULATION FAIL; a [FAIL]/[FAILED]/[TIMEOUT] tag; a line that starts, after any
# tags, with FAIL/FAILED/FAILURE/TIMEOUT; an upper-case failure word after a nonzero count
# ("3 ERRORS", not the "320" in "PASS: 320  FAIL: 0"); a failure word followed by : or =
# and a nonzero count ("errors = 2", "Mismatches: 5"); "tests FAILED". A tag straight
# after another tag (axim_master_bfm's "[AXI_BFM][FAIL]", its log of the error responses
# it expects) is not a test result. UVM_INFO lines are skipped (sim_log_fails): UVM
# benches report failures with UVM_ERROR, and their statistics ("SC Failures: 4" counts
# store-conditionals that failed by design) are not results.
SIM_FAIL_REGEX ?= \*\* (Fatal|Error)|UVM_(ERROR|FATAL) *: *[1-9]|SIMULATION FAIL|(^|[^]])\[(FAIL(ED)?|TIMEOUT)\]|^[\# ]*(\[[^]]*\] *)*(FAIL(ED|URE)?|TIMEOUT)\b|\b[1-9][0-9]* +(tests? +|checks? +)?(FAIL(ED|S|URES?)?|ERRORS?|MISMATCH(ES)?)([^:=A-Za-z]|$$)|\b(FAIL(ED|S|URES)?|ERRORS?|MISMATCH(ES)?|[Ff]ail(ed|s|ures)?|[Ee]rrors?|[Mm]ismatch(es)?) *[:=] *[1-9]|\b(tests?|checks?) +FAILED\b|^%(Error|Fatal)
VERILATOR_SIM_FAIL_REGEX ?= $(SIM_FAIL_REGEX)
QUESTA_SIM_FAIL_REGEX    ?= $(SIM_FAIL_REGEX)
# $(call sim_log_fails,<log>,<regex>): true when the log, less its UVM_INFO lines, matches.
# The `|| true` keeps a SIGPIPE from the first grep (grep -q stops early) out of pipefail.
sim_log_fails = { grep -avE '^(\# )?UVM_INFO' $(1) || true; } | grep -aqE '$(2)'

.verilator.simulate.timestamp: .verilator.compile.timestamp
	failed=; \
	$(foreach top, $(VL_ALL_TOPS), \
		set -o pipefail; \
		if ./obj_dir_$(top)/V$(top)_tb | tee $(top)_verilator_sim.log; then \
			if $(call sim_log_fails,$(top)_verilator_sim.log,$(VERILATOR_SIM_FAIL_REGEX)); then \
				echo "[verilator] $(top): exited 0 but its log reports a failure" 1>&2; failed="$$failed $(top)"; \
			elif ! grep -qiE '\b(pass(ed|es)?|ok)\b' $(top)_verilator_sim.log; then \
				echo "[verilator] $(top): exited 0 with no PASS line" 1>&2; failed="$$failed $(top)"; \
			fi; \
		else \
			failed="$$failed $(top)"; \
		fi; \
	) \
	if [ -n "$$failed" ]; then echo "[verilator] simulation failed:$$failed" 1>&2; exit 1; fi
	touch $@

# Every unit runs its benches with `make verilator_all`; a unit Makefile may repeat
# this rule. Without it, a unit that left it out printed "Nothing to be done" and
# exited 0.
verilator_all: .verilator.simulate.timestamp

.verilator.uvm_smoke.timestamp: .verilator.compile.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		if [ "$(VERILATOR_UVM_SMOKE_USE_GDB)" = "1" ] && [ -n "$(GDB)" ]; then \
			$(GDB) -q -batch -ex run -ex "bt 20" --args ./obj_dir_$(top)/V$(top)_tb \
				2>&1 | tee $(top)_verilator_uvm_smoke.log; \
		else \
			./obj_dir_$(top)/V$(top)_tb \
				| tee $(top)_verilator_uvm_smoke.log; \
		fi; \
		if grep -E -q "$(VERILATOR_UVM_SMOKE_FAIL_REGEX)" $(top)_verilator_uvm_smoke.log; then \
			echo "[FAIL] $(top): detected UVM smoke failure signature in $(top)_verilator_uvm_smoke.log" 1>&2; \
			exit 1; \
		fi; \
	)
	touch $@

verilator_uvm_smoke: .verilator.uvm_smoke.timestamp

# Stable recipe for flaky host/tool interactions:
# - clean generated artifacts
# - disable ccache
# - force non-debug execution path
# - warn early if fallback compiler likely lacks coroutine support
verilator_uvm_smoke_stable:
	@set -e; \
	if [[ " $(VERILATOR_UVM_QUESTA_FALLBACK_UNITS) " == *" $(UNIT_NAME) "* ]]; then \
		echo "[INFO] UNIT_NAME=$(UNIT_NAME): using Questa fallback for stable UVM smoke."; \
		$(MAKE) .questa.simulate.timestamp; \
		exit $$?; \
	fi; \
	run_compile() { \
		if command -v scl >/dev/null 2>&1; then \
			CCACHE_DISABLE=1 scl enable gcc-toolset-14 -- $(MAKE) .verilator.compile.timestamp; \
		else \
			if ! "$${CXX:-g++}" -x c++ -fcoroutines - -c -o /dev/null </dev/null >/dev/null 2>&1; then \
				echo "[WARN] 'scl' not found and CXX='$${CXX:-g++}' does not accept -fcoroutines." 1>&2; \
				echo "[WARN] Verilator timing builds may fail. Install/enable gcc-toolset-14 or set CXX to a newer compiler." 1>&2; \
			fi; \
			CCACHE_DISABLE=1 $(MAKE) .verilator.compile.timestamp; \
		fi; \
	}; \
	run_smoke() { \
		for top in $(TOPS); do \
			set -o pipefail; \
			if [ "$(VERILATOR_UVM_SMOKE_USE_GDB)" = "1" ] && [ -n "$(GDB)" ]; then \
				$(GDB) -q -batch -ex run -ex "bt 20" --args ./obj_dir_$$top/V$$top\_tb \
					2>&1 | tee $$top\_verilator_uvm_smoke.log; \
			else \
				./obj_dir_$$top/V$$top\_tb \
					| tee $$top\_verilator_uvm_smoke.log; \
			fi; \
			if grep -E -q "$(VERILATOR_UVM_SMOKE_FAIL_REGEX)" $$top\_verilator_uvm_smoke.log; then \
				echo "[FAIL] $$top: detected UVM smoke failure signature in $$top\_verilator_uvm_smoke.log" 1>&2; \
				return 1; \
			fi; \
		done; \
		touch .verilator.uvm_smoke.timestamp; \
	}; \
	if ! run_compile || ! run_smoke; then \
		echo "[WARN] Stable smoke first attempt failed; retrying once after clean." 1>&2; \
		$(MAKE) clean_global; \
		run_compile; \
		run_smoke; \
	fi

#----------------------------------------------------------------------------------------
# ASIC flow aliases
#----------------------------------------------------------------------------------------
synthesize_design: librelane_synth

layout: librelane

#----------------------------------------------------------------------------------------
# Register-map / memory-map generation (PeakRDL)
# Requires: pip install peakrdl peakrdl-regblock peakrdl-c peakrdl-html peakrdl-ipxact
#
# All paths default to unit-name-derived locations under the per-unit dir; a
# unit Makefile can override any of RDL_SRC / RDL_GEN_DIR / RDL_C_HEADER /
# RDL_IPXACT_OUT / RDL_REGBLOCK_CPUIF before including tools.mk.
#
# rdl-regblock is on by default; units that expose only a memory window (no
# register file - peakrdl-regblock has nothing to generate) opt out with
# RDL_REGBLOCK_ENABLE := 0 before the include.
#----------------------------------------------------------------------------------------
RDL_SRC             ?= $(THIS_MAKEFILE_DIRECTORY)rdl/$(UNIT_NAME).rdl
RDL_GEN_DIR         ?= $(THIS_MAKEFILE_DIRECTORY)rdl/gen
RDL_C_HEADER        ?= $(RDL_GEN_DIR)/$(UNIT_NAME)_regs.h
RDL_IPXACT_OUT      ?= $(THIS_MAKEFILE_DIRECTORY)ipxact/memoryMap.xml
RDL_REGBLOCK_ENABLE ?= 1
RDL_REGBLOCK_CPUIF  ?= axi4-lite

rdl-regblock: $(RDL_SRC)
	@mkdir -p $(RDL_GEN_DIR)
	peakrdl regblock $(RDL_SRC) -o $(RDL_GEN_DIR) --cpuif $(RDL_REGBLOCK_CPUIF)

rdl-header: $(RDL_SRC)
	@mkdir -p $(RDL_GEN_DIR)
	peakrdl c-header $(RDL_SRC) -o $(RDL_C_HEADER)

rdl-html: $(RDL_SRC)
	@mkdir -p $(RDL_GEN_DIR)/docs
	peakrdl html $(RDL_SRC) -o $(RDL_GEN_DIR)/docs

rdl-ipxact: $(RDL_SRC)
	@mkdir -p $(dir $(RDL_IPXACT_OUT))
	peakrdl ipxact $(RDL_SRC) -o $(RDL_IPXACT_OUT)

rdl-all: $(if $(filter 1,$(RDL_REGBLOCK_ENABLE)),rdl-regblock) rdl-header rdl-html rdl-ipxact

rdl-clean:
	-rm -rf $(RDL_GEN_DIR)
	-rm -f  $(RDL_IPXACT_OUT)

#----------------------------------------------------------------------------------------
# GTKWave waveform viewer (https://gtkwave.sourceforge.io/)
#----------------------------------------------------------------------------------------
open_waveforms:
	gtkwave \
		--rcvar 'fontname_signals Monospace 15' \
		--rcvar 'fontname_waves Monospace 15' \
		--rcvar 'fill_waveform 1' \
		--rcvar 'left_justify_sigs 1' \
		--optimize \
		--cpu=8 \
		--dump="$(TOP_NAME).vcd" \
		--save="doc/debug.gtkw"

endif # IADTM_IP_TOOLS_MK
