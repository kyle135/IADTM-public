# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# mips32_1x4 Filelist — Quad-Core MIPS32 CPU Complex
#----------------------------------------------------------------------------------------

# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

#----------------------------------------------------------------------------------------
# Localism
MIPS32_1X4_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
MIPS32_1X4_HDL_DIRECTORY := $(abspath $(MIPS32_1X4_DIRECTORY)/hdl)
MIPS32_1X4_HVL_DIRECTORY := $(abspath $(MIPS32_1X4_DIRECTORY)/hvl)
MIPS32_1X4_INCLUDE       := $(abspath $(MIPS32_1X4_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Cross-unit dependencies
# mips32_1x4 instantiates 4× mips32_1 cores; pull in mips32_1 filelist
include $(IADTM_IP_DIRECTORY)/units/cpu/mips32_1/inc/mips32_1_filelist.mk

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(MIPS32_1X4_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files (in dependency order)
ALL_VERILOG_HDL_FILES += \
	$(MIPS32_1X4_HDL_DIRECTORY)/ahb_4_to_1_arbiter.sv \
	$(MIPS32_1X4_HDL_DIRECTORY)/ahb_n_to_1_arbiter.sv \
	$(MIPS32_1X4_HDL_DIRECTORY)/icache_4kb.sv \
	$(MIPS32_1X4_HDL_DIRECTORY)/dcache_4kb.sv \
	$(MIPS32_1X4_HDL_DIRECTORY)/mips32_1x4_irq_ctrl.sv \
	$(MIPS32_1X4_HDL_DIRECTORY)/mips32_1x4_debug.sv \
	$(MIPS32_1X4_HDL_DIRECTORY)/mips32_1x4.sv \
	$(MIPS32_1X4_HDL_DIRECTORY)/boot_rom_ahb.sv

#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (testbenches)
ALL_VERILOG_HVL_FILES += \
	$(MIPS32_1X4_HVL_DIRECTORY)/mips32_1x4_tb.sv
