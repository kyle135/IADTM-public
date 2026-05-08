#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIS_TO_FIFO_HDL_DIRECTORY    := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_fifo/hdl)
AXIS_TO_FIFO_HDL_INCLUDE      := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_fifo/inc)
AXIS_TO_FIFO_HVL_DIRECTORY    := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_fifo/hvl)
AXIS_BUFFER_HDL_DIRECTORY2    := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_buffer/hdl)
#----------------------------------------------------------------------------------------
# Specificism by Inclusinsim
export ALL_VERILOG_INCLUDE   += $(AXIS_TO_FIFO_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files (axis_buffer HDL inlined — no sub-unit filelist to avoid pulling TB)
export ALL_VERILOG_HDL_FILES += \
	$(AXIS_BUFFER_HDL_DIRECTORY2)/axis_buffer.sv \
	$(AXIS_TO_FIFO_HDL_DIRECTORY)/axis_to_fifo.sv

export ALL_VERILOG_HVL_FILES += \
	$(AXIS_TO_FIFO_HVL_DIRECTORY)/axis_to_fifo_tb.sv
