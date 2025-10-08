#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY            := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
FIFO_READ_BUFFER_HDL_DIRECTORY:= $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/FIFO_Read_Buffer/hdl)
FIFO_READ_BUFFER_HDL_INCLUDE  := $(abspath $(IADTM_IP_DIRECTORY)/units/FIFO/FIFO_Read_Buffer/inc)
#----------------------------------------------------------------------------------------
# Dependencies

#----------------------------------------------------------------------------------------
# Specificism by Inclusinsim
export ALL_VERILOG_INCLUDE    += $(FIFO_READ_BUFFER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES += \
	$(FIFO_READ_BUFFER_HDL_DIRECTORY)/FIFO_Read_Buffer.sv
