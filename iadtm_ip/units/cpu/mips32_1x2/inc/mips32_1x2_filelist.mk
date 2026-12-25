# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
MIPS32_1X2_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
MIPS32_1X2_HDL_DIRECTORY := $(abspath $(MIPS32_1X2_DIRECTORY)/hdl)
MIPS32_1X2_HVL_DIRECTORY := $(abspath $(MIPS32_1X2_DIRECTORY)/hvl)
MIPS32_1X2_INCLUDE       := $(abspath $(MIPS32_1X2_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Cross-unit dependencies
include $(IADTM_IP_DIRECTORY)/units/cpu/mips32_1/inc/mips32_1_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/ahb/ahb_arbiter/inc/ahb_arbiter_filelist.mk
# With IRQ_CTRL, mips32_1x2.sv instantiates mips32_1x4_irq_ctrl (listed below).
# mips32_1x2.sv instantiates ahb_direct_mapped_cache for u_i_cache and
# u_d_cache; pull its filelist in so those cells exist in the work library.
include $(IADTM_IP_DIRECTORY)/units/ahb/ahb_direct_mapped_cache/inc/ahb_direct_mapped_cache_filelist.mk

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(MIPS32_1X2_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
	$(MIPS32_1X2_HDL_DIRECTORY)/ahb_decoder.sv \
	$(MIPS32_1X2_HDL_DIRECTORY)/boot_rom_image_pkg.sv \
	$(MIPS32_1X2_HDL_DIRECTORY)/boot_rom_ahb.sv \
	$(MIPS32_1X2_HDL_DIRECTORY)/mips32_1x2_uncached_split.sv \
	$(IADTM_IP_DIRECTORY)/units/cpu/mips32_1x4/hdl/mips32_1x4_irq_ctrl.sv \
	$(MIPS32_1X2_HDL_DIRECTORY)/mips32_1x2.sv

#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(MIPS32_1X2_HVL_DIRECTORY)/mips32_1x2_tb.sv
