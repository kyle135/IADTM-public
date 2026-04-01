#----------------------------------------------------------------------------------------
# Locate our damn selves.
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
APBMEMORYINTERFACE_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_DIRECTORY := $(abspath $(APBMEMORYINTERFACE_DIRECTORY)/..)
APBMEMORYINTERFACE_HDL_DIRECTORY := $(abspath $(APBMEMORYINTERFACE_DIRECTORY)/hdl)
APBMEMORYINTERFACE_HVL_DIRECTORY := $(abspath $(APBMEMORYINTERFACE_DIRECTORY)/hvl)
APBMEMORYINTERFACE_INCLUDE := $(abspath $(APBMEMORYINTERFACE_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Include submodules
include $(IADTM_IP_DIRECTORY)/units/Memory/SimpleMemory/inc/SimpleMemory_filelist.mk
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += 
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES +=
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(APB_DIRECTORY)/.. \
	$(APBMEMORYINTERFACE_DIRECTORY) \
	$(APBMEMORYINTERFACE_INCLUDE) \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/sequence_items/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/config/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/sequence/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/sequencer/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/monitor/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/driver/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/predictor/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/agent/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/score_board/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/environment/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(APB_DIRECTORY)/hvl/apb_hvl_pkg.sv \
	$(APB_DIRECTORY)/hvl/interface/src/apb_interface.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/interface/src/apb_memory_interface_interface.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/apb_memory_interface_hvl_pkg.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/apb_memory_interface_tb.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/sequence_items/src/apb_memory_interface_sequence_item.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/config/src/apb_memory_interface_config.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/sequence/src/apb_memory_interface_sequence.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/sequencer/src/apb_memory_interface_sequencer.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/monitor/src/apb_memory_interface_monitor.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/driver/src/apb_memory_interface_driver.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/predictor/src/apb_memory_interface_predictor.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/agent/src/apb_memory_interface_agent.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/score_board/src/apb_memory_interface_score_board.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/environment/src/apb_memory_interface_environment.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/test/src/apb_memory_interface_test.svh