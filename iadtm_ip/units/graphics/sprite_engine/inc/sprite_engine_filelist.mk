# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
SPRITE_ENGINE_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
SPRITE_ENGINE_HDL_DIRECTORY := $(abspath $(SPRITE_ENGINE_DIRECTORY)/hdl)
SPRITE_ENGINE_HVL_DIRECTORY := $(abspath $(SPRITE_ENGINE_DIRECTORY)/hvl)
SPRITE_ENGINE_INCLUDE       := $(abspath $(SPRITE_ENGINE_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(SPRITE_ENGINE_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/sprite_engine_tb.sv
