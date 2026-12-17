# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
MIC_LEVEL_DEMO_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
MIC_LEVEL_DEMO_HDL_DIRECTORY := $(abspath $(MIC_LEVEL_DEMO_DIRECTORY)/hdl)
MIC_LEVEL_DEMO_HVL_DIRECTORY := $(abspath $(MIC_LEVEL_DEMO_DIRECTORY)/hvl)
MIC_LEVEL_DEMO_INCLUDE       := $(abspath $(MIC_LEVEL_DEMO_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(MIC_LEVEL_DEMO_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(MIC_LEVEL_DEMO_HDL_DIRECTORY)/i2s_mic_rx.sv \
	$(MIC_LEVEL_DEMO_HDL_DIRECTORY)/mic_level_demo.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(MIC_LEVEL_DEMO_HVL_DIRECTORY)/mic_level_demo_tb.sv
