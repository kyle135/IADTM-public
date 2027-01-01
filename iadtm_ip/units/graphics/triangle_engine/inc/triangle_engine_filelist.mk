# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
TRIANGLE_ENGINE_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
TRIANGLE_ENGINE_HDL_DIRECTORY := $(abspath $(TRIANGLE_ENGINE_DIRECTORY)/hdl)
TRIANGLE_ENGINE_HVL_DIRECTORY := $(abspath $(TRIANGLE_ENGINE_DIRECTORY)/hvl)
TRIANGLE_ENGINE_INCLUDE       := $(abspath $(TRIANGLE_ENGINE_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(TRIANGLE_ENGINE_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_regs.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_geometry.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_gate.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_setup.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_find.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_edges.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_walk.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_texture.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_fog.sv \
	$(TRIANGLE_ENGINE_HDL_DIRECTORY)/triangle_engine_line.sv \
	$(IADTM_IP_DIRECTORY)/units/apb/apb_register_bank/hdl/apb_register_bank.sv \
	$(IADTM_IP_DIRECTORY)/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(TRIANGLE_ENGINE_HVL_DIRECTORY)/triangle_engine_model_pkg.sv \
	$(TRIANGLE_ENGINE_HVL_DIRECTORY)/triangle_engine_tb.sv \
	$(TRIANGLE_ENGINE_HVL_DIRECTORY)/triangle_engine_scene_tb.sv
#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(TRIANGLE_ENGINE_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
	$(TRIANGLE_ENGINE_HVL_DIRECTORY)/c_model/triangle_engine_model.cpp \
	$(TRIANGLE_ENGINE_HVL_DIRECTORY)/c_model/triangle_engine_geometry.cpp \
	$(TRIANGLE_ENGINE_HVL_DIRECTORY)/c_model/triangle_engine_cutter.cpp \
	$(TRIANGLE_ENGINE_HVL_DIRECTORY)/c_model/triangle_engine_dpi.cpp
