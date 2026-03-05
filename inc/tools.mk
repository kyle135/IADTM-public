#----------------------------------------------------------------------------------------
# Root-level tools.mk
#
# This file delegates to the canonical tool/recipe definitions in
# iadtm_ip/inc/tools.mk.  Override any variables BEFORE the include
# if a project-level Makefile needs different values.
#
# Example:  The FPGA projects under iadtm_fpga/ may set
#   XILINX_VERSION := 2025.1
# before including this file.
#----------------------------------------------------------------------------------------

# Resolve the path to iadtm_ip relative to this file's location.
_ROOT_TOOLS_MK_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
IADTM_IP_DIRECTORY ?= $(abspath $(_ROOT_TOOLS_MK_DIR)/../iadtm_ip)

include $(IADTM_IP_DIRECTORY)/inc/tools.mk
