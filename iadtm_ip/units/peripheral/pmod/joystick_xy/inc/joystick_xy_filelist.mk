#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
JOYSTICK_XY_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
JOYSTICK_XY_HDL_DIRECTORY := $(abspath $(JOYSTICK_XY_DIRECTORY)/hdl)
JOYSTICK_XY_INCLUDE       := $(abspath $(JOYSTICK_XY_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(JOYSTICK_XY_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(JOYSTICK_XY_HDL_DIRECTORY)/joystick_xy.v
