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
# The codeword memory is read asynchronously, which Cyclone IV block RAM cannot
# do, so Quartus builds it from registers: 13,325 at the default N=8, D=1024,
# against the EP4CE6's 6,272 logic elements.
ALTERA_SYNTH_FAMILY     := Cyclone IV E
ALTERA_SYNTH_DEVICE     := EP4CE115F29C7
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

# Synthesize
.PHONY: clean verilator_all xilinx_all questa_all synthesize_design
