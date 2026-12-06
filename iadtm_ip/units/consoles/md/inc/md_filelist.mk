#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the Mega Drive / Genesis console unit build.
#------------------------------------------------------------------------------
MD_FILELIST_MAKEFILE  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MD_FILELIST_DIRECTORY := $(dir $(MD_FILELIST_MAKEFILE))
MD_DIRECTORY          := $(abspath $(MD_FILELIST_DIRECTORY)/..)
MD_HDL_DIRECTORY      := $(MD_DIRECTORY)/hdl
MD_HVL_DIRECTORY      := $(MD_DIRECTORY)/hvl

# No sources yet (FEAT-047). Add HDL to ALL_VERILOG_HDL_FILES and benches to
# ALL_VERILOG_HVL_FILES as they are written, with mot_68000, zil_z80, ng_fm and
# sms_psg pulled in by path.
ALL_VERILOG_INCLUDE += \
	$(MD_DIRECTORY)/inc
