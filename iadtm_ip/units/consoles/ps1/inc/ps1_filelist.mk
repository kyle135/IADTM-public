#------------------------------------------------------------------------------
# PS1 console unit file list: the aoR3000 CPU core and the PS1 HDL
#------------------------------------------------------------------------------
PS1_FILELIST_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
PS1_UNIT_DIRECTORY     := $(abspath $(PS1_FILELIST_DIRECTORY)/..)

include $(abspath $(PS1_UNIT_DIRECTORY)/../../cpu/aor3000/inc/aor3000_filelist.mk)

PS1_HDL_FILES := $(sort $(wildcard $(PS1_UNIT_DIRECTORY)/hdl/*.sv))
