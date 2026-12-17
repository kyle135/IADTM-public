# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
SIPEED_LED8_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
SIPEED_LED8_HDL_DIRECTORY := $(abspath $(SIPEED_LED8_DIRECTORY)/hdl)
SIPEED_LED8_INCLUDE       := $(abspath $(SIPEED_LED8_DIRECTORY)/inc)
# The RTL is shared with iCESugar_led8; only the pin constraints differ.
SIPEED_LED8_SHARED_HDL    := $(abspath $(SIPEED_LED8_DIRECTORY)/../iCESugar_led8/hdl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(SIPEED_LED8_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SIPEED_LED8_SHARED_HDL)/led8_demo.v
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (shared with iCESugar_led8)
ALL_VERILOG_HVL_FILES += \
	$(abspath $(SIPEED_LED8_DIRECTORY)/../iCESugar_led8/hvl)/led8_demo_tb.sv
