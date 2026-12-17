# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
DIGILENT_OLEDRGB_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
DIGILENT_OLEDRGB_HDL_DIRECTORY := $(abspath $(DIGILENT_OLEDRGB_DIRECTORY)/hdl)
DIGILENT_OLEDRGB_HVL_DIRECTORY := $(abspath $(DIGILENT_OLEDRGB_DIRECTORY)/hvl)
DIGILENT_OLEDRGB_INCLUDE       := $(abspath $(DIGILENT_OLEDRGB_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(DIGILENT_OLEDRGB_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DIGILENT_OLEDRGB_HDL_DIRECTORY)/oledrgb_demo.v

ALL_VERILOG_HVL_FILES += \
	$(DIGILENT_OLEDRGB_HVL_DIRECTORY)/oledrgb_demo_tb.sv
