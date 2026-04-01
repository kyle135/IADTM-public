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

AXIM_UART_TOPS := axim_uart

include $(IADTM_DIRECTORY)/units/axim/axim_master_bfm/inc/axim_master_bfm_filelist.mk
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
    $(AXIM_UART_HVL_DIRECTORY)/c_model/uart.c
ALL_C_INCLUDE += \
    $(AXIM_UART_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
    $(AXIM_UART_INC_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
ALL_VERILOG_HDL_FILES     += \
	$(AXIM_UART_HDL_DIRECTORY)/axim_uart_parallel_to_serial.sv \
	$(AXIM_UART_HDL_DIRECTORY)/axim_uart_serial_to_parallel.sv \
	$(AXIM_UART_HDL_DIRECTORY)/axim_uart_timing_generator.sv \
	$(AXIM_UART_HDL_DIRECTORY)/axim_uart_transmitter.sv \
	$(AXIM_UART_HDL_DIRECTORY)/axim_uart_receiver.sv \
    $(AXIM_UART_HDL_DIRECTORY)/axim_uart.sv
#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
ALL_VERILOG_HVL_FILES      += \
	$(AXIM_UART_HVL_DIRECTORY)/axim_uart_tb.sv
