
#---------------------------------------------------------------------------------------
# Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
#                  Creative Commons Attribution 4.0 International.
# Company:         It's All Digital To Me
# Engineer:        Kyle D. Gilsdorf
# Design Name:     basic_synchronous_logic
# Unit Name:       toggle_dff
#----------------------------------------------------------------------------------------
TOGGLE_DFF_INC_MAKEFILE     := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
TOGGLE_DFF_INC_DIR          := $(dir $(TOGGLE_DFF_INC_MAKEFILE))
TOGGLE_DFF_HDL_DIRECTORY    := $(abspath $(TOGGLE_DFF_INC_DIR)/../hdl)
TOGGLE_DFF_HVL_DIRECTORY    := $(abspath $(TOGGLE_DFF_INC_DIR)/../hvl)

export ALL_VERILOG_INCLUDE   +=

export ALL_VERILOG_HDL_FILES += \
	$(TOGGLE_DFF_HDL_DIRECTORY)/behavioral_toggle_dff.sv \
	$(TOGGLE_DFF_HDL_DIRECTORY)/toggle_flip_flop.sv

export ALL_VERILOG_HVL_FILES += \
	$(TOGGLE_DFF_HVL_DIRECTORY)/toggle_dff_tb.sv

