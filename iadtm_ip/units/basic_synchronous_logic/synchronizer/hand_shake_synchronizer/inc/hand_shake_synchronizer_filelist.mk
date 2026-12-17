# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
HANDSHAKESYNCHRONIZER_HDL_DIRECTORY   := $(abspath $(MAKEFILE_DIRECTORY)/../hdl)
HANDSHAKESYNCHRONIZER_HDL_INCLUDE     := $(abspath $(MAKEFILE_DIRECTORY))
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(HANDSHAKESYNCHRONIZER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
HANDSHAKESYNCHRONIZER_HVL_DIRECTORY   := $(abspath $(MAKEFILE_DIRECTORY)/../hvl)
export ALL_VERILOG_INCLUDE   += $(HANDSHAKESYNCHRONIZER_HVL_DIRECTORY)
export ALL_VERILOG_HDL_FILES += \
        $(HANDSHAKESYNCHRONIZER_HDL_DIRECTORY)/hand_shake_synchronizer.sv
export ALL_VERILOG_HVL_FILES += \
        $(HANDSHAKESYNCHRONIZER_HVL_DIRECTORY)/hand_shake_synchronizer_tb.sv
