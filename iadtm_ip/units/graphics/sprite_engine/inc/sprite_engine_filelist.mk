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
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine.sv \
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine_regs.sv \
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine_list.sv \
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine_find.sv \
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine_walk.sv \
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine_cache.sv \
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine_color.sv \
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine_line.sv \
	$(SPRITE_ENGINE_HDL_DIRECTORY)/sprite_engine_mix.sv \
	$(IADTM_IP_DIRECTORY)/units/apb/apb_register_bank/hdl/apb_register_bank.sv \
	$(IADTM_IP_DIRECTORY)/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
	$(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/sprite_engine_tb.sv \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/sprite_engine_small_tb.sv \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/sprite_engine_bg_tb.sv \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/sprite_engine_scene_tb.sv \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/sprite_engine_scene_bg_tb.sv \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/sprite_engine_two_tb.sv \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/sprite_engine_model_pkg.sv \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/sprite_engine_model_tb.sv
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(SPRITE_ENGINE_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/c_model/sprite_engine_model.cpp \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/c_model/sprite_engine_scene.cpp \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/c_model/sprite_engine_cases.cpp \
	$(SPRITE_ENGINE_HVL_DIRECTORY)/c_model/sprite_engine_dpi.cpp
