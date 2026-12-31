#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  File list for Greek (greek), with the SH-2, the sprite, triangle and sample engines.
#------------------------------------------------------------------------------
GREEK_FILELIST  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
GREEK_DIRECTORY := $(abspath $(dir $(GREEK_FILELIST))/..)

include $(abspath $(GREEK_DIRECTORY)/../../cpu/hit_sh2/inc/hit_sh2_filelist.mk)
include $(abspath $(GREEK_DIRECTORY)/../../graphics/sprite_engine/inc/sprite_engine_filelist.mk)
include $(abspath $(GREEK_DIRECTORY)/../../graphics/triangle_engine/inc/triangle_engine_filelist.mk)
include $(abspath $(GREEK_DIRECTORY)/../../audio/sample_engine/inc/sample_engine_filelist.mk)

ALL_VERILOG_HDL_FILES += $(addprefix $(GREEK_DIRECTORY)/hdl/, \
	greek_bus.sv \
	greek_ram.sv \
	greek_ddr.sv \
	greek_video.sv \
	greek.sv)
