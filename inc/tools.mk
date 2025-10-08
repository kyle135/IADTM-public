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
define uniq =
	$(eval seen :=)
	$(foreach _,$1,$(if $(filter $_,${seen}),,$(eval seen += $_)))
	${seen}
endef

#----------------------------------------------------------------------------------------
# Xilinx Tools
#----------------------------------------------------------------------------------------
export XILINX_VERSION     := 2025.1
export XILINX_HOME        := /NAS/tools/Xilinx
export XILINX_VIVADO_HOME := $(XILINX_HOME)/$(XILINX_VERSION)/Vivado
export XILINX_VIVADO_BIN  := $(XILINX_VIVADO_HOME)/bin
export PATH               := $(PATH):$(XILINX_VIVADO_BIN)

export XVLOG              := $(XILINX_VIVADO_BIN)/xvlog

#----------------------------------------------------------------------------------------
# Source Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HDL_INCLUDE +=
ALL_VERILOG_HDL_FILES   +=
ALL_VERILOG_HVL_FILES   +=

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
clean_global : clean

display_tools : clean_global
	@echo "[iVerilog]          $(shell which iverilog)"
	@echo "[GTKWave]           $(shell which gtkwave)"  
	@echo "[Vivado]            $(shell which vivado)"
	@echo "[Vitis]             $(shell which vitis)"
	

display_directories: display_tools
	@echo "[XILINX_IP_DIRECTORY] $(XILINX_IP_DIRECTORY)"
	@echo "[IADTM_IP_DIRECTORY]  $(IADTM_IP_DIRECTORY)"
	@echo "[IADTM_VIP_DIRECTORY] $(IADTM_VIP_DIRECTORY)"

display_files: display_directories
	@echo "[VERILOG_INCLUDE]   $(VERILOG_INCLUDE)"
	@echo "[VERILOG_HDL_FILES] $(VERILOG_HDL_FILES)"
	@echo "[VERILOG_HVL_FILES] $(VERILOG_HVL_FILES)"

display_design_information: display_files
	@echo "[FPGA_DIRECTORY]    $(FPGA_DIRECTORY)"
	@echo "[fpga_name]         $(fpga_name)"
	@echo "[top_name]          $(top_name)"


.PHONY : elaborate
elaborate : .elab.timestamp

.PHONY : compile
compile : .comp_sv.timestamp

.comp_sv.timestamp: display_design_information
	touch .comp_sv.timestamp
	$(XVLOG) \
		-log xvlog_$(top_name)_tb.log \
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
		-L axi_infrastructure_v1_1_0 \
		-L axi_vip_v1_1_21 \
		$(addprefix -i ,$(VERILOG_INCLUDE)) \
		$(XILINX_VIVADO_HOME)/ids_lite/ISE/verilog/src/glbl.v \
		$(VERILOG_HDL_FILES) \
		$(VERILOG_HVL_FILES)

.elab.timestamp: .comp_sv.timestamp
	touch .elab.timestamp
	xelab \
		-mt 4 \
		-log xelab_$(top_name)_tb.log \
		-timescale "1ns/1ps" \
		-O0 \
		-debug all \
		-L xil_defaultlib \
		-L uvm \
		-L xilinx_vip \
		-L unisims_ver \
		-L unimacro_ver \
		-L secureip \
		-L xpm \
		-L axi_infrastructure_v1_1_0 \
		-L axi_vip_v1_1_21 \
		-snapshot tb_snapshot \
		-top $(top_name)_tb glbl
		
.simulate.timestamp: .elab.timestamp
	touch .simulate.timestamp
	xsim \
		tb_snapshot \
		-R \
		-log xvsim$(top_name)_tb.log

.gui_simulate.timestamp: .elab.timestamp
	touch .simulate.timestamp
	xsim \
		--gui \
		tb_snapshot \
		-log xvsim$(top_name)_tb.log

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

open_waveforms:
	gtkwave \
		--rcvar 'fontname_signals Monospace 15' \
		--rcvar 'fontname_waves Monospace 15' \
		--rcvar 'fill_waveform 1' \
		--rcvar 'left_justify_sigs 1' \
		--optimize \
		--cpu=8 \
		--dump="$(top_name).vcd" \
		--save="doc/debug.gtkw"
