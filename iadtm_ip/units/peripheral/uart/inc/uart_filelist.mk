#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
UART_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)
UART_HDL_DIRECTORY  := $(abspath $(UART_DIRECTORY)/hdl)
UART_INCLUDE        := $(abspath $(UART_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(UART_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(UART_HDL_DIRECTORY)/uart_parallel_to_serial.sv \
	$(UART_HDL_DIRECTORY)/uart_serial_to_parallel.sv \
	$(UART_HDL_DIRECTORY)/uart_timing_generator.sv \
	$(UART_HDL_DIRECTORY)/uart_transmitter.sv \
	$(UART_HDL_DIRECTORY)/uart_rx_simple.sv \
	$(UART_HDL_DIRECTORY)/uart_receiver.sv
