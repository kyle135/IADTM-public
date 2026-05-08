#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY            := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
GPIO_CONTROLLER_HDL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_gpio/hdl)
GPIO_CONTROLLER_HDL_INCLUDE   := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_gpio/inc)
GPIO_CONTROLLER_HVL_DIRECTORY := $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_gpio/hvl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE    += $(GPIO_CONTROLLER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
export ALL_VERILOG_HDL_FILES  += \
        $(GPIO_CONTROLLER_HDL_DIRECTORY)/gpio_controller.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES  += \
        $(GPIO_CONTROLLER_HVL_DIRECTORY)/gpio_controller_tb.sv
