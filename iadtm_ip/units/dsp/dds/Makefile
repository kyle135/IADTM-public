# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL                          := /bin/bash
WHOAMI                         := $(shell whoami)
HOST_TYPE                      := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE                  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY        := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME                        := dsp
UNIT_NAME                      := dds
# hdl/dds.sv declares `module non_commensurate_sample_mapper`, not `dds`
# — the file's header comment documents the intended rename but the module
# itself hasn't been renamed yet. Use the actual declared name as the top.
TOP_NAME                       := non_commensurate_sample_mapper
FPGA_SYNTH_TOP                 := $(TOP_NAME)
TOPS                           := dds_smoke
LIBRELANE_TOP                  := $(TOP_NAME)
# phase_accumulator.sv uses unpacked-array ports (output reg [A_LAW-1:0]
# axis_fc_phase[J_S-1:0]), which Yosys's native read_verilog -sv frontend
# cannot parse. The shared LibreLane preparation step uses slang.
# Global directives
GLS_ENABLE                     := 0
ENABLE_C_MODEL                 := 0
# Bring in all of our dependencies
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/dsp/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk

#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
#----------------------------------------------------------------------------------------
VERILOG_HDL_INCLUDE            := $(call uniq,$(ALL_VERILOG_HDL_INCLUDE))
VERILOG_HVL_INCLUDE            := $(call uniq,$(ALL_VERILOG_HVL_INCLUDE))

VERILOG_HDL_FILES              := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES              := $(call uniq,$(ALL_VERILOG_HVL_FILES))

VHDL_HDL_FILES                 := $(call uniq,$(ALL_VDHL_HDL_FILES))
VHDL_HVL_FILES                 := $(call uniq,$(ALL_VHDL_HVL_FILES))

#----------------------------------------------------------------------------------------
# Test Parameters
#----------------------------------------------------------------------------------------

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
clean: clean_global

xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

generate:
	-rm -rf log
	-mkdir log
	-rm -rf *.png
	-rm -rf *.html
	$(MAKE) xilinx_all

validate_tones:
	-rm -rf *.png
	python3 ./doc/validate_waves.py

.PHONY: clean xilinx_all generate validate_tones verilator_wave_mux_check verilator_dds_smoke verilator_dds_packet

verilator_wave_mux_check:
	$(VERILATOR) --binary --timing -Wno-fatal --top-module wave_mux_tb \
		--Mdir obj_dir_wave_mux -o Vwave_mux_tb \
		../../axis/axis_buffer/hdl/axis_buffer.sv hdl/wave_mux.sv hvl/wave_mux_tb.sv
	./obj_dir_wave_mux/Vwave_mux_tb

verilator_dds_smoke:
	$(VERILATOR) --binary --timing -Wno-fatal --top-module dds_smoke_tb \
		-I$(VERILOG_HDL_INCLUDE) -I$(VERILOG_HVL_INCLUDE) \
		--Mdir obj_dir_dds_smoke -o Vdds_smoke_tb \
		$(VERILOG_HDL_FILES) hvl/dds_smoke_tb.sv
	./obj_dir_dds_smoke/Vdds_smoke_tb

# Symbol mode and the start-of-packet marker
verilator_dds_packet:
	$(VERILATOR) --binary --timing -Wno-fatal --top-module dds_packet_tb \
		-I$(VERILOG_HDL_INCLUDE) -I$(VERILOG_HVL_INCLUDE) \
		--Mdir obj_dir_dds_packet -o Vdds_packet_tb \
		$(VERILOG_HDL_FILES) hvl/dds_packet_tb.sv
	./obj_dir_dds_packet/Vdds_packet_tb

verilator_all: .verilator.simulate.timestamp
