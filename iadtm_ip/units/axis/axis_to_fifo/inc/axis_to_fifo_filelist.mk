#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE             := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY           := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
IADTM_VIP_DIRECTORY          := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
XILINX_IP_DIRECTORY          := $(abspath $(IADTM_IP_DIRECTORY)/../xilinx_ip)
#----------------------------------------------------------------------------------------
# Localism
AXIS_TO_FIFO_HDL_DIRECTORY    := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_fifo/hdl)
AXIS_TO_FIFO_HDL_INCLUDE      := $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_to_fifo/inc)
#----------------------------------------------------------------------------------------
# Dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_asynchronous/inc/asynchronous_fifo_filelist.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axis/axis_buffer/inc/axis_buffer_filelist.mk)
-include $(abspath $(XILINX_IP_DIRECTORY)/units/axis_protocol_checker/inc/axis_protocol_checker_filelist.mk)
#----------------------------------------------------------------------------------------
# Specificism by Inclusinsim
export ALL_VERILOG_INCLUDE   += $(AXIS_TO_FIFO_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(AXIS_TO_FIFO_HDL_DIRECTORY)/axis_to_fifo.sv
