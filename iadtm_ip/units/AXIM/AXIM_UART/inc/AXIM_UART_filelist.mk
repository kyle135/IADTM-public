#########################################################################################
# XXX_VERILOG_RTL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_SIM_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export MAKEFILE_DIRECTORY:= $(dir $(CURRENT_MAKEFILE))
export IADTM_DIRECTORY:= $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
export AXIM_UART_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)

export AXIM_UART_HDL_DIRECTORY := $(abspath $(AXIM_UART_DIRECTORY)/hdl)
export AXIM_UART_HVL_DIRECTORY := $(abspath $(AXIM_UART_DIRECTORY)/hvl)
export AXIM_UART_INC_DIRECTORY := $(abspath $(AXIM_UART_DIRECTORY)/inc)

AXIM_UART_MODELS := \
    Behavioral \
    DataFlow \
    Structural

AXIM_UART_TOPS := AXIM_UART

include $(IADTM_DIRECTORY)/units/AXIM/AXIM_Master_BFM/inc/AXIM_Master_BFM_filelist.mk
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
    $(AXIM_UART_HVL_DIRECTORY)/CModel/UART.c
ALL_C_INCLUDE += \
    $(AXIM_UART_HVL_DIRECTORY)/CModel
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
    $(AXIM_UART_INC_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
ALL_VERILOG_HDL_FILES     += \
	$(AXIM_UART_HDL_DIRECTORY)/AXIM_UART_ParallelToSerial.sv \
	$(AXIM_UART_HDL_DIRECTORY)/AXIM_UART_SerialToParallel.sv \
	$(AXIM_UART_HDL_DIRECTORY)/AXIM_UART_TimingGenerator.sv \
	$(AXIM_UART_HDL_DIRECTORY)/AXIM_UART_Transmitter.sv \
	$(AXIM_UART_HDL_DIRECTORY)/AXIM_UART_Receiver.sv \
    $(AXIM_UART_HDL_DIRECTORY)/AXIM_UART.sv
#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
ALL_VERILOG_HVL_FILES      += \
	$(AXIM_UART_HVL_DIRECTORY)/AXIM_UART_tb.sv
