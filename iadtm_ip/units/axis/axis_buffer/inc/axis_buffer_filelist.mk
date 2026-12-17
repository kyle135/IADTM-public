# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIS_BUFFER_HDL_DIRECTORY    := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_buffer/hdl)
AXIS_BUFFER_HDL_INCLUDE      := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_buffer/inc)

#----------------------------------------------------------------------------------------
# Specificism by Inclusinsim
export ALL_VERILOG_INCLUDE   += $(AXIS_BUFFER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
AXIS_BUFFER_HVL_DIRECTORY    := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_buffer/hvl)

export ALL_VERILOG_HDL_FILES += \
        $(AXIS_BUFFER_HDL_DIRECTORY)/axis_buffer.sv

export ALL_VERILOG_HVL_FILES += \
        $(AXIS_BUFFER_HVL_DIRECTORY)/axis_buffer_tb.sv
