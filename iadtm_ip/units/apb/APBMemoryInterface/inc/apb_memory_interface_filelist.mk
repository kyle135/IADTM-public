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
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/SequenceItems/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Config/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Sequence/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Sequencer/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Monitor/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Driver/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Predictor/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Agent/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/ScoreBoard/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Environment/src \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Test/src
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(APB_DIRECTORY)/hvl/apb_hvl_pkg.sv \
	$(APB_DIRECTORY)/hvl/Interface/src/apb_interface.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Interface/src/apb_memory_interface_interface.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/apb_memory_interface_hvl_pkg.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/apb_memory_interface_tb.sv \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/SequenceItems/src/apb_memory_interface_sequence_item.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Config/src/apb_memory_interface_config.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Sequence/src/apb_memory_interface_sequence.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Sequencer/src/apb_memory_interface_sequencer.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Monitor/src/apb_memory_interface_monitor.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Driver/src/apb_memory_interface_driver.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Predictor/src/apb_memory_interface_predictor.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Agent/src/apb_memory_interface_agent.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/ScoreBoard/src/apb_memory_interface_score_board.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Environment/src/apb_memory_interface_environment.svh \
	$(APBMEMORYINTERFACE_HVL_DIRECTORY)/Test/src/apb_memory_interface_test.svh