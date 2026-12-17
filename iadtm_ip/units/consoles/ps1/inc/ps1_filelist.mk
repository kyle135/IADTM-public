# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# PS1 console unit file list: the mips32_1 CPU core (R3000A mode) and the PS1 HDL
#------------------------------------------------------------------------------
PS1_FILELIST_DIRECTORY := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
PS1_UNIT_DIRECTORY     := $(abspath $(PS1_FILELIST_DIRECTORY)/..)

include $(abspath $(PS1_UNIT_DIRECTORY)/../../cpu/mips32_1/inc/mips32_1_filelist.mk)

PS1_HDL_FILES := $(sort $(wildcard $(PS1_UNIT_DIRECTORY)/hdl/*.sv))
