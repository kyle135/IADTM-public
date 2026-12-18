#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  File list for the standalone TG16 console unit build.
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
TG16_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)

# One TOPS entry per hvl/*_tb.sv testbench (base name, tools.mk appends _tb).
TG16_TOPS := \
	tg16_sgx_sys \
	tg16_vpc \
	tg16_arcade_sys \
	tg16_arcade \
	tg16_bus_control \
	tg16_cart \
	tg16_cd \
	tg16_clocking \
	tg16_controller_port \
	tg16_external_cart \
	tg16_fpga_top \
	tg16_hucard_compat \
	tg16_psg \
	tg16_syscard \
	tg16_system \
	tg16_trace_parity \
	tg16_vce \
	tg16_vdc \
	tg16_video_bus \
	tg16_wram_mirror
#------------------------------------------------------------------------------
# Localism
TG16_HDL_DIRECTORY := $(abspath $(TG16_DIRECTORY)/hdl)
TG16_HVL_DIRECTORY := $(abspath $(TG16_DIRECTORY)/hvl)
#------------------------------------------------------------------------------
# Cross-unit dependencies
HUC_6280_DIRECTORY := $(IADTM_IP_DIRECTORY)/units/cpu/huc_6280
MEMORY_DIRECTORY    := $(IADTM_IP_DIRECTORY)/units/memory
VGA_DIRECTORY        := $(IADTM_IP_DIRECTORY)/units/display/vga
#------------------------------------------------------------------------------
# No DPI C-model for TG16
ALL_C_INCLUDE =
ALL_C_FILES   =
#------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(TG16_HDL_DIRECTORY)
#------------------------------------------------------------------------------
# Specify Verilog HDL Files (dependency order: leaf blocks first, top last)
ALL_VERILOG_HDL_FILES += \
	$(HUC_6280_DIRECTORY)/hdl/huc_6280_regs.sv \
	$(HUC_6280_DIRECTORY)/hdl/huc_6280_inst.sv \
	$(HUC_6280_DIRECTORY)/hdl/huc_6280_core.sv \
	$(HUC_6280_DIRECTORY)/hdl/huc_6280_mmu.sv \
	$(HUC_6280_DIRECTORY)/hdl/huc_6280_timer.sv \
	$(HUC_6280_DIRECTORY)/hdl/huc_6280_psg.sv \
	$(HUC_6280_DIRECTORY)/hdl/huc_6280_gpio.sv \
	$(HUC_6280_DIRECTORY)/hdl/huc6280.sv \
	$(MEMORY_DIRECTORY)/simple_dual_port_memory/hdl/simple_dual_port_memory.sv \
	$(MEMORY_DIRECTORY)/true_dual_port_memory/hdl/true_dual_port_memory.sv \
	$(TG16_HDL_DIRECTORY)/tg16_controller_port.sv \
	$(TG16_HDL_DIRECTORY)/tg16_cd_drive.sv \
	$(TG16_HDL_DIRECTORY)/tg16_cd_adpcm.sv \
	$(TG16_HDL_DIRECTORY)/tg16_cd.sv \
	$(TG16_HDL_DIRECTORY)/tg16_vdc_render.sv \
	$(TG16_HDL_DIRECTORY)/tg16_vdc.sv \
	$(TG16_HDL_DIRECTORY)/tg16_vce.sv \
	$(TG16_HDL_DIRECTORY)/tg16_arcade.sv \
	$(TG16_HDL_DIRECTORY)/tg16_vpc.sv \
	$(TG16_HDL_DIRECTORY)/tg16_system.sv \
	$(TG16_HDL_DIRECTORY)/tg16.sv
#------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(TG16_HVL_DIRECTORY)/tg16_sgx_sys_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_vpc_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_arcade_sys_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_arcade_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_bus_control_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_cart_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_cd_disc_model.sv \
	$(TG16_HVL_DIRECTORY)/tg16_cd_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_clocking_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_controller_port_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_external_cart_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_fpga_top_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_hucard_compat_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_psg_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_syscard_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_system_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_trace_parity_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_vce_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_vdc_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_video_bus_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_wram_mirror_tb.sv
