#----------------------------------------------------------------------------------------
#
#
#
#----------------------------------------------------------------------------------------
FPGA_INC_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
FPGA_INC_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
FPGA_IADTM_ROOT             := $(abspath $(FPGA_INC_MAKEFILE_DIRECTORY)/../..)


include "$(abspath $($FPGA_IADTM_ROOT)/iadtm_ip/inc/tools.mk)"


#----------------------------------------------------------------------------------------
# Open-source tool roots
#----------------------------------------------------------------------------------------
OPENSOURCE_HOME       := /NAS/tools/opensource
OPENROAD_HOME         := /NAS/tools/openroad
VERILATOR_HOME        := /NAS/tools/verilator/5.048
SV2V_HOME             := /NAS/tools/sv2v/0.0.13
SURFER_HOME           := /NAS/tools/surfer

#-----------------------------------------------------------
# Altera Tools
#-----------------------------------------------------------
ALTERA_HOME := /NAS/tools/altera/18.0
QUARTUS_HOME := $(ALTERA_HOME)/quartus
QUARTUS_BIN := $(QUARTUS_HOME)/bin

export LM_LICENSE_FILE += $(ALTERA_HOME)/Lic_Q18+IP.dat:
QUARTUS     := $(QUARTUS_BIN)
QUARTUS_MAP := $(QUARTUS)/quartus_map
QUARTUS_FIT := $(QUARTUS)/quartus_fit
QUARTUS_ASM := $(QUARTUS)/quartus_asm
QUARTUS_STA := $(QUARTUS)/quartus_sta
QUARTUS_PGM := $(QUARTUS)/quartus_pgm
QUARTUS_EDA := $(QUARTUS)/quartus_eda


#----------------------------------------------------------------------------------------
# Xilinx Tools
#----------------------------------------------------------------------------------------
export XILINX_HOME           := /NAS/tools/xilinx
export XILINX_VIVADO_HOME := $(XILINX_HOME)/2023.2/Vivado
export XILINX_ISE_HOME    := $(XILINX_HOME)/14.7/ISE_DS/ISE


export PATH += $(XILINX_VIVADO_HOME)



#----------------------------------------------------------
# Microchip Tools

export MICROCHIP_COMMON_HOME := /NAS/tools/microchip/Common

export LIBERO_HOME           := /NAS/tools/microchip/Libero_SoC_2025.1

export LM_LICENSE_FILE      := $(ALTERA_HOME)/Lic_Q18+IP.dat:
export LM_LICENSE_FILE      += $(XILINX_HOME)/2023.2/Xlnx_2023_2.lic:
export LM_LICENSE_FILE      += $(XILINX_HOME)/14.7/xilinx_ise.lic


export PATH := $XILINX_VIVADO_HOME  $(PATH)

all: quartus_all

build: quartus_all

fpga_display: 
	@echo "FPGA Tools"
	


.altera.quartus.quartus_all: bit

.altera.quartus.quartus_smoke: synth fit asm sta

.altera.quartus.synth.timestamp: $(PROJECT_FILE)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
		$(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

.altera.quartus.synth_check.timestamp:
	$(PROJECT_FILE) $(QUARTUS_MAP) \
		--analysis_and_elaboration --read_settings_files=on --write_settings_files=off
		$(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

.altera.quartus.fit.timestamp.timestamp: $(PROJECT_FILE)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
		$(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

.altera.quartus.asm.timestamp: $(PROJECT_FILE)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
		$(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

.altera.quartus.sta.timestamp: $(PROJECT_FILE)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

.altera.quartus.bit.timestamp: $(PROJECT_FILE)
	$(QUARTUS_MAP) --read_settings_files=on --write_settings_files=off \
		$(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_FIT) --read_settings_files=off --write_settings_files=off \
		$(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_ASM) --read_settings_files=off --write_settings_files=off \
		$(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)
	$(QUARTUS_STA) $(PROJECT_DIR)/$(PROJECT) -c $(PROJECT)

.altera.quartus.program.timestamp: $(SOF_FILE)
	$(QUARTUS_PGM) --cable="$(CABLE)" --mode=JTAG --operation="p;$(SOF_FILE)"


#-------------------------------------------
# Xilinx Tools
#----------------------------------------------------------------------------------------
.xilinx.vivado.comp_sv.timestamp: display_design_information
	set -o pipefail; \
		$(XVLOG) \
			-sv \
			-uvm_version 1.2 \
			-log xvlog_$(TOP_NAME)_tb.log \
			$(addprefix +incdir+,$(filter $(wildcard %),$(VERILOG_INCLUDE))) \
			$(XILINX_VIVADO_HOME)/ids_lite/ISE/verilog/src/glbl.v \
			$(VERILOG_HDL_FILES) \
			$(VERILOG_HVL_FILES) \
	| tee $(TOP_NAME)_xvlog.log;
	touch $@

## https://docs.amd.com/r/en-US/ug900-vivado-logic-simulation/xsc-Compiler
.xilinx.vivado.comp_c.timestamp: .xilinx.vivado.comp_sv.timestamp
        @if echo "$(ALL_C_FILES)" | grep -q '[^[:space:]]'; then \
                echo "-sv_lib dpi.so" > .sv_lib_dpi.flag; \
                xsc \
                -work $(UNIT_NAME) \
                $(addprefix --gcc_compile_options -I,$(C_INCLUDE)) \
                $(C_FILES); \
                mv ./xsim.dir/$(UNIT_NAME)/xsc/dpi.so dpi.so; \
        else \
                echo "[INFO] No C files to compile (ALL_C_FILES is empty or whitespace). Skipping C compilation."; \
                echo "" > .sv_lib_dpi.flag; \
        fi
        touch $@

.xilinx.vivado.elab.timestamp: .xilinx.vivado.comp_c.timestamp
        $(foreach top, $(TOPS), \
                set -o pipefail; \
                SV_LIB_DPI=$$(cat .sv_lib_dpi.flag); \
                $(XELAB) \
                        $$SV_LIB_DPI \
                        -uvm_version 1.2 \
                        -mt 4 \
                        -timescale "1ns/1ps" \
                        -O0 \
                        -L xil_defaultlib \
                        -L uvm \
                        -L xilinx_vip \
                        -L unisims_ver \
                        -L unimacro_ver \
                        -L secureip \
                        -L xpm \
                        -snapshot $(top)_tb_snapshot \
                        -top $(top)_tb glbl \
                        | tee $(top)_xelab.log; \
        )
        touch $@

.xilinx.vivado.simulate.timestamp: .xilinx.vivado.elab.timestamp
        $(foreach top, $(TOPS), \
                set -o pipefail; \
                $(XSIM) \
                        -R \
                        $(top)_tb_snapshot \
                        | tee $(top)_xsim.log; \
        )
        touch $@



.xilinx.vivado.gui_simulate.timestamp: .xilinx.vivado.elab.timestamp
        $(foreach top, $(TOPS), \
                set -o pipefail; \
                $(XSIM) \
                        --gui \
                        $(top)_tb_snapshot \
                        | tee $(top)_xsim_gui.log; \
        )
        touch $@


# Shared toolchain configuration for FPGA targets.
include $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../../iadtm_ip/inc/tools.mk)_I
