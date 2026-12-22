# Author: Kyle D. Gilsdorf
SGI_IRIS_4D70_FILELIST_MAKEFILE  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
SGI_IRIS_4D70_FILELIST_DIRECTORY := $(dir $(SGI_IRIS_4D70_FILELIST_MAKEFILE))
SGI_IRIS_4D70_DIRECTORY          := $(abspath $(SGI_IRIS_4D70_FILELIST_DIRECTORY)/..)
SGI_IRIS_4D70_HDL_DIRECTORY      := $(SGI_IRIS_4D70_DIRECTORY)/hdl
SGI_IRIS_4D70_HVL_DIRECTORY      := $(SGI_IRIS_4D70_DIRECTORY)/hvl

SGI_IRIS_4D70_UNITS_DIRECTORY    := $(abspath $(SGI_IRIS_4D70_DIRECTORY)/../..)

# The core, its caches and the chips with units of their own
include $(SGI_IRIS_4D70_UNITS_DIRECTORY)/cpu/mips32_1/inc/mips32_1_filelist.mk
include $(SGI_IRIS_4D70_UNITS_DIRECTORY)/peripheral/scn2681/inc/scn2681_filelist.mk
include $(SGI_IRIS_4D70_UNITS_DIRECTORY)/peripheral/i8254/inc/i8254_filelist.mk
ALL_VERILOG_HDL_FILES += \
	$(SGI_IRIS_4D70_UNITS_DIRECTORY)/cpu/mips32_1/hdl/r3000_caches.sv

# Gate 6 (FEAT-088): the board's blocks, then the system
ALL_VERILOG_HDL_FILES += \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_lio.sv \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_nvram.sv \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_mem.sv \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_scsi_disk.sv \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_wd33c93.sv \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_scsi.sv \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_vme.sv \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_lbus.sv \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/ip4_bus.sv \
	$(SGI_IRIS_4D70_HDL_DIRECTORY)/sgi_iris_4d70.sv
ALL_VERILOG_INCLUDE += \
	$(SGI_IRIS_4D70_DIRECTORY)/inc
