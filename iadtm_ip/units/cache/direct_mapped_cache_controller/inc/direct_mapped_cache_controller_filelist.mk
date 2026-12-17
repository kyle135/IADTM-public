# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
DIRECT_MAPPED_CACHE_CONTROLLER_DIRECTORY  := $(abspath $(IADTM_IP_DIRECTORY)/units/cache/direct_mapped_cache_controller)
DIRECT_MAPPED_CACHE_CONTROLLER_HDL        := $(abspath $(DIRECT_MAPPED_CACHE_CONTROLLER_DIRECTORY)/hdl)
DIRECT_MAPPED_CACHE_CONTROLLER_PKG        := $(abspath $(DIRECT_MAPPED_CACHE_CONTROLLER_DIRECTORY)/packages)
DIRECT_MAPPED_CACHE_CONTROLLER_INCLUDE    := $(abspath $(DIRECT_MAPPED_CACHE_CONTROLLER_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE   += $(DIRECT_MAPPED_CACHE_CONTROLLER_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
# direct_mapped_cache_controller_hdl_pkg.sv is a half-written placeholder
# (cache_controller_design_package) with unresolved typedef names, missing
# semicolons, and $log2/$clog2 mix-ups. The synthesizable HDL imports
# direct_mapped_cache_controller_pkg, not this one — so it's dropped from
# the filelist until someone wants to flesh it out.
#
# The AHB-Lite wrapper (ahb_direct_mapped_cache) lives in its own unit
# under units/ahb/ahb_direct_mapped_cache/. Including this filelist from
# that unit's filelist pulls in just the protocol-agnostic controller.
export ALL_VERILOG_HDL_FILES += \
	$(DIRECT_MAPPED_CACHE_CONTROLLER_PKG)/direct_mapped_cache_controller_pkg.sv \
	$(DIRECT_MAPPED_CACHE_CONTROLLER_HDL)/direct_mapped_cache_controller.sv
