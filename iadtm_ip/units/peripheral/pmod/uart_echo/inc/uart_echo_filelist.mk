#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
UART_ECHO_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
UART_ECHO_HDL_DIRECTORY := $(abspath $(UART_ECHO_DIRECTORY)/hdl)
UART_ECHO_INCLUDE       := $(abspath $(UART_ECHO_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(UART_ECHO_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(UART_ECHO_HDL_DIRECTORY)/uart_echo.v
