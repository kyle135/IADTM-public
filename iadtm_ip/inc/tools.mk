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
export XILINX_VERSION     := 2023.2
XILINX_HOME_CANDIDATES    := /NAS/tools/xilinx /NAS/tools/Xilinx
XILINX_HOME_FOUND         := $(firstword $(foreach _d,$(XILINX_HOME_CANDIDATES),$(if $(wildcard $(_d)),$(_d))))
export XILINX_HOME        := $(if $(XILINX_HOME_FOUND),$(XILINX_HOME_FOUND),/NAS/tools/xilinx)
export XILINX_VIVADO_HOME := $(XILINX_HOME)/Vivado/$(XILINX_VERSION)
export XILINX_VIVADO_BIN  := $(XILINX_VIVADO_HOME)/bin
export PATH               := $(PATH):$(XILINX_VIVADO_BIN)

export XVLOG := $(XILINX_VIVADO_BIN)/xvlog
export XELAB := $(XILINX_VIVADO_BIN)/xelab
export XSIM  := $(XILINX_VIVADO_BIN)/xsim

#----------------------------------------------------------------------------------------
# Mentor Graphics Questa Simulator
#----------------------------------------------------------------------------------------
# Libero-only Questa configuration.
# If QUESTA_HOME is not provided by the caller, default to a common WSL-visible
# Windows install root. Support both Linux-native and Windows (.exe) binaries.
QUESTA_HOME ?= /mnt/c/Microchip/Libero_SoC_2025.1/QuestaSim_Pro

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
# On non-WSL hosts, to_win is the identity so the Linux Xilinx/iverilog/
# verilator flows stay unaffected.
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
# Icarus Verilog Tools
#----------------------------------------------------------------------------------------
export IVERILOG := $(shell which iverilog 2>/dev/null)
export VVP      := $(shell which vvp     2>/dev/null)

#----------------------------------------------------------------------------------------
# Verilator Tools
#----------------------------------------------------------------------------------------
VERILATOR_HOME ?= /NAS/tools/verilator/5.048
SV2V_HOME      ?= /NAS/tools/sv2v-linux
SURFER_HOME    ?= /NAS/tools/surfer

#----------------------------------------------------------------------------------------
# LibreLane compatibility
#----------------------------------------------------------------------------------------
# LibreLane is the preferred ASIC implementation flow going forward.
# Keep the local install path explicit so users can migrate off ORFS without Docker.
LIBRELANE_HOME   ?= /NAS/tools/librelane
LIBRELANE_PYTHON ?= $(LIBRELANE_HOME)/venv/bin/python
LIBRELANE_CMD    ?= $(LIBRELANE_PYTHON) -m librelane

export VERILATOR := $(firstword $(wildcard $(VERILATOR_HOME)/bin/verilator) $(shell which verilator 2>/dev/null))
export SV2V      := $(firstword $(wildcard $(SV2V_HOME)/sv2v) $(shell which sv2v 2>/dev/null))
export SURFER    := $(firstword $(wildcard $(SURFER_HOME)/bin/surfer) $(shell which surfer 2>/dev/null))
export GDB       := $(shell which gdb 2>/dev/null)

# Optional UVM source tree for Verilator flows.
# Override per-invocation if needed: make UVM_SRC=/path/to/uvm/src .verilator.compile.timestamp
UVM_SRC ?= /NAS/users/kgilsdorf/IADTM/iadtm_ip/doc/Languages/UVM/1800.2-2020.3.0/src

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

# Number of compile jobs used by Verilator-generated builds.
# Default uses all local cores; batch runners may override this to avoid
# nested over-parallelization when running multiple units concurrently.
VERILATOR_BUILD_JOBS ?= $(shell nproc 2>/dev/null || echo 4)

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
# OpenROAD Synthesis Tools
# Primary synthesis flow: OpenROAD Flow Scripts (ORFS)
#   https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts
#   Installed at: /NAS/tools/openroad
#   Invoke via:   make orfs_synth   (or make synthesize_design in unit Makefiles)
#
# The ORFS installation bundles its own Yosys build with the slang plugin
# (share/yosys/plugins/slang.so).  We always prefer that binary so units
# that set ORFS_FRONTEND := slang get the right plugin automatically.
# ORFS's env.sh also prepends dependencies/bin/yosys (for python3.11), and
# that one wins `which yosys` but lacks slang — so we probe the install path
# explicitly rather than relying on PATH ordering.
OPENSOURCE_HOME ?= /NAS/tools/opensource
OPENROAD_HOME   ?= /NAS/tools/openroad
ORFS_ROOT       ?= $(OPENROAD_HOME)
export OPENROAD := $(wildcard $(ORFS_ROOT)/tools/install/OpenROAD/bin/openroad)
OPENSTA := $(firstword $(wildcard $(ORFS_ROOT)/tools/install/OpenROAD/bin/sta) $(shell which sta 2>/dev/null))
_ORFS_YOSYS := $(wildcard $(ORFS_ROOT)/tools/install/yosys/bin/yosys)
ORFS_RUNTIME_LIB_DIRS := $(strip \
	$(wildcard $(ORFS_ROOT)/dependencies/lib64) \
	$(wildcard $(ORFS_ROOT)/dependencies/lib) \
	$(wildcard $(ORFS_ROOT)/tools/install/OpenROAD/lib))
ORFS_RUNTIME_ENV = LD_LIBRARY_PATH=$(subst $(space),:,$(strip $(ORFS_RUNTIME_LIB_DIRS))):$$LD_LIBRARY_PATH
ifneq ($(_ORFS_YOSYS),)
export YOSYS := $(_ORFS_YOSYS)
else
export YOSYS := $(shell which yosys 2>/dev/null)
endif
export KLAYOUT := $(shell which klayout 2>/dev/null)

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
        iverilog_compile_for_simulation iverilog_command_line_simulation \
	iverilog_all questa_all xilinx_all vcs_all vcs_gui synthesize_design \
		verilator_uvm_smoke \
		orfs_synth orfs_pnr orfs_sta orfs_sta_fresh orfs_gds orfs_layout \
        rdl-regblock rdl-header rdl-html rdl-ipxact rdl-all rdl-clean

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
clean_global : clean
	@rm -rf .questa* .xilinx* .vivado* .vitis* .xvlog* .xelab* .xsim* .iverilog* .verilator* .vcs* .yosys* *.log *.timestamp
	@rm -rf $(IP_NAME)_$(UNIT_NAME)_work
	@rm -rf obj_dir*
	@rm -rf csrc *.daidir *.simv *.simv.daidir ucli.key vc_hdrs.h novas.* verdiLog DVEfiles modelsim.ini .sv_lib_dpi.flag dpi.so
	@rm -f .orfs.synth.timestamp *_orfs.json *_orfs_netlist.v *_orfs_synth.log
	@rm -f *_sta.sdc *_sta_openroad.tcl *_sta_opensta.tcl *_sta_openroad.log *_sta_opensta.log

display_tools : clean_global
	@echo "[iVerilog]            $(IVERILOG)"
	@echo "[VVP]                 $(VVP)"
	@echo "[Verilator]           $(VERILATOR)"
	@echo "[LibreLane]           $(LIBRELANE_CMD)"
	@echo "[OpenROAD Root]       $(ORFS_ROOT)"
	@echo "[OpenROAD Binary]     $(OPENROAD)"
	@echo "[OpenROAD Yosys]      $(YOSYS)"
	@echo "[ORFS]                deprecated compatibility flow; prefer LibreLane"
	@echo "[GTKWave]             $(shell which gtkwave  2>/dev/null)"
	@echo "[Vivado]              $(shell which vivado   2>/dev/null)"
	@echo "[QuestaSim Home]      $(QUESTA_HOME)"
	@echo "[QuestaSim VSIM]      $(VSIM)"
	@echo "[QuestaSim VLOG]      $(VLOG)"
	@echo "[VCS]                 $(VCS)"

display_directories: display_tools
	@echo "[IADTM_IP_DIRECTORY]  $(IADTM_IP_DIRECTORY)"

display_files: display_directories
	@echo "[C_INCLUDE]           $(C_INCLUDE)"
	@echo "[C_FILES]             $(C_FILES)"
	@echo "[VERILOG_INCLUDE]     $(VERILOG_INCLUDE)"
	@echo "[VERILOG_HDL_FILES]   $(VERILOG_HDL_FILES)"
	@echo "[VERILOG_HVL_FILES]   $(VERILOG_HVL_FILES)"

display_design_information: display_files
	@echo "[UNIT_NAME]           $(UNIT_NAME)"
	@echo "[TOPS]                $(TOPS)"
	@echo "[TOP_NAME]            $(TOP_NAME)"

#----------------------------------------------------------------------------------------
# Xilinx Vivado Simulator (https://www.xilinx.com/products/design-tools/vivado.html)
#----------------------------------------------------------------------------------------
.xilinx.comp_sv.timestamp: display_design_information
	set -o pipefail; \
	$(XVLOG) \
		-sv \
		-uvm_version 1.2 \
		-log xvlog_$(TOP_NAME)_tb.log \
		$(addprefix +incdir+,$(filter $(wildcard %),$(VERILOG_INCLUDE))) \
		$(XILINX_VIVADO_HOME)/ids_lite/ISE/verilog/src/glbl.v \
		$(VERILOG_HDL_FILES) \
		$(VERILOG_HVL_FILES) \
		| tee $(TOP_NAME)_xvlog.log;
	touch $@

## https://docs.amd.com/r/en-US/ug900-vivado-logic-simulation/xsc-Compiler
.xilinx.comp_c.timestamp: .xilinx.comp_sv.timestamp
	@if echo "$(ALL_C_FILES)" | grep -q '[^[:space:]]'; then \
		echo "-sv_lib dpi.so" > .sv_lib_dpi.flag; \
		xsc \
		-work $(UNIT_NAME) \
		$(addprefix --gcc_compile_options -I,$(C_INCLUDE)) \
		$(C_FILES); \
		mv ./xsim.dir/$(UNIT_NAME)/xsc/dpi.so dpi.so; \
	else \
		echo "[INFO] No C files to compile (ALL_C_FILES is empty or whitespace). Skipping C compilation."; \
		echo "" > .sv_lib_dpi.flag; \
	fi
	touch $@

.xilinx.elab.timestamp: .xilinx.comp_c.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		SV_LIB_DPI=$$(cat .sv_lib_dpi.flag); \
		$(XELAB) \
			$$SV_LIB_DPI \
			-uvm_version 1.2 \
			-mt 4 \
			-timescale "1ns/1ps" \
			-O0 \
			-L xil_defaultlib \
			-L uvm \
			-L xilinx_vip \
			-L unisims_ver \
			-L unimacro_ver \
			-L secureip \
			-L xpm \
			-snapshot $(top)_tb_snapshot \
			-top $(top)_tb glbl \
			| tee $(top)_xelab.log; \
	)
	touch $@

.xilinx.simulate.timestamp: .xilinx.elab.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(XSIM) \
			-R \
			$(top)_tb_snapshot \
			| tee $(top)_xsim.log; \
	)
	touch $@

.xilinx.gui_simulate.timestamp: .xilinx.elab.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(XSIM) \
			--gui \
			$(top)_tb_snapshot \
			| tee $(top)_xsim_gui.log; \
	)
	touch $@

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

.questa.comp_sv.timestamp: .questa.map_libraries.timestamp
	$(VLOG) \
		-64 \
		-sv \
		-suppress 12110 \
		-L mtiUvm \
		+incdir+$(QUESTA_UVM_SRC_WIN) \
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
		$(QUESTA_VERILOG_HDL_FILES) \
		$(QUESTA_VERILOG_HVL_FILES)
	touch $@

.questa.simulate.timestamp: .questa.comp_sv.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(VSIM) \
			-work $(IP_NAME)_$(UNIT_NAME)_work \
			-L mtiUvm \
			$(VSIM_GENERICS) \
			-c \
			-title "$(IP_NAME)_$(top)" \
			-do "run -all;" \
			-voptargs=+acc \
			-t ns \
			$(top)_tb \
			| tee $(IP_NAME)_$(top)_vsim.log; \
	)
	touch $@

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
			-t ns \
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

# Convenience aliases (parallel to questa_all / xilinx_all that units
# customarily declare in their own Makefile).  Defined here so a unit can
# just `make vcs_all` after including tools.mk without local plumbing.
vcs_all: .vcs.simulate.timestamp
vcs_gui: .vcs.gui_simulate.timestamp

#----------------------------------------------------------------------------------------
# iVerilog simulator (https://iverilog.icarus.com/)
#----------------------------------------------------------------------------------------
.iverilog.compile.timestamp: display_design_information
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(IVERILOG) \
			-g2012 \
			-Wall \
			$(addprefix -I,$(VERILOG_INCLUDE)) \
			-DYEAR=$(YEAR) \
			-DMONTH=$(MONTH) \
			-DDAY=$(DAY) \
			-DHOUR=$(HOUR) \
			-DMINUTE=$(MINUTE) \
			-DSECOND=$(SECOND) \
			-s $(top)_tb \
			-o $(top)_tb.vvp \
			$(VERILOG_HDL_FILES) \
			$(VERILOG_HVL_FILES) \
			| tee $(top)_iverilog.log; \
	)
	touch $@

.iverilog.simulate.timestamp: .iverilog.compile.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(VVP) \
			-n \
			$(top)_tb.vvp \
			| tee $(top)_vvp.log; \
	)
	touch $@

.iverilog.lint.timestamp: display_design_information
	$(foreach top, $(TOPS), \
		$(IVERILOG) \
			-g2012 \
			-Wall \
			-t null \
			$(addprefix -I,$(VERILOG_INCLUDE)) \
			-s $(top)_tb \
			$(VERILOG_HDL_FILES) \
			$(VERILOG_HVL_FILES) \
			| tee $(top)_iverilog_lint.log; \
	)
	touch $@

# Legacy aliases
iverilog_compile_for_simulation: .iverilog.compile.timestamp
iverilog_command_line_simulation: .iverilog.simulate.timestamp

# Treat these log signatures as smoke failures even when simulator exits 0.
VERILATOR_UVM_SMOKE_FAIL_REGEX ?= UVM_FATAL|\[PH_TIMEOUT\]|RUNPHSTIME|SIMULATION FAIL

#----------------------------------------------------------------------------------------
# Verilator (https://www.veripool.org/verilator/)
#----------------------------------------------------------------------------------------
.verilator.lint.timestamp: display_design_information
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		$(VERILATOR) \
			--lint-only \
			--Wall \
			-Wno-fatal \
			-sv \
			$(VERILATOR_TIMING) \
			$(addprefix -I,$(VERILOG_INCLUDE)) \
			$(VERILATOR_UVM_INC) \
			$(VERILATOR_DEFINES) \
			--top-module $(top) \
			$(VERILATOR_UVM_PKG) \
			$(VERILOG_HDL_FILES) \
			$(VERILOG_HVL_FILES) \
			2>&1 | tee $(top)_verilator_lint.log; \
	)
	touch $@

.verilator.compile.timestamp: display_design_information
	$(foreach top, $(TOPS), \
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
			$(addprefix -I,$(VERILOG_INCLUDE)) \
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
			$(VERILATOR_UVM_PKG) \
			$(VERILOG_HDL_FILES) \
			$(VERILOG_HVL_FILES) \
			$(VERILATOR_EXTRA_SRCS) \
			2>&1 | tee $(top)_verilator_compile.log; \
	)
	touch $@

.verilator.simulate.timestamp: .verilator.compile.timestamp
	$(foreach top, $(TOPS), \
		set -o pipefail; \
		./obj_dir_$(top)/V$(top)_tb \
			| tee $(top)_verilator_sim.log; \
	)
	touch $@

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
# Deprecated OpenROAD-flow-scripts compatibility layer
# (https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts)
#----------------------------------------------------------------------------------------
# LibreLane is now the preferred ASIC implementation flow; keep ORFS as a
# compatibility path for existing unit Makefiles until they are migrated.
# This layer still drives the ORFS-bundled Yosys/OpenROAD binaries so existing
# `make synthesize_design` / `make orfs_*` call sites continue to work.
#
# Override ORFS_PLATFORM to retarget the compatibility flow:
#   sky130hd, nangate45, asap7, gf180, ihp-sg13g2
ORFS_ROOT         ?= $(OPENROAD_HOME)/OpenROAD-flow-scripts
# Support both common ORFS layouts:
# 1) /NAS/tools/openroad/OpenROAD-flow-scripts/flow/platforms
# 2) /NAS/tools/openroad/flow/platforms
ifeq ($(wildcard $(ORFS_ROOT)/flow/platforms),)
ifneq ($(wildcard $(OPENROAD_HOME)/flow/platforms),)
ORFS_ROOT := $(OPENROAD_HOME)
endif
endif
ORFS_PLATFORM     ?= sky130hd
ORFS_PLATFORM_DIR := $(ORFS_ROOT)/flow/platforms/$(ORFS_PLATFORM)
# Pick the typical-corner .lib by convention (tt_* for sky130, *typical* for nangate45).
ORFS_LIBERTY      := $(firstword \
                       $(wildcard $(ORFS_PLATFORM_DIR)/lib/*tt_*.lib) \
                       $(wildcard $(ORFS_PLATFORM_DIR)/lib/*typical*.lib) \
                       $(wildcard $(ORFS_PLATFORM_DIR)/lib/*.lib))

# Set ORFS_PRESERVE_MEMORIES := 1 in the unit Makefile (before the include)
# to keep inferred memories as memory primitives instead of letting
# `synth -flatten`'s memory_map step explode every bit into a discrete FF.
# Memory-bearing units (true/simple dual-port memories, caches, FIFOs) set
# this so §9.3 reports a real RAM block count instead of bogus flip-flop counts.
# The "preserve" path runs `synth -run :fine` (stops after `memory -nomap`)
# then completes fine-grained passes manually, skipping memory_map.
ORFS_PRESERVE_MEMORIES ?= 0

# ORFS_ABC_FAST: switch Yosys's abc tech-mapping pass into "fast" mode.
# Default ON because the iadtm_ip survey only cares about cell counts /
# area / FF totals, not silicon-grade quality of results. Fast mode skips
# the iterative re-synthesis loops inside abc; for large designs (mips32_1,
# sha256_hmac, coprocessor_1) this drops synth from hours to minutes with
# ~10-15% area inflation. Set ORFS_ABC_FAST := 0 in a unit Makefile or on
# the command line when chasing optimal mapping for that unit.
ORFS_ABC_FAST     ?= 1
ORFS_ABC_FLAGS    := $(if $(filter 1,$(ORFS_ABC_FAST)),-fast,)

# ORFS_FRONTEND: which Yosys SV reader to use.
#   verilog  - native `read_verilog -sv` (default; fastest, but rejects
#              `parameter string`, advanced packages, and other SV-2017
#              constructs).
#   slang    - the slang plugin shipped with ORFS Yosys
#              (share/yosys/plugins/slang.so). Modern SV frontend; the
#              right choice for units that lean on packages, structs,
#              typed parameters, or interfaces. Set in the unit Makefile
#              before including tools.mk.
ORFS_FRONTEND ?= verilog

# Synthesis top: default to the DUT (UNIT_NAME), not the UVM testbench (TOP_NAME).
# Override with ORFS_TOP := <module_name> in a unit Makefile when UNIT_NAME does
# not match the synthesisable top (e.g., IP-level Makefiles, legacy module names).
ORFS_TOP      ?= $(UNIT_NAME)
# Source files for synthesis: strip UVM/HVL packages and testbench tops that
# Yosys cannot elaborate (they import uvm_pkg and have relative .svh includes).
ORFS_HDL_FILES = $(strip $(foreach f,$(VERILOG_HDL_FILES),$(if $(findstring /hvl/,$(f)),,$(if $(filter %_hvl_pkg.sv %_tb.sv,$(f)),,$(f)))))
# Also keep synthesis include dirs HDL-only. Some unit filelists append HVL/UVM
# include paths to VERILOG_INCLUDE; passing those into read_slang can pull in
# verification-only headers and break synthesis parsing.
ORFS_VERILOG_INCLUDE = $(strip $(foreach inc,$(VERILOG_INCLUDE),$(if $(findstring /hvl/,$(inc)),,$(if $(filter %/hvl,$(inc)),,$(inc)))))
ORFS_INCLUDE_FLAGS   = $(addprefix -I,$(ORFS_VERILOG_INCLUDE))

# Generic STA defaults. Override STA_SDC with a custom constraints file when
# the unit needs more than the auto-generated clock or virtual-clock setup.
STA_CLOCK_PORT        ?= clk
STA_CLOCK_PERIOD      ?= 10
STA_REPORT_PATH_COUNT ?= 3
STA_REPORT_FIELDS     ?= slew cap input_pins fanout
STA_SDC               ?=

synthesize_design:
	@$(MAKE) clean_global
	@$(MAKE) orfs_synth

.orfs.synth.timestamp: display_design_information
	@echo "[orfs_synth] DEPRECATED: use LibreLane via $(LIBRELANE_CMD) for new ASIC work."
	@if [ -z "$(ORFS_LIBERTY)" ]; then \
		echo "[orfs_synth] ERROR: no .lib found under $(ORFS_PLATFORM_DIR)/lib" 1>&2; \
		echo "[orfs_synth] Source /NAS/tools/openroad/env.sh or set ORFS_PLATFORM." 1>&2; \
		exit 1; \
	fi
	@echo "[orfs_synth] PLATFORM = $(ORFS_PLATFORM)"
	@echo "[orfs_synth] LIBERTY  = $(ORFS_LIBERTY)"
	@echo "[orfs_synth] YOSYS    = $(YOSYS)"
	@echo "[orfs_synth] FRONTEND = $(ORFS_FRONTEND)"
	@echo "[orfs_synth] PRESERVE_MEMORIES = $(ORFS_PRESERVE_MEMORIES)"
	@echo "[orfs_synth] ORFS_TOP = $(ORFS_TOP)"
	$(foreach top, $(ORFS_TOP), \
		$(YOSYS) \
			-q \
			$(if $(filter slang,$(ORFS_FRONTEND)),\
			-p "plugin -i slang" \
			-p "read_slang --top $(top) --single-unit -j $(shell nproc) $(ORFS_SLANG_OPTS) $(ORFS_INCLUDE_FLAGS) $(ORFS_HDL_FILES)",\
			-p "read_verilog -sv $(ORFS_INCLUDE_FLAGS) $(ORFS_HDL_FILES)") \
			-p "hierarchy -check -top $(top)" \
			$(if $(filter 1,$(ORFS_PRESERVE_MEMORIES)),\
			-p "synth -top $(top) -flatten -run :fine" \
			-p "opt -fast -full" \
			-p "opt -full" \
			-p "techmap" \
			-p "opt -fast",\
			-p "synth -top $(top) -flatten") \
			-p "dfflibmap -liberty $(ORFS_LIBERTY)" \
			-p "opt" \
			-p "abc $(ORFS_ABC_FLAGS) -liberty $(ORFS_LIBERTY)" \
			-p "opt_clean" \
			-p "stat -liberty $(ORFS_LIBERTY)" \
			-p "write_verilog $(top)_orfs_netlist.v" \
			-p "write_json $(top)_orfs.json" \
			-l $(top)_orfs_synth.log; \
	)
	touch $@

orfs_synth: .orfs.synth.timestamp

# ORFS timing behavior:
# - orfs_sta reuses an existing <top>_orfs_netlist.v after PNR.
# - orfs_sta_fresh forces a fresh ORFS synthesis first.

orfs_sta_fresh: orfs_synth
	@$(MAKE) orfs_sta

orfs_sta: orfs_pnr
	@$(MAKE) .sta.run STA_MODE=orfs_sta

.sta.run:
	@if [ -z "$(OPENSTA)" ]; then \
		echo "[$(STA_MODE)] ERROR: sta binary not found under $(ORFS_ROOT) or in PATH" 1>&2; \
		exit 1; \
	fi
	@set -e; \
	for top in $(ORFS_TOP); do \
		netlist="$${top}_orfs_netlist.v"; \
		sdc_file="$${top}_sta.sdc"; \
		tcl_file="$${top}_$(STA_MODE).tcl"; \
		log_file="$${top}_$(STA_MODE).log"; \
		if [ ! -f "$$netlist" ]; then \
			echo "[$(STA_MODE)] ERROR: synth netlist $$netlist not found. Run make orfs_synth first." 1>&2; \
			exit 1; \
		fi; \
		if [ -n "$(STA_SDC)" ]; then \
			sta_sdc="$(STA_SDC)"; \
		else \
			printf '%s\n' \
				'set clk_port [get_ports -quiet $(STA_CLOCK_PORT)]' \
				'if {[llength $$clk_port] > 0} {' \
				'  create_clock -name core_clk -period $(STA_CLOCK_PERIOD) $$clk_port' \
				'} else {' \
				'  create_clock -name virtual_clk -period $(STA_CLOCK_PERIOD)' \
				'  set_input_delay 0 -clock virtual_clk [all_inputs]' \
				'  set_output_delay 0 -clock virtual_clk [all_outputs]' \
				'}' > "$$sdc_file"; \
			sta_sdc="$$sdc_file"; \
		fi; \
		printf '%s\n' \
			'read_liberty $(ORFS_LIBERTY)' \
			"read_verilog $$netlist" \
			"link_design $$top" \
			"read_sdc $$sta_sdc" \
			'report_worst_slack -max' \
			'report_worst_slack -min' \
			'report_tns' \
			'report_checks -path_delay max -group_path_count $(STA_REPORT_PATH_COUNT) -fields {$(STA_REPORT_FIELDS)} -digits 4' \
			'report_checks -path_delay min -group_path_count $(STA_REPORT_PATH_COUNT) -fields {$(STA_REPORT_FIELDS)} -digits 4' \
			'exit' > "$$tcl_file"; \
		echo "[$(STA_MODE)] TOP = $$top"; \
		echo "[$(STA_MODE)] SDC = $$sta_sdc"; \
		echo "[$(STA_MODE)] ENGINE = $(OPENSTA)"; \
		$(ORFS_RUNTIME_ENV) $(OPENSTA) -exit "$$tcl_file" | tee "$$log_file"; \
	done

#----------------------------------------------------------------------------------------
# OpenROAD place-and-route (layout)
#----------------------------------------------------------------------------------------
# Optional unit-specific TCL hook:
# - If <top>_pnr.tcl exists in the unit directory, run it directly.
# - Otherwise use the generic flow below and emit <top>_placed.def.

ORFS_TLEF      ?= $(firstword $(wildcard $(ORFS_PLATFORM_DIR)/lef/*.tlef))
ORFS_LEF       ?= $(firstword $(wildcard $(ORFS_PLATFORM_DIR)/lef/*merged*.lef) $(wildcard $(ORFS_PLATFORM_DIR)/lef/*.lef))
ORFS_GDS_MERGE ?= $(firstword $(wildcard $(ORFS_PLATFORM_DIR)/gds/*.gds))
ORFS_PNR_SITE  ?= unithd
ORFS_PNR_DIE_LX  ?= 0.0
ORFS_PNR_DIE_LY  ?= 0.0
ORFS_PNR_DIE_UX  ?= 200.0
ORFS_PNR_DIE_UY  ?= 200.0
ORFS_PNR_CORE_LX ?= 10.0
ORFS_PNR_CORE_LY ?= 10.0
ORFS_PNR_CORE_UX ?= 190.0
ORFS_PNR_CORE_UY ?= 190.0
ORFS_PNR_DENSITY ?= 0.60
ORFS_PNR_SIGNAL_LAYERS ?= met1 met2 met3 met4
ORFS_PNR_CLOCK_LAYERS  ?= met3 met4

.orfs.pnr.timestamp: orfs_synth
	@if [ -z "$(OPENROAD)" ] || [ ! -x "$(OPENROAD)" ]; then \
		echo "[orfs_pnr] ERROR: openroad binary not found at $(OPENROAD)" 1>&2; \
		exit 1; \
	fi
	@if [ -z "$(ORFS_TLEF)" ] || [ -z "$(ORFS_LEF)" ]; then \
		echo "[orfs_pnr] ERROR: missing LEF files under $(ORFS_PLATFORM_DIR)/lef" 1>&2; \
		exit 1; \
	fi
	@set -e; \
	for top in $(ORFS_TOP); do \
		netlist="$${top}_orfs_netlist.v"; \
		pnr_tcl="$${top}_orfs_pnr.tcl"; \
		custom_tcl="$${top}_pnr.tcl"; \
		if [ ! -f "$$netlist" ]; then \
			echo "[orfs_pnr] ERROR: missing $$netlist (run make orfs_synth)" 1>&2; \
			exit 1; \
		fi; \
		if [ -f "$$custom_tcl" ]; then \
			echo "[orfs_pnr] TOP=$$top using custom $$custom_tcl"; \
			$(ORFS_RUNTIME_ENV) $(OPENROAD) < "$$custom_tcl" > "$${top}_pnr.log" 2>&1; \
		else \
			echo "[orfs_pnr] TOP=$$top using generic PNR flow"; \
			printf '%s\n' \
				"read_lef $(ORFS_TLEF)" \
				"read_lef $(ORFS_LEF)" \
				"read_liberty $(ORFS_LIBERTY)" \
				"read_verilog $$netlist" \
				"link_design $$top" \
				"set clk_port [get_ports -quiet $(STA_CLOCK_PORT)]" \
				"if {[llength \$$clk_port] > 0} { create_clock -name core_clk -period $(STA_CLOCK_PERIOD) \$$clk_port }" \
				"initialize_floorplan -site $(ORFS_PNR_SITE) -die_area \"$(ORFS_PNR_DIE_LX) $(ORFS_PNR_DIE_LY) $(ORFS_PNR_DIE_UX) $(ORFS_PNR_DIE_UY)\" -core_area \"$(ORFS_PNR_CORE_LX) $(ORFS_PNR_CORE_LY) $(ORFS_PNR_CORE_UX) $(ORFS_PNR_CORE_UY)\"" \
				"make_tracks" \
				"place_pins -hor_layers met3 -ver_layers met2" \
				"global_placement -density $(ORFS_PNR_DENSITY)" \
				"detailed_placement" \
				"set_routing_layers -signal met1-met4 -clock met3-met4" \
				"global_route -guide_file $${top}_route.guide" \
				"detailed_route -output_drc $${top}_drc.rpt -verbose 0" \
				"write_def $${top}_placed.def" \
				"exit" > "$$pnr_tcl"; \
			$(ORFS_RUNTIME_ENV) $(OPENROAD) < "$$pnr_tcl" > "$${top}_pnr.log" 2>&1; \
		fi; \
		if [ -f "$${top}_pnr.def" ] && [ ! -f "$${top}_placed.def" ]; then \
			cp -f "$${top}_pnr.def" "$${top}_placed.def"; \
		fi; \
		if [ -f "$${top}_pnr.gds" ] && [ ! -f "$${top}_placed.gds" ]; then \
			cp -f "$${top}_pnr.gds" "$${top}_placed.gds"; \
		fi; \
		if [ ! -f "$${top}_placed.def" ]; then \
			echo "[orfs_pnr] ERROR: expected $${top}_placed.def was not generated" 1>&2; \
			exit 1; \
		fi; \
		echo "[orfs_pnr] TOP=$$top done: $${top}_placed.def"; \
	done
	@touch $@

orfs_pnr: .orfs.pnr.timestamp
orfs_layout:
	@$(MAKE) orfs_sta_fresh
	@$(MAKE) orfs_gds

# ──────────────────────────────────────────────────────────────────────────────
# GDS generation + KLayout viewer
# Produces <top>_placed.gds from <top>_placed.def using the ORFS def2stream.py
# script and the platform standard-cell GDS (merged in automatically).
#
# Targets:
#   orfs_gds        - convert placed DEF → GDS  (requires placed DEF to exist)
#   klayout_view    - open latest GDS in KLayout with platform layer properties
# ──────────────────────────────────────────────────────────────────────────────
ORFS_DEF2STREAM   ?= $(ORFS_ROOT)/flow/util/def2stream.py
ORFS_STD_GDS      ?= $(ORFS_PLATFORM_DIR)/gds/$(notdir $(ORFS_PLATFORM_DIR))_fd_sc_hd.gds
ORFS_LYP          ?= $(ORFS_PLATFORM_DIR)/$(ORFS_PLATFORM).lyp

orfs_gds: orfs_sta
	$(foreach top,$(or $(ORFS_TOP),$(TOP_NAME)),\
	  $(if $(wildcard $(top)_placed.def),,\
	    $(error [orfs_gds] $(top)_placed.def not found - run make orfs_pnr first))\
	  $(if $(KLAYOUT),,$(error [orfs_gds] klayout not found in PATH))\
	  $(if $(wildcard $(ORFS_DEF2STREAM)),,$(error [orfs_gds] def2stream.py not found at $(ORFS_DEF2STREAM)))\
	  @echo "[orfs_gds] Converting $(top)_placed.def → $(top)_placed.gds ..."; \
	  $(KLAYOUT) -zz \
	    -rd design_name=$(top) \
	    -rd in_def=$(top)_placed.def \
	    -rd in_files="$(firstword $(wildcard $(ORFS_PLATFORM_DIR)/gds/*.gds))" \
	    -rd layer_map="" \
	    -rd config_file="" \
	    -rd seal_file="" \
	    -rd out_file=$(top)_placed.gds \
	    -rd tech_file=$(ORFS_PLATFORM_DIR)/$(ORFS_PLATFORM).lyt \
	    -rm $(ORFS_DEF2STREAM) 2>&1 | grep -v "^$$"; \
	  echo "[orfs_gds] Written: $(top)_placed.gds"; \
	)

klayout_view:
	$(foreach top,$(or $(ORFS_TOP),$(TOP_NAME)),\
	  $(if $(KLAYOUT),,$(error [klayout_view] klayout not found in PATH))\
	  $(if $(wildcard $(top)_placed.gds),,$(error [klayout_view] $(top)_placed.gds not found - run make orfs_gds first))\
	  @echo "[klayout_view] Opening $(top)_placed.gds ..."; \
	  $(KLAYOUT) -l $(ORFS_LYP) $(top)_placed.gds & \
	)

# orfs_archive ─────────────────────────────────────────────────────────────────
# Snapshot the full ORFS install as a compressed tar on the NAS.
# Uses zstd multi-threaded compression (~5 min for a 13 GB install).
# Archive is written to ORFS_ARCHIVE_DIR (default /NAS/tools/archives).
ORFS_ARCHIVE_DIR  ?= /NAS/tools/archives
ORFS_ARCHIVE_FILE  = $(ORFS_ARCHIVE_DIR)/openroad_$(shell \
                       LD_LIBRARY_PATH=$(ORFS_ROOT)/dependencies/lib:$(ORFS_ROOT)/tools/install/OpenROAD/lib \
                       $(ORFS_ROOT)/tools/install/OpenROAD/bin/openroad -exit \
                       < /dev/null 2>/dev/null \
                       | grep "^OpenROAD" | awk '{print $$2}' | tr -d ' \\n' \
                     )_$(shell date +%Y%m%d).tar.gz

orfs_archive:
	@echo "[orfs_archive] Using gzip compression..."
	@mkdir -p $(ORFS_ARCHIVE_DIR)
	@echo "[orfs_archive] Archiving $(ORFS_ROOT) ..."
	@echo "[orfs_archive] Output:   $(ORFS_ARCHIVE_FILE)"
	@echo "[orfs_archive] Size:     ~13 GB uncompressed; expect ~5 min"
	@tar -C $(dir $(ORFS_ROOT)) \
	     -z \
	     -cf $(ORFS_ARCHIVE_FILE) \
	     $(notdir $(ORFS_ROOT))
	@ls -lh $(ORFS_ARCHIVE_FILE)
	@echo "[orfs_archive] Done."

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
