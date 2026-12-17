# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# HuC6280 HDL file list
#------------------------------------------------------------------------------
CURRENT_FILELIST      := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
FILELIST_DIRECTORY   := $(dir $(CURRENT_FILELIST))
HUC_6280_DIRECTORY   := $(abspath $(FILELIST_DIRECTORY)/..)
HUC_6280_HDL_DIRECTORY := $(abspath $(HUC_6280_DIRECTORY)/hdl)
HUC_6280_INCLUDE     := $(abspath $(HUC_6280_DIRECTORY)/inc)

HUC_6280_TOPS := huc6280

ALL_C_INCLUDE =
ALL_C_FILES =
ALL_VERILOG_HVL_FILES =

ALL_VERILOG_INCLUDE += $(HUC_6280_INCLUDE)

ALL_VERILOG_HDL_FILES += \
	$(HUC_6280_HDL_DIRECTORY)/huc_6280_regs.sv \
	$(HUC_6280_HDL_DIRECTORY)/huc_6280_inst.sv \
	$(HUC_6280_HDL_DIRECTORY)/huc_6280_core.sv \
	$(HUC_6280_HDL_DIRECTORY)/huc_6280_mmu.sv \
	$(HUC_6280_HDL_DIRECTORY)/huc_6280_timer.sv \
	$(HUC_6280_HDL_DIRECTORY)/huc_6280_psg.sv \
	$(HUC_6280_HDL_DIRECTORY)/huc_6280_gpio.sv \
	$(HUC_6280_HDL_DIRECTORY)/huc6280.sv