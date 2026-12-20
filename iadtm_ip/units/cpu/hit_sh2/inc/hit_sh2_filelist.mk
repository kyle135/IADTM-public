#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  File list for the SH7604 (hit_sh2).
#------------------------------------------------------------------------------
HIT_SH2_FILELIST  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
HIT_SH2_DIRECTORY := $(abspath $(dir $(HIT_SH2_FILELIST))/..)

# The core, the on-chip modules, and the top last
HIT_SH2_SOURCES := $(addprefix $(HIT_SH2_DIRECTORY)/hdl/, \
	hit_sh2_core.sv \
	hit_sh2_intc.sv \
	hit_sh2_divu.sv \
	hit_sh2_frt.sv \
	hit_sh2_wdt.sv \
	hit_sh2_bsc.sv \
	hit_sh2_stubs.sv \
	hit_sh2_cache.sv \
	hit_sh2_dmac.sv \
	hit_sh2_sci.sv \
	hit_sh2.sv)

ALL_VERILOG_HDL_FILES += $(HIT_SH2_SOURCES)
