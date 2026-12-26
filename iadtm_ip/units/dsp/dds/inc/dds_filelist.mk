# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
DDS_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)
DDS_HDL_DIRECTORY  := $(abspath $(DDS_DIRECTORY)/hdl)
DDS_HVL_DIRECTORY  := $(abspath $(DDS_DIRECTORY)/hvl)
DDS_HVL_INCLUDE    := $(abspath $(DDS_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Cross-unit dependencies. symbol_interface.sv instantiates fifo_asynchronous
# and wave_mux.sv axis_buffer; pull in their filelists so the HDL ships with dds.
include $(IADTM_IP_DIRECTORY)/units/fifo/fifo_asynchronous/inc/fifo_asynchronous_filelist.mk
include $(IADTM_IP_DIRECTORY)/units/axis/axis_buffer/inc/axis_buffer_filelist.mk
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(DDS_HVL_INCLUDE) \
	$(DDS_HVL_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DDS_HDL_DIRECTORY)/dds_hdl_pkg.sv \
	$(DDS_HDL_DIRECTORY)/phase_accumulator.sv \
	$(DDS_HDL_DIRECTORY)/symbol_interface.sv \
	$(DDS_HDL_DIRECTORY)/wave_mux.sv \
	$(DDS_HDL_DIRECTORY)/dds.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(DDS_HVL_DIRECTORY)/dds_tb.sv \
	$(DDS_HVL_DIRECTORY)/dds_smoke_tb.sv
