# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
DIGILENT_KYPD_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
DIGILENT_KYPD_HDL_DIRECTORY := $(abspath $(DIGILENT_KYPD_DIRECTORY)/hdl)
DIGILENT_KYPD_HVL_DIRECTORY := $(abspath $(DIGILENT_KYPD_DIRECTORY)/hvl)
DIGILENT_KYPD_INCLUDE       := $(abspath $(DIGILENT_KYPD_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(DIGILENT_KYPD_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DIGILENT_KYPD_HDL_DIRECTORY)/kypd_demo.v \
	$(DIGILENT_KYPD_HDL_DIRECTORY)/kypd_zedboard.sv

ALL_VERILOG_HVL_FILES += \
	$(DIGILENT_KYPD_HVL_DIRECTORY)/kypd_demo_tb.sv
