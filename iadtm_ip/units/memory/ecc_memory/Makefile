#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
# Define System Variables
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY        := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IADTM_VIP_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
# Design variables
IP_NAME                 := memory
UNIT_NAME               := ecc_memory
TOP_NAME                := ecc_memory
# Memory unit: keep the inferred storage as $mem_v2 in §9.3 instead of
# expanding every bit to a discrete flop.
# Directed bench, no UVM. -O0: at the default -Os, g++ did not finish one generated
# file (the Reed-Solomon decode of the RS configurations) in three hours; at -O0 the
# whole build takes seconds and the bench still runs in under a second.
VERILATOR_USE_UVM       := 0
VERILATOR_CFLAGS        := -O0
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(TOP_NAME)/inc/$(TOP_NAME)_filelist.mk)
-include $(abspath $(IADTM_VIP_DIRECTORY)/units/$(IP_NAME)/$(TOP_NAME)/inc/$(TOP_NAME)_filelist.mk)
SKY130_SRAM_ROOT        := $(firstword $(wildcard $(LIBRELANE_PDK_ROOT)/ciel/sky130/versions/*/sky130A/libs.ref/sky130_sram_macros))
SKY130_SRAM_NAME        := sky130_sram_1kbyte_1rw1r_8x1024_8
LIBRELANE_SLANG_OPTS    := -D SKY130_SRAM
LIBRELANE_EXTRA_LEFS    := $(SKY130_SRAM_ROOT)/lef/$(SKY130_SRAM_NAME).lef
LIBRELANE_EXTRA_GDS     := $(SKY130_SRAM_ROOT)/gds/$(SKY130_SRAM_NAME).gds
LIBRELANE_EXTRA_LIBS    := $(SKY130_SRAM_ROOT)/lib/$(SKY130_SRAM_NAME)_TT_1p8V_25C.lib
LIBRELANE_EXTRA_VERILOG_MODELS := $(THIS_MAKEFILE_DIRECTORY)/hdl/$(SKY130_SRAM_NAME)_bb.v
LIBRELANE_REQUIRED_CELLS := $(SKY130_SRAM_NAME)=2
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
#----------------------------------------------------------------------------------------
TOPS                    := $(TOP_NAME)
VERILOG_INCLUDE         := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES       := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(sort $(ALL_VERILOG_HVL_FILES))

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
# Clean
clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp

# Simulate
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

# Vivado xsim, with the xvlog / xelab / xsim beside the Vivado that xilinx_synth uses (the
# XILINX_VERSION release, else the one on PATH). The bench ends with $finish either way,
# so the result comes from its summary line.
XILINX_SIM_BIN ?= $(dir $(XILINX_SYNTH_VIVADO))
.xilinx.simulate.timestamp: $(VERILOG_HDL_FILES) $(VERILOG_HVL_FILES)
	@test -x "$(XILINX_SIM_BIN)xvlog" || { \
		echo "[xilinx_all] ERROR: xvlog not found. Set XILINX_SIM_BIN." 1>&2; exit 1; }
	$(XILINX_SIM_BIN)xvlog -sv -log $(TOP_NAME)_xvlog.log $(addprefix -i ,$(VERILOG_INCLUDE)) $^ > /dev/null
	$(XILINX_SIM_BIN)xelab -debug off -timescale 1ns/1ps -log $(TOP_NAME)_xelab.log $(TOP_NAME)_tb -s $(TOP_NAME)_tb > /dev/null
	$(XILINX_SIM_BIN)xsim -log $(TOP_NAME)_xsim.log $(TOP_NAME)_tb -R > /dev/null
	@grep "RESULTS:" $(TOP_NAME)_xsim.log
	@grep -q "\[TEST\]\[PASS\] All tests passed" $(TOP_NAME)_xsim.log
	@touch $@

# Synthesize
.PHONY: clean verilator_all xilinx_all questa_all synthesize_design
