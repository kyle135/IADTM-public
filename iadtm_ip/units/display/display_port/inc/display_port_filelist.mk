# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
DISPLAY_PORT_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
DISPLAY_PORT_HDL_DIRECTORY := $(abspath $(DISPLAY_PORT_DIRECTORY)/hdl)
DISPLAY_PORT_HVL_DIRECTORY := $(abspath $(DISPLAY_PORT_DIRECTORY)/hvl)
DISPLAY_PORT_INCLUDE       := $(abspath $(DISPLAY_PORT_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(DISPLAY_PORT_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DISPLAY_PORT_HDL_DIRECTORY)/dp_8b10b_encoder.sv \
	$(DISPLAY_PORT_HDL_DIRECTORY)/dp_aux_ctrl.sv \
	$(DISPLAY_PORT_HDL_DIRECTORY)/dp_link_trainer.sv \
	$(DISPLAY_PORT_HDL_DIRECTORY)/display_port.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(DISPLAY_PORT_HVL_DIRECTORY)/display_port_hvl_pkg.sv \
	$(DISPLAY_PORT_HVL_DIRECTORY)/dp_aux_sink_model.sv \
	$(DISPLAY_PORT_HVL_DIRECTORY)/dp_aux_ctrl_tb.sv \
	$(DISPLAY_PORT_HVL_DIRECTORY)/display_port_tb.sv
