# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY            := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
AXIM_GPIO_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_gpio/hdl)
AXIM_GPIO_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_gpio/inc)
AXIM_GPIO_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_gpio/hvl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE    += $(AXIM_GPIO_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
export ALL_VERILOG_HDL_FILES  += \
        $(AXIM_GPIO_HDL_DIRECTORY)/axim_gpio.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES  += \
        $(AXIM_GPIO_HVL_DIRECTORY)/axim_gpio_tb.sv
