# FPGA vendor tool roots
export ALTERA_HOME           := /NAS/tools/altera/18.0

export MICROCHIP_COMMON_HOME := /NAS/tools/microchip/Common
export LIBERO_HOME           := /NAS/tools/microchip/Libero_SoC_2025.1
export XILINX_HOME           := /NAS/tools/xilinx


# Open-source tool roots
export OPENSOURCE_HOME       := /NAS/tools/opensource
export OPENROAD_HOME         := /NAS/tools/openroad
export VERILATOR_HOME        := /NAS/tools/verilator/5.048
export SV2V_HOME             := /NAS/tools/sv2v
export SURFER_HOME           := /NAS/tools/surfer

# Derived convenience paths for FPGA builds
export QUARTUS_HOME      := $(ALTERA_HOME)/quartus
export QUARTUS_BIN       := $(QUARTUS_HOME)/bin
export XILINX_VIVADO_HOME := $(XILINX_HOME)/2023.2/Vivado
export XILINX_ISE_HOME    := $(XILINX_HOME)/14.7/ISE_DS/ISE

export LM_LICENSE_FILE      := $(ALTERA_HOME)/Lic_Q18+IP.dat:
export LM_LICENSE_FILE      += $(XILINX_HOME)/2023.2/Xlnx_2023_2.lic:
export LM_LICENSE_FILE      += $(XILINX_HOME)/14.7/xilinx_ise.lic

# Shared toolchain configuration for FPGA targets.
include $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../../iadtm_ip/inc/tools.mk)