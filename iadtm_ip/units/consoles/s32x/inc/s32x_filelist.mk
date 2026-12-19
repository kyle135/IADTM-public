#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  File lists for the Sega 32X unit: the benches' (ALL_VERILOG_*, with the
#               Mega Drive's) and the fit trial's (FIT_HDL). Set S32X_DIRECTORY, IP_ROOT,
#               ZED_ROOT and MD_ZED before including it.
#------------------------------------------------------------------------------
# The Mega Drive: ALL_VERILOG_HDL_FILES and ALL_VERILOG_INCLUDE
include $(IP_ROOT)/units/consoles/md/inc/md_filelist.mk

# One entry per hvl/*_tb.sv bench (tools.mk appends _tb)
S32X_TOPS := s32x_md_map s32x_gate1
S32X_HDL  := $(S32X_DIRECTORY)/hdl/s32x_md_map.sv
S32X_HVL  := $(S32X_DIRECTORY)/hvl/s32x_md_map_tb.sv $(S32X_DIRECTORY)/hvl/s32x_gate1_tb.sv

SH2_HDL   := $(addprefix $(IP_ROOT)/units/cpu/hit_sh2/hdl/, hit_sh2_core.sv hit_sh2_intc.sv \
	hit_sh2_divu.sv hit_sh2_frt.sv hit_sh2_wdt.sv hit_sh2_bsc.sv hit_sh2_stubs.sv \
	hit_sh2_cache.sv hit_sh2_dmac.sv hit_sh2.sv)
BOARD_HDL := \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(addprefix $(ZED_ROOT)/hdl/, zedboard_volume.sv zedboard_usb_pad.sv zedboard_sd_loader.sv zedboard_ddr_writer.sv) \
	$(addprefix $(MD_ZED)/hdl/, md_ddr_cart.sv md_vga_doubler.sv md_zed_core.sv)
FIT_HDL   := $(ALL_VERILOG_HDL_FILES) $(BOARD_HDL) $(SH2_HDL) \
	$(IP_ROOT)/units/consoles/ss/hdl/ss_cbus.sv $(S32X_DIRECTORY)/syn/s32x_fit.sv
