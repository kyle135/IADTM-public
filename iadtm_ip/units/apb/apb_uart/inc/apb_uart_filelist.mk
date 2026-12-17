# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Locate our top-level paths
#------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
APB_UART_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_UART_HDL_DIRECTORY := $(abspath $(APB_UART_DIRECTORY)/hdl)
APB_UART_HVL_DIRECTORY := $(abspath $(APB_UART_DIRECTORY)/hvl)
APB_UART_INCLUDE := $(abspath $(APB_UART_DIRECTORY)/inc)
APB_DIRECTORY := $(abspath $(APB_UART_DIRECTORY)/..)

include $(abspath $(IADTM_IP_DIRECTORY)/units/peripheral/uart/inc/uart_filelist.mk)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(APB_UART_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(APB_DIRECTORY)/hdl/apb_hdl_pkg.sv \
	$(APB_UART_HDL_DIRECTORY)/apb_uart.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(APB_UART_HVL_DIRECTORY)/apb_uart_interface.sv \
	$(APB_UART_HVL_DIRECTORY)/apb_uart_hvl_pkg.sv \
	$(APB_UART_HVL_DIRECTORY)/apb_uart_uvm_tb.sv \
	$(APB_UART_HVL_DIRECTORY)/apb_uart_tb.sv
