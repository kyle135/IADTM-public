#------------------------------------------------------------------------------
# PS1 console unit - standalone CPU integration smoke
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
PS1_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(PS1_DIRECTORY)/inc/ps1_filelist.mk

VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
FPGA_SYNTH_TOP       := ps1
LIBRELANE_TOP        := $(FPGA_SYNTH_TOP)
# The console's own HDL stays out of VERILOG_HDL_FILES (the smoke benches compile
# single files from it), so add it here
LIBRELANE_HDL_FILES  += $(PS1_HDL_FILES)
# The embedded third-party aoR3000 core uses signals before declaring them
LIBRELANE_SLANG_OPTS := --allow-use-before-declare
# The 2 MB main RAM needs 512 RAMB36, and Vivado checks block RAM capacity
# during synthesis: the xc7a35t has 50, the xcku035 has 540.
XILINX_SYNTH_PART    := xcku035-fbva676-1-c
FPGA_SYNTH_HDL_FILES := $(VERILOG_HDL_FILES) $(PS1_HDL_FILES)
CPU_TB_NAME       := ps1_cpu_tb
CPU_TB_FILE       := $(PS1_DIRECTORY)/hvl/$(CPU_TB_NAME).sv
CPU_DUT_FILE      := $(PS1_DIRECTORY)/hdl/ps1_cpu.sv
MEMORY_TB_NAME    := ps1_memory_tb
MEMORY_TB_FILE    := $(PS1_DIRECTORY)/hvl/$(MEMORY_TB_NAME).sv
RAM_FILE          := $(PS1_DIRECTORY)/hdl/ps1_ram.sv
BIOS_FILE         := $(PS1_DIRECTORY)/hdl/ps1_bios.sv

.PHONY: cpu_smoke memory_smoke top_lint sim clean

sim: cpu_smoke memory_smoke

cpu_smoke:
	$(VERILATOR) --binary --sv --timing --top-module $(CPU_TB_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir obj_dir_$(CPU_TB_NAME) -o V$(CPU_TB_NAME) \
		$(VERILOG_HDL_FILES) $(CPU_DUT_FILE) $(CPU_TB_FILE)
	./obj_dir_$(CPU_TB_NAME)/V$(CPU_TB_NAME)

memory_smoke:
	$(VERILATOR) --binary --sv --timing --top-module $(MEMORY_TB_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP \
		--Mdir obj_dir_$(MEMORY_TB_NAME) -o V$(MEMORY_TB_NAME) \
		$(RAM_FILE) $(BIOS_FILE) $(MEMORY_TB_FILE)
	./obj_dir_$(MEMORY_TB_NAME)/V$(MEMORY_TB_NAME)

top_lint:
	$(VERILATOR) --lint-only --sv --top-module ps1 -Wno-fatal -Wno-TIMESCALEMOD \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		$(VERILOG_HDL_FILES) $(PS1_HDL_FILES)

clean:
	-rm -rf obj_dir_$(CPU_TB_NAME)
	-rm -rf obj_dir_$(MEMORY_TB_NAME)