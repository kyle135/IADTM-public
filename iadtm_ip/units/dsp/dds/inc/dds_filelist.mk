#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
DDS_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)
DDS_HDL_DIRECTORY  := $(abspath $(DDS_DIRECTORY)/hdl)
DDS_HVL_DIRECTORY  := $(abspath $(DDS_DIRECTORY)/hvl)
DDS_HVL_INCLUDE    := $(abspath $(DDS_DIRECTORY)/inc)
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
	$(DDS_HVL_DIRECTORY)/dds_tb.sv
