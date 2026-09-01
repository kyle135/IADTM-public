#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the standalone TG16 console unit build.
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
TG16_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)

# One TOPS entry per hvl/*_tb.sv testbench (base name, tools.mk appends _tb).
TG16_TOPS := \
	tg16_bg_renderer \
	tg16_bus_control \
	tg16_cart \
	tg16_clocking \
	tg16_controller_port \
	 tg16_external_cart \
	tg16_fpga_top \
	tg16_hucard_compat \
	tg16_integrated_demo \
	tg16_line_buffer \
	tg16_psg \
	tg16_raster_engine \
	tg16_sprite_renderer \
	tg16_system \
	tg16_trace_parity \
	tg16_vce \
	tg16_vdc \
	tg16_vdc_timing_dma \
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
	$(VGA_DIRECTORY)/hdl/vga_syn_counters.sv \
	$(TG16_HDL_DIRECTORY)/tg16_controller_port.sv \
	$(TG16_HDL_DIRECTORY)/tg16_vdc.sv \
	$(TG16_HDL_DIRECTORY)/tg16_vce.sv \
	$(TG16_HDL_DIRECTORY)/tg16_bg_renderer.sv \
	$(TG16_HDL_DIRECTORY)/tg16_sprite_renderer.sv \
	$(TG16_HDL_DIRECTORY)/tg16_line_buffer.sv \
	$(TG16_HDL_DIRECTORY)/tg16_raster_engine.sv \
	$(TG16_HDL_DIRECTORY)/tg16_board_io.sv \
	$(TG16_HDL_DIRECTORY)/tg16_system.sv \
	$(TG16_HDL_DIRECTORY)/tg16.sv
#------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(TG16_HVL_DIRECTORY)/tg16_bg_renderer_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_bus_control_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_cart_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_clocking_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_controller_port_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_external_cart_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_fpga_top_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_hucard_compat_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_integrated_demo_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_line_buffer_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_psg_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_raster_engine_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_sprite_renderer_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_system_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_trace_parity_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_vce_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_vdc_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_vdc_timing_dma_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_video_bus_tb.sv \
	$(TG16_HVL_DIRECTORY)/tg16_wram_mirror_tb.sv
