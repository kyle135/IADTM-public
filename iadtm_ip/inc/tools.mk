#----------------------------------------------------------------------------------------
# Time-Stamp Generation
#----------------------------------------------------------------------------------------
HOUR			:= $(shell date +'%H.%M.%S' | cut -c 1,2)
MINUTE			:= $(shell date +'%H.%M.%S' | cut -c 4,5)
SECOND			:= $(shell date +'%H.%M.%S' | cut -c 7,8)
CLOCK_TIME		:= $(HOUR).$(MINUTE).$(SECOND)
DAY				:= $(shell date +'%m.%d.%Y' | cut -c 4,5)
MONTH			:= $(shell date +'%m.%d.%Y' | cut -c 1,2)
YEAR			:= $(shell date +'%m.%d.%Y' | cut -c 7,8,9,10)
CALENDAR_DATE	:= $(YEAR).$(MONTH).$(DAY)
TIME_STAMP		:= $(CALENDAR_DATE)_$(CLOCK_TIME)

#----------------------------------------------------------------------------------------
# Macros
#----------------------------------------------------------------------------------------
uniq = $(eval _uniq := $1)$(strip $(foreach _,$(_uniq),$(if $(filter $_,$(_uniq)),$(eval _uniq := $(filter-out $_,$(_uniq)))$_)))

#----------------------------------------------------------------------------------------
# Xilinx Tools
#----------------------------------------------------------------------------------------
export XILINX_VERSION := 2024.2
export XILINX_HOME := /NAS/tools/Xilinx
export XILINX_VIVADO_HOME := $(XILINX_HOME)/Vivado/$(XILINX_VERSION)
export XILINX_VIVADO_BIN  := $(XILINX_VIVADO_HOME)/bin
export PATH := $(PATH):$(XILINX_VIVADO_BIN)

export XVLOG := $(XILINX_VIVADO_BIN)/xvlog
export XELAB := $(XILINX_VIVADO_BIN)/xelab
export XSIM := $(XILINX_VIVADO_BIN)/xsim

#----------------------------------------------------------------------------------------
# Questa Tools
#----------------------------------------------------------------------------------------
export QUESTA_HOME := /NAS/tools/QuestaSim
export QUESTA_HOME_BIN := $(QUESTA_HOME)/linux_x86_64
export PATH := $(PATH):$(QUESTA_HOME_BIN)

export VLIB := $(abspath $(QUESTA_HOME_BIN)/vlib)
export VMAP := $(abspath $(QUESTA_HOME_BIN)/vmap)
export VLOG := $(abspath $(QUESTA_HOME_BIN)/vlog)
export VSIM := $(abspath $(QUESTA_HOME_BIN)/vsim)

#----------------------------------------------------------------------------------------
# Source Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HDL_INCLUDE +=
ALL_C_FILES +=
ALL_VERILOG_HDL_FILES +=
ALL_VERILOG_HVL_FILES +=

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
clean_global : clean
	@rm -rf .questa* .xilinx* .vivado* .vitis* .xvlog* .xelab* .xsim* *.log *.timestamp
	@rm -rf $(IP_NAME)_$(UNIT_NAME)_work

display_tools : clean_global
	@echo "[iVerilog]            $(shell which iverilog)"
	@echo "[GTKWave]             $(shell which gtkwave)"  
	@echo "[Vivado]              $(shell which vivado)"
	@echo "[QuestaSim]           $(shell which vsim.exe)"

display_directories: display_tools
	@echo "[IADTM_IP_DIRECTORY]  $(IADTM_IP_DIRECTORY)"

display_files: display_directories
	@echo "[C_INCLUDE]           $(C_INCLUDE)"
	@echo "[C_FILES]             $(C_FILES)"
	@echo "[VERILOG_INCLUDE]     $(VERILOG_INCLUDE)"
	@echo "[VERILOG_HDL_FILES]   $(VERILOG_HDL_FILES)"
	@echo "[VERILOG_HVL_FILES]   $(VERILOG_HVL_FILES)"

display_design_information: display_files
	@echo "[UNIT_NAME]           $(UNIT_NAME)"
	@echo "[TOPS]                $(TOPS)"
	@echo "[TOP_NAME]            $(TOP_NAME)"

#----------------------------------------------------------------------------------------
# Xilinx Vivado Simulator (https://www.xilinx.com/products/design-tools/vivado.html)
#----------------------------------------------------------------------------------------
.xilinx.comp_sv.timestamp: display_design_information
	touch .xilinx.comp_sv.timestamp
	$(XVLOG) \
		-uvm_version 1.2 \
		-log xvlog_$(TOP_NAME)_tb.log \
		--relax \
		-d YEAR=12\'d$(YEAR) \
		-d MONTH=4\'d$(MONTH) \
		-d DAY=5\'d$(DAY) \
		-d HOUR=5\'d$(HOUR) \
		-d MINUTE=6\'d$(MINUTE) \
		-d SECOND=6\'d$(SECOND) \
		-sv \
		-L xil_defaultlib \
		-L uvm \
		-L xilinx_vip \
		-L unisims_ver \
		-L unimacro_ver \
		-L secureip \
		-L xpm \
		$(addprefix -i ,$(VERILOG_INCLUDE)) \
		$(XILINX_VIVADO_HOME)/ids_lite/ISE/verilog/src/glbl.v \
		$(VERILOG_HDL_FILES) \
		$(VERILOG_HVL_FILES) \
		| tee $(TOP_NAME)_xvlog.log;

## https://docs.amd.com/r/en-US/ug900-vivado-logic-simulation/xsc-Compiler
.xilinx.comp_c.timestamp: .xilinx.comp_sv.timestamp
	@if [ -z "$(ALL_C_FILES)" ]; then \
		echo "[INFO] No C files to compile (ALL_C_FILES is empty). Skipping C compilation."; \
		touch dpi.so; \
	else \
		xsc \
			-work $(UNIT_NAME) \
			$(addprefix --gcc_compile_options -I,$(C_INCLUDE)) \
			$(C_FILES); \
		mv ./xsim.dir/$(UNIT_NAME)/xsc/dpi.so dpi.so; \
	fi
	touch .xilinx.comp_c.timestamp

.xilinx.elab.timestamp: .xilinx.comp_c.timestamp
	touch .xilinx.elab.timestamp
	$(foreach top, $(TOPS), \
		$(XELAB) \
			-sv_lib dpi.so \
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


.xilinx.simulate.timestamp: .xilinx.elab.timestamp
	touch .xilinx.simulate.timestamp
	$(foreach top, $(TOPS), \
		$(XSIM) \
			-R \
			$(top)_tb_snapshot \
			| tee $(top)_xsim.log; \
	)


.xilinx.gui_simulate.timestamp: .xilinx.elab.timestamp
	touch .xilinx.simulate.timestamp
	$(foreach top, $(TOPS), \
		$(XSIM) \
			--gui \
			$(top)_tb_snapshot \
			| tee $(top)_vsim.log; \
	)


#----------------------------------------------------------------------------------------
# Questa Simulator (https://www.questasim.com/)
#  > $(IP_NAME)_$(unit_name)_vlib.log
#----------------------------------------------------------------------------------------
.questa.create_libraries.timestamp: display_design_information
	touch .questa.create_libraries.timestamp
	touch modelsim.ini
	$(VLIB) \
		$(IP_NAME)_$(UNIT_NAME)_work

.questa.map_libraries.timestamp: .questa.create_libraries.timestamp
	touch .questa.map_libraries.timestamp
	$(VMAP) work $(IP_NAME)_$(UNIT_NAME)_work

.questa.comp_sv.timestamp: .questa.map_libraries.timestamp
	touch .questa.comp_sv.timestamp
	$(VLOG) \
		-sv \
		-64 \
		-suppress 12110 \
		$(addprefix +incdir+,$(ALL_VERILOG_INCLUDE)) \
		+define+YEAR=$(YEAR) \
		+define+MONTH=$(MONTH) \
		+define+DAY=$(DAY) \
		+define+HOUR=$(HOUR) \
		+define+MINUTE=$(MINUTE) \
		+define+SECOND=$(SECOND) \
		$(ALL_VERILOG_HDL_FILES) \
		$(ALL_VERILOG_HVL_FILES)

.questa.simulate.timestamp: .questa.comp_sv.timestamp
	touch .questa.simulate.timestamp
	$(foreach top, $(TOPS), \
		$(VSIM) \
			-work $(IP_NAME)_$(unit_name)_work \
			-gN=$(WIDTH) \
			-c \
			-title "$(IP_NAME)_$(top_name)" \
			-do "run -all;" \
			-voptargs=+acc \
			-t ns \
			$(top_name)_tb \
			| tee $(IP_NAME)_$(top_name)_vsim.log; \
	)

#----------------------------------------------------------------------------------------
# iVerilog simulator (https://iverilog.icarus.com/)
#----------------------------------------------------------------------------------------
iverilog_compile_for_simulation: display_design_information
	iverilog \
		-g2005-sv \
		$(VERILOG_INCLUDE) \
		-s $(top_name)_tb \
		-o $(top_name)_tb \
		$(VERILOG_HVL_FILES) \
		$(VERILOG_HDL_FILES)

iverilog_command_line_simulation : iverilog_compile_for_simulation
	$(shell ./$(top_name)_tb)

#----------------------------------------------------------------------------------------
# GTKWave waveform viewer (https://gtkwave.sourceforge.io/)
#----------------------------------------------------------------------------------------
open_waveforms:
	gtkwave \
		--rcvar 'fontname_signals Monospace 15' \
		--rcvar 'fontname_waves Monospace 15' \
		--rcvar 'fill_waveform 1' \
		--rcvar 'left_justify_sigs 1' \
		--optimize \
		--cpu=8 \
		--dump="$(TOP_NAME).vcd" \
		--save="doc/debug.gtkw"
