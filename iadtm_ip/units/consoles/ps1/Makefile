#------------------------------------------------------------------------------
# PS1 console unit - standalone CPU integration smoke
#------------------------------------------------------------------------------
SHELL := /bin/bash

CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
PS1_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../..)

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/cpu/mips32_1/inc/mips32_1_filelist.mk

VERILOG_INCLUDE   := $(call uniq,$(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq,$(ALL_VERILOG_HDL_FILES))
CPU_TB_NAME       := ps1_cpu_tb
CPU_TB_FILE       := $(PS1_DIRECTORY)/hvl/$(CPU_TB_NAME).sv
CPU_DUT_FILE      := $(PS1_DIRECTORY)/hdl/ps1_cpu.sv

.PHONY: cpu_smoke sim clean

sim: cpu_smoke

cpu_smoke:
	$(VERILATOR) --binary --sv --timing --top-module $(CPU_TB_NAME) \
		-Wno-fatal -Wno-TIMESCALEMOD -Wno-MULTITOP \
		$(addprefix -I,$(VERILOG_INCLUDE)) \
		--Mdir obj_dir_$(CPU_TB_NAME) -o V$(CPU_TB_NAME) \
		$(VERILOG_HDL_FILES) $(CPU_DUT_FILE) $(CPU_TB_FILE)
	./obj_dir_$(CPU_TB_NAME)/V$(CPU_TB_NAME)

clean:
	-rm -rf obj_dir_$(CPU_TB_NAME)