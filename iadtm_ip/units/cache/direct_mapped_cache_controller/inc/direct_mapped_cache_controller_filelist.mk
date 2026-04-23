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
export ALL_VERILOG_HDL_FILES += \
	$(DIRECT_MAPPED_CACHE_CONTROLLER_PKG)/direct_mapped_cache_controller_hdl_pkg.sv \
	$(DIRECT_MAPPED_CACHE_CONTROLLER_PKG)/direct_mapped_cache_controller_pkg.sv \
	$(DIRECT_MAPPED_CACHE_CONTROLLER_HDL)/direct_mapped_cache_controller.sv \
	$(DIRECT_MAPPED_CACHE_CONTROLLER_HDL)/ahb_direct_mapped_cache.sv
