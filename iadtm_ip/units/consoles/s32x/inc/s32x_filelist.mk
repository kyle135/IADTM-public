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

SH2_HDL   := $(addprefix $(IP_ROOT)/units/cpu/hit_sh2/hdl/, hit_sh2_core.sv hit_sh2_intc.sv \
	hit_sh2_divu.sv hit_sh2_frt.sv hit_sh2_wdt.sv hit_sh2_bsc.sv hit_sh2_stubs.sv \
	hit_sh2_cache.sv hit_sh2_dmac.sv hit_sh2_sci.sv hit_sh2.sv)

# One entry per hvl/*_tb.sv bench (tools.mk appends _tb)
S32X_TOPS := s32x_md_map s32x_sys s32x_pwm s32x_vdp s32x_mix s32x_sdram s32x_cart s32x_gate1 s32x_gate2 s32x_gate2w \
	s32x_gate3 s32x_gate3w s32x_gate4 s32x_gate4w s32x_gate5 s32x_gate5w s32x_sci
S32X_HDL  := $(SH2_HDL) $(addprefix $(S32X_DIRECTORY)/hdl/, s32x_md_map.sv s32x_raster.sv s32x_pwm.sv s32x_dreq.sv \
	s32x_sys.sv s32x_bus.sv s32x_sdram.sv s32x_cart.sv s32x_sh2.sv \
	s32x_fb.sv s32x_line.sv s32x_vdp.sv s32x_mix.sv s32x_snd.sv s32x.sv)
S32X_HVL  := $(IP_ROOT)/units/consoles/ss/hvl/ss_axi_ddr_model.sv $(foreach t,$(S32X_TOPS),$(S32X_DIRECTORY)/hvl/$(t)_tb.sv)

BOARD_HDL := \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(addprefix $(ZED_ROOT)/hdl/, zedboard_volume.sv zedboard_scanlines.sv zedboard_usb_pad.sv zedboard_sd_loader.sv zedboard_sd_save.sv zedboard_sd_saver.sv zedboard_ddr_writer.sv) \
	$(addprefix $(MD_ZED)/hdl/, md_ddr_cart.sv md_vga_doubler.sv)
# The fit trial: md_zed_core with the 32X in md's place (a copy the Makefile writes), and
# as it ships for the baseline
FIT_CORE   := obj_s32x_fit_core/md_zed_core_32x.sv
FIT_HDL    := $(ALL_VERILOG_HDL_FILES) $(S32X_HDL) $(BOARD_HDL) \
	$(S32X_DIRECTORY)/$(FIT_CORE) $(S32X_DIRECTORY)/syn/s32x_fit.sv
FIT_MD_HDL := $(ALL_VERILOG_HDL_FILES) $(BOARD_HDL) $(MD_ZED)/hdl/md_zed_core.sv $(S32X_DIRECTORY)/syn/s32x_fit.sv
