#--------------------------------------------------------------------------------------------------
# Locate our damn selves.
#--------------------------------------------------------------------------------------------------
PROJECT_SETUP_MAKEFILE			:= $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
PROJECT_SETUP_MAKEFILE_DIRECTORY:= $(dir $(PROJECT_SETUP_MAKEFILE))
PROJECT_SETUP_PROJECT_DIRECTORY	:= $(abspath $(PROJECT_SETUP_MAKEFILE_DIRECTORY)/../..)
#--------------------------------------------------------------------------------------------------
# Define Variables
#--------------------------------------------------------------------------------------------------
SHELL							:= /bin/bash
NAS								:= $(abspath /NAS)
WHOAMI							:= $(shell whoami)
HOST_TYPE						:= $(shell arch)

#--------------------------------------------------------------------------------------------------
# Define Global Simulation Directories
#--------------------------------------------------------------------------------------------------
export COMMON_DIRECTORY				:= $(abspath $(PROJECT_DIRECTORY)/hdl)
export COMMON_DESIGN_DIRECTORY		:= $(abspath $(COMMON_DIRECTORY)/design)
export COMMON_SIMULATION_DIRECTORY	:= $(abspath $(COMMON_DIRECTORY)/simulation)

#--------------------------------------------------------------------------------------------------
# Global include directories
#--------------------------------------------------------------------------------------------------
export COMMON_INCLUDE_DIRECTORY				:= $(COMMON_DIRECTORY)/include
export COMMON_DESIGN_INCLUDE_DIRECTORY		:= $(COMMON_DESIGN_DIRECTORY)/include
export COMMON_SIMULATION_INCLUDE_DIRECTORY	:= $(COMMON_SIMULATION_DIRECTORY)/include
#--------------------------------------------------------------------------------------------------
# Define lower level module's directories
#--------------------------------------------------------------------------------------------------
SYSTEM_CONTROLLER_DESIGN_UNIT_DIRECTORY		:= $(COMMON_DESIGN_DIRECTORY)/system_controller
ETHERNET_DIRECTORY							:= $(COMMON_DESIGN_DIRECTORY)/ethernet

#--------------------------------------------------------------------------------------------------
# Simulation / BFM directories
#--------------------------------------------------------------------------------------------------
export COMMON_SIMULATION_INTERFACES_DIRECTORY			:= $(abspath $(COMMON_SIMULATION_DIRECTORY)/uvm/interfaces)
export COMMON_SIMULATION_BUS_FUNCTIONAL_MODELS_DIRECTORY:= $(abspath $(COMMON_SIMULATION_DIRECTORY)/modules/bus_functional_models)

#--------------------------------------------------------------------------------------------------
# Include environment setup Makefiles
#--------------------------------------------------------------------------------------------------
-include $(abspath $(PROJECT_SETUP_PROJECT_DIRECTORY)/inc/makefiles/shellColour.mk)

.PHONY: timestamp display_environment_settings

timestamp: clean
	$(info TIME_STAMP : $(TIME_STAMP))
#--------------------------------------------------------------------------------------------------
# Display Environment
#--------------------------------------------------------------------------------------------------
display_environment_settings: timestamp
	$(info USER              : $(WHOAMI))
	$(info HOST_TYPE         : $(HOST_TYPE))
	$(info PROJECT_NAME      : $(PROJECT_NAME))
	$(info PROJECT_DIRECTORY : $(PROJECT_DIRECTORY))

