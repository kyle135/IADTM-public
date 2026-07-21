# FPGA vendor tool roots
export ALTERA_HOME           := /NAS/tools/altera/18.0
export LM_LICENSE_FILE       := $(ALTERA_HOME)/Lic_Q18+IP.dat
export MICROCHIP_COMMON_HOME := /NAS/tools/microchip/Common
export LIBERO_HOME           := /NAS/tools/microchip/Libero_SoC_2025.1
export XILINX_HOME           := /NAS/tools/xilinx


# Open-source tool roots
export OPENSOURCE_HOME       := /NAS/tools/opensource
export OPENROAD_HOME         := /NAS/tools/openroad
export VERILATOR_HOME        := /NAS/tools/verilator/5.048
export SV2V_HOME             := /NAS/tools/sv2v-linux
export SURFER_HOME           := /NAS/tools/surfer

# Derived convenience paths for FPGA builds
export QUARTUS_HOME      := $(ALTERA_HOME)/quartus
export QUARTUS_BIN       := $(QUARTUS_HOME)/bin
export XILINX_VIVADO_HOME := $(XILINX_HOME)/Vivado

# Shared toolchain configuration for FPGA targets.
include $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../../iadtm_ip/inc/tools.mk)