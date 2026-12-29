# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# QMTECH XC7K325T development board (Kintex-7 XC7K325T-1FFG676C), Vivado without a project,
# as in ../zedboard_xc7z020. The images, chosen with IMAGE:
#   shell  hdl/fpga_top.sv: LEDs and buttons, no vendor IP. The first thing to load.
#   ddr3   hdl/ddr3_test_top.sv: Vivado's DDR3 controller and a test of all 256 MB.
#   probe  hdl/hp_probe_top.sv: the consoles' memory port and its latency.
#   tg16   the TurboDuo, sgx the SuperGrafx (tg16/); ps1 the PS1 (ps1/); ss the Saturn (ss/).
#          Their programs, card images and benches are made in their own folders.
# Vivado runs inside build/$(IMAGE)/, so its .Xil/, logs and journals stay out of the tree.
#
#   make bit     [IMAGE=ddr3]   # build/<image>/qmtech_xc7k325t_<image>.bit
#   make program [IMAGE=ddr3]   # load it over a JTAG cable on J1
#   make read    IMAGE=ddr3     # print the memory test's results over the same cable
#   make read    IMAGE=probe    # measure the memory port's latency (RUNS=10)
#   make load FILES="a.bin@0x01200000 ..."       # files into the DDR3 of a running image that
#   make dump ADR=0x01200000 BYTES=4096 FILE=x   # has the memory port, and out of it
#   make gpio [VALUE=0x1]                        # its 64 GPIO bits each way
#   make bit TRIAL=1 [IMAGE=...]   # a trial build for the XC7K160T with Vivado 2024.2 (below)
#   make sim_check              # every bench, no Vivado needed
#----------------------------------------------------------------------------------------
SHELL      := /bin/bash
BOARD_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
IADTM_ROOT := $(abspath $(BOARD_ROOT)/../../..)
IP_ROOT    := $(IADTM_ROOT)/iadtm_ip

# The free Vivado licence covers the XC7K325T from 2026.1 (README, "Vivado"). Its installer's
# tree may differ from the one tools.mk looks for; then give XILINX_VIVADO_HOME to make.
# TRIAL=1 builds for the XC7K160T in the same FFG676 package instead, whose pins are the same
# and which the free Vivado 2024.2 covers: it checks the constraints, the DDR3 controller and
# the timing. Its bitstream does not fit the board (another device; program.tcl refuses it).
TRIAL      ?=
XILINX_VIVADO_VERSIONS ?= $(if $(filter 1,$(TRIAL)),2024.2,2026.1)

include ../../inc/tools.mk

# tools.mk (and the iadtm_ip tools.mk it includes) define rules of their own,
# including "all: quartus_all"; build the bitstream by default instead.
.DEFAULT_GOAL := bit

VIVADO_BIN := $(XILINX_VIVADO_HOME)/bin/vivado
VIVADO     := $(VIVADO_BIN) -mode batch -nojournal -notrace
PART       := $(if $(filter 1,$(TRIAL)),xc7k160tffg676-1,xc7k325tffg676-1)
HW_SERVER  ?= localhost:3121

IMAGE      ?= shell
TOP_shell  := fpga_top
TOP_ddr3   := ddr3_test_top
TOP_probe  := hp_probe_top
TOP_tg16   := tg16_qk7_top
TOP_sgx    := tg16_qk7_top
TOP_ps1    := ps1_qk7_top
TOP_ss     := ss_qk7_top
TOP        := $(TOP_$(IMAGE))
ifeq ($(TOP),)
$(error IMAGE=$(IMAGE): use shell, ddr3, probe, tg16, sgx, ps1 or ss)
endif
BUILD_DIR  := $(BOARD_ROOT)/build/$(IMAGE)$(if $(filter 1,$(TRIAL)),_trial)
SIM_DIR    := $(BOARD_ROOT)/build/sim

SHARED_SOURCES := \
	$(IP_ROOT)/units/basic_synchronous_logic/debounce/hdl/debounce.sv \
	$(BOARD_ROOT)/hdl/qk7_clk_rst.sv
SOURCES_shell := $(SHARED_SOURCES) $(BOARD_ROOT)/hdl/fpga_top.sv
SOURCES_ddr3  := $(SHARED_SOURCES) \
	$(BOARD_ROOT)/hdl/qk7_jtag_status.sv \
	$(BOARD_ROOT)/hdl/ddr3_mem_test.sv \
	$(BOARD_ROOT)/hdl/ddr3_test_top.sv
# The consoles' memory port: what an image needs for hdl/qk7_ddr3_hp.sv
PORT_SOURCES  := $(addprefix $(BOARD_ROOT)/hdl/, qk7_async_fifo.sv qk7_sync_fifo.sv \
	qk7_hp_port.sv qk7_hp_bridge.sv qk7_jtag_mem.sv qk7_ddr3_hp.sv)
SOURCES_probe := $(SHARED_SOURCES) $(PORT_SOURCES) \
	$(BOARD_ROOT)/ss/hdl/ss_hp0_probe.sv \
	$(BOARD_ROOT)/hdl/hp_probe_top.sv
# The consoles: the modules they share, then each one's own
ZED_HDL       := $(BOARD_ROOT)/../zedboard_xc7z020/hdl
CONSOLE_SOURCES := $(BOARD_ROOT)/hdl/qk7_clk_rst.sv $(PORT_SOURCES) \
	$(addprefix $(BOARD_ROOT)/hdl/, qk7_console_clk.sv qk7_line_scaler.sv qk7_dvi_out.sv) \
	$(addprefix $(IP_ROOT)/units/display/dvi/hdl/, tmds_encoder.sv dvi_serializer.sv) \
	$(IP_ROOT)/units/peripheral/i2c/hdl/i2c_master.sv \
	$(IP_ROOT)/units/peripheral/adau1761/hdl/adau1761_out.sv \
	$(addprefix $(IP_ROOT)/units/peripheral/pmod/iCESugar_usbhost/hdl/, usbh_phy.sv usbh_xact.sv usbh_hid_host.sv) \
	$(addprefix $(ZED_HDL)/, zedboard_usb_pad.sv zedboard_volume.sv zedboard_scanlines.sv \
		zedboard_sd_loader.sv zedboard_ddr_writer.sv)
SAVE_SOURCES  := $(addprefix $(ZED_HDL)/, zedboard_sd_saver.sv zedboard_sd_save.sv)
TG16_ROOT     := $(BOARD_ROOT)/tg16
TG16_BOARD    := $(addprefix $(TG16_ROOT)/hdl/, tg16_ddr_cart.sv tg16_sd_disc.sv tg16_duo_board.sv)
TG16_CORE     := $(addprefix $(IP_ROOT)/units/cpu/huc_6280/hdl/, huc_6280_regs.sv huc_6280_inst.sv \
		huc_6280_core.sv huc_6280_mmu.sv huc_6280_timer.sv huc_6280_psg.sv huc_6280_gpio.sv huc6280.sv) \
	$(IP_ROOT)/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv \
	$(IP_ROOT)/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv \
	$(addprefix $(IP_ROOT)/units/consoles/tg16/hdl/, tg16_controller_port.sv tg16_cd_drive.sv \
		tg16_cd_adpcm.sv tg16_cd.sv tg16_vdc_render.sv tg16_vdc.sv tg16_vce.sv tg16_arcade.sv \
		tg16_vpc.sv tg16_system.sv tg16.sv)
SOURCES_tg16  := $(CONSOLE_SOURCES) $(TG16_CORE) $(TG16_BOARD) $(BOARD_ROOT)/tg16/hdl/tg16_qk7_top.sv
SOURCES_sgx   := $(SOURCES_tg16)
DEFINES_sgx   := TG16_SGX
ifeq ($(IMAGE),ps1)
include $(IP_ROOT)/units/consoles/ps1/inc/ps1_filelist.mk
# Without the on-chip RAM and BIOS (EXT_MEM = 1 leaves them out)
SOURCES_ps1   := $(CONSOLE_SOURCES) $(ALL_VERILOG_HDL_FILES) $(filter-out %/ps1_ram.sv %/ps1_bios.sv,$(PS1_HDL_FILES)) \
	$(TG16_ROOT)/hdl/tg16_sd_disc.sv $(ZED_HDL)/zedboard_sd_saver.sv \
	$(addprefix $(BOARD_ROOT)/ps1/hdl/, ps1_qk7_clk.sv ps1_qk7_save.sv ps1_qk7_card.sv ps1_qk7_top.sv)
INCLUDES_ps1  := $(ALL_VERILOG_INCLUDE)
endif
ifeq ($(IMAGE),ss)
include $(IP_ROOT)/units/consoles/ss/inc/ss_filelist.mk
# The CD block's processor
include $(IP_ROOT)/units/cpu/mips32_1/inc/mips32_1_filelist.mk
SOURCES_ss    := $(CONSOLE_SOURCES) $(SAVE_SOURCES) $(ALL_VERILOG_HDL_FILES) $(BOARD_ROOT)/hdl/qk7_axi_guard.sv \
	$(BOARD_ROOT)/hdl/qk7_axi_merge.sv \
	$(addprefix $(BOARD_ROOT)/ss/hdl/, ss_vga_doubler.sv ss_qk7_core.sv ss_qk7_card.sv ss_qk7_cdfw_pkg.sv \
		ss_qk7_cdxfer.sv ss_qk7_cdcpu.sv ss_qk7_cdbuf.sv ss_qk7_top.sv) \
	$(BOARD_ROOT)/tg16/hdl/tg16_sd_disc.sv
INCLUDES_ss   := $(ALL_VERILOG_INCLUDE)
endif
# Each file once, in its first place (the PS1's list has some twice)
uniq          = $(if $1,$(firstword $1) $(call uniq,$(filter-out $(firstword $1),$1)))
SOURCES       := $(call uniq,$(SOURCES_$(IMAGE)))
DEFINES       := $(DEFINES_$(IMAGE))
INCLUDES      := $(INCLUDES_$(IMAGE))
XDCS_shell    := $(BOARD_ROOT)/qmtech_xc7k325t.xdc
XDCS_ddr3     := $(XDCS_shell) $(BOARD_ROOT)/ddr3_test.xdc
XDCS_probe    := $(XDCS_shell) $(BOARD_ROOT)/ddr3_port.xdc $(BOARD_ROOT)/hp_probe.xdc
XDCS_console  := $(XDCS_shell) $(BOARD_ROOT)/ddr3_port.xdc $(BOARD_ROOT)/console.xdc
XDCS_tg16     := $(XDCS_console) $(BOARD_ROOT)/console_scaler.xdc $(BOARD_ROOT)/tg16/tg16_qk7.xdc
XDCS_sgx      := $(XDCS_tg16)
XDCS_ps1      := $(XDCS_console) $(BOARD_ROOT)/ps1/ps1_qk7.xdc
XDCS_ss       := $(XDCS_console) $(BOARD_ROOT)/console_scaler.xdc $(BOARD_ROOT)/ss/ss_qk7.xdc
XDCS          := $(XDCS_$(IMAGE))
MIG_PRJ_shell := -
MIG_PRJ_ddr3  := $(BOARD_ROOT)/mig/ddr3_mig.prj
MIG_PRJ_probe := $(MIG_PRJ_ddr3)
MIG_PRJ_tg16  := $(MIG_PRJ_ddr3)
MIG_PRJ_sgx   := $(MIG_PRJ_ddr3)
MIG_PRJ_ps1   := $(MIG_PRJ_ddr3)
MIG_PRJ_ss    := $(MIG_PRJ_ddr3)
MIG_PRJ       := $(MIG_PRJ_$(IMAGE))

SOURCES_TCL := $(BUILD_DIR)/sources.tcl
SYNTH_DCP   := $(BUILD_DIR)/post_synth.dcp
BIT         := $(BUILD_DIR)/qmtech_xc7k325t_$(IMAGE).bit

.PHONY: print_sources video_check tg16_check tool-check display verilog synth bit timing program read load dump gpio \
	pin_check verilator_lint verilator_smoke ddr3_check port_check jtag_check probe_check \
	console_check sim_check clean

# For the consoles' own Makefiles: what an image is made of
print_sources:
	@echo $(SOURCES)

tool-check:
	@test -x $(VIVADO_BIN) || { echo "Missing Xilinx Vivado: $(VIVADO_BIN) (set XILINX_VIVADO_HOME)" >&2; exit 1; }

display: tool-check
	@echo "VIVADO_BIN: $(VIVADO_BIN)"
	@echo "PART:       $(PART)"
	@echo "IMAGE:      $(IMAGE)"
	@echo "TOP:        $(TOP)"
	@echo "XDCS:       $(XDCS)"

#----------------------------------------------------------------------------------------
# Vivado
#----------------------------------------------------------------------------------------
$(SOURCES_TCL): $(SOURCES) $(XDCS) Makefile
	mkdir -p $(BUILD_DIR)
	{ echo 'set SOURCES {'; printf '  %s\n' $(SOURCES); echo '}'; \
	  echo 'set XDCS {'; printf '  %s\n' $(XDCS); echo '}'; \
	  echo 'set DEFINES {$(DEFINES)}'; echo 'set INCLUDES {$(INCLUDES)}'; } > $@

verilog: $(SOURCES_TCL) | tool-check
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_lint.log -source $(BOARD_ROOT)/tcl/lint.tcl \
		-tclargs $(SOURCES_TCL) $(PART) $(TOP) $(MIG_PRJ)

synth: $(SYNTH_DCP)

$(SYNTH_DCP): $(SOURCES_TCL) $(filter-out -,$(MIG_PRJ)) $(BOARD_ROOT)/tcl/synth.tcl \
		$(BOARD_ROOT)/tcl/ddr3_mig.tcl | tool-check
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_synth.log -source $(BOARD_ROOT)/tcl/synth.tcl \
		-tclargs $(SOURCES_TCL) $(PART) $(TOP) $(MIG_PRJ)

bit: $(BIT)

$(BIT): $(SYNTH_DCP) $(BOARD_ROOT)/tcl/impl.tcl
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_impl.log -source $(BOARD_ROOT)/tcl/impl.tcl \
		-tclargs $(SYNTH_DCP) $(BIT)

# Print the timing summary of the last routed design.
timing: $(BIT)
	@grep -A 12 "Design Timing Summary" $(BUILD_DIR)/post_route_timing.rpt

program: $(BIT)
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_program.log -source $(BOARD_ROOT)/tcl/program.tcl \
		-tclargs $(BIT) $(HW_SERVER)

READ_TCL_ddr3  := $(BOARD_ROOT)/tcl/ddr3_read.tcl
READ_TCL_probe := $(BOARD_ROOT)/tcl/hp_probe.tcl
RUNS           ?= 10

read: | tool-check
	@test -n "$(READ_TCL_$(IMAGE))" || { echo "make read is for IMAGE=ddr3 or probe" >&2; exit 1; }
	mkdir -p $(BUILD_DIR)
	cd $(BUILD_DIR) && $(VIVADO) -log vivado_read.log -source $(READ_TCL_$(IMAGE)) \
		-tclargs $(HW_SERVER) $(if $(filter probe,$(IMAGE)),$(RUNS))

# The DDR3 of a running image with the memory port, over JTAG (tcl/jtag_mem.tcl). Paths are
# from where make runs, without spaces.
JTAG_MEM = mkdir -p $(BUILD_DIR) && cd $(BUILD_DIR) && $(VIVADO) -log vivado_jtag_mem.log \
	-source $(BOARD_ROOT)/tcl/jtag_mem.tcl -tclargs $(HW_SERVER)

load: | tool-check
	@test -n "$(FILES)" || { echo 'give FILES="<file>@<address> ..."' >&2; exit 1; }
	$(JTAG_MEM) load $(abspath $(FILES))

dump: | tool-check
	@test -n "$(ADR)" -a -n "$(BYTES)" -a -n "$(FILE)" || { echo "give ADR, BYTES and FILE" >&2; exit 1; }
	$(JTAG_MEM) dump $(ADR) $(BYTES) $(abspath $(FILE))

gpio: | tool-check
	$(JTAG_MEM) gpio $(VALUE)

#----------------------------------------------------------------------------------------
# Checks without Vivado. The clock module falls back to its behavioural model, and
# hvl/ddr3_mig_model.sv stands for the generated controller, because XILINX_VIVADO is not
# defined here.
#----------------------------------------------------------------------------------------
VLT_FLAGS     := --timing -sv -Wno-fatal -Wno-TIMESCALEMOD
SHELL_SIM     := $(SOURCES_shell) $(BOARD_ROOT)/hvl/fpga_top_tb.sv
DDR3_SIM      := $(SOURCES_ddr3) $(BOARD_ROOT)/hvl/bscane2_model.sv \
	$(BOARD_ROOT)/hvl/ddr3_mig_model.sv $(BOARD_ROOT)/hvl/ddr3_test_tb.sv
DDR3_FAULTS   := 0 1 2 3 4 5 6 7
# The system's, not Quartus's, which brings an old libstdc++ with it
TCLSH         ?= $(firstword $(wildcard /usr/bin/tclsh) tclsh)
HVL           := $(BOARD_ROOT)/hvl
PORT_MODELS   := +define+QK7_CDC_SKEW $(addprefix $(HVL)/, qk7_cdc_skew.sv bscane2_model.sv qk7_ui_model.sv \
	qk7_axi_traffic.sv)
BRIDGE_SIM    := $(PORT_SOURCES) $(PORT_MODELS) $(HVL)/ddr3_mig_model.sv $(HVL)/qk7_hp_bridge_tb.sv
JTAG_SIM      := $(PORT_SOURCES) $(PORT_MODELS) $(HVL)/ddr3_mig_model.sv $(HVL)/jtag_mem_tb.sv
# A console's whole image: exact clocks (its lines must last whole output lines), -O3
VLT_CONSOLE    := --timescale-override 1ns/1fs -Wno-lint
CONSOLE_MODELS := $(addprefix $(HVL)/, bscane2_model.sv qk7_ui_model.sv ddr3_mig_timed_model.sv) \
	$(TG16_ROOT)/hvl/tg16_sd_card_model.sv
PROBE_SIM     := $(SOURCES_probe) $(PORT_MODELS) $(HVL)/ddr3_mig_timed_model.sv $(HVL)/hp_probe_tb.sv

# $(call vlt_build,<top>,<files and options>): build/sim/obj_<top>/V<top>
define vlt_build
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --binary $(VLT_FLAGS) -O3 -j 2 -I$(HVL) --top-module $(1) \
		--Mdir $(SIM_DIR)/obj_$(1) $(2) > $(SIM_DIR)/$(1)_build.log 2>&1 \
		|| { grep -m10 %Error $(SIM_DIR)/$(1)_build.log; exit 1; }
endef

# Every pin in the XDCs and the controller's .prj against qmtech_xc7k325t_master.xdc
pin_check:
	python3 $(BOARD_ROOT)/sw/pin_check.py $(BOARD_ROOT)

verilator_lint:
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --lint-only -Wall $(VLT_FLAGS) --top-module fpga_top_tb $(SHELL_SIM) \
		2>&1 | tee $(SIM_DIR)/fpga_top_tb_verilator_lint.log
	$(VERILATOR) --lint-only -Wall $(VLT_FLAGS) --top-module ddr3_test_tb $(DDR3_SIM) \
		2>&1 | tee $(SIM_DIR)/ddr3_test_tb_verilator_lint.log
	$(VERILATOR) --lint-only -Wall $(VLT_FLAGS) --top-module hp_probe_top \
		$(SOURCES_probe) $(HVL)/bscane2_model.sv $(HVL)/qk7_ui_model.sv \
		$(HVL)/ddr3_mig_timed_model.sv 2>&1 | tee $(SIM_DIR)/hp_probe_top_verilator_lint.log

verilator_smoke:
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --binary $(VLT_FLAGS) -j 2 --top-module fpga_top_tb \
		--Mdir $(SIM_DIR)/obj_fpga_top_tb $(SHELL_SIM) > $(SIM_DIR)/fpga_top_tb_build.log 2>&1 \
		|| { grep -m10 %Error $(SIM_DIR)/fpga_top_tb_build.log; exit 1; }
	set -o pipefail; $(SIM_DIR)/obj_fpga_top_tb/Vfpga_top_tb | tee $(SIM_DIR)/fpga_top_tb.log
	@grep -q '^PASS' $(SIM_DIR)/fpga_top_tb.log

# The memory test on good memory and on seven planted faults (hvl/ddr3_mig_model.sv)
ddr3_check:
	mkdir -p $(SIM_DIR)
	$(VERILATOR) --binary $(VLT_FLAGS) -j 2 --top-module ddr3_test_tb \
		--Mdir $(SIM_DIR)/obj_ddr3_test_tb $(DDR3_SIM) > $(SIM_DIR)/ddr3_test_tb_build.log 2>&1 \
		|| { grep -m10 %Error $(SIM_DIR)/ddr3_test_tb_build.log; exit 1; }
	@bad=0; for f in $(DDR3_FAULTS); do \
		$(SIM_DIR)/obj_ddr3_test_tb/Vddr3_test_tb +FAULT=$$f > $(SIM_DIR)/ddr3_test_tb_$$f.log 2>&1; \
		grep -E '^(PASS|FAIL|\[FAIL\])' $(SIM_DIR)/ddr3_test_tb_$$f.log; \
		grep -q '^PASS' $(SIM_DIR)/ddr3_test_tb_$$f.log || bad=1; \
	done; exit $$bad

# The memory port's bridge at the consoles' clocks and others, the controller refusing
# commands at random, a pointer's bits crossing the clocks at random times (QK7_CDC_SKEW).
# A run is one word: plusargs with commas between them.
PORT_RUNS := +ACLK_PS=17473 +ACLK_PS=29524,+UI_REFUSE=30 +ACLK_PS=17473,+UI_LAT=40,+UI_REFUSE=50 \
	+ACLK_PS=10000,+UI_LAT=16 +ACLK_PS=13468,+UI_REFUSE=20 +ACLK_PS=9950
comma := ,
port_check:
	$(call vlt_build,qk7_hp_bridge_tb,$(BRIDGE_SIM))
	@$(foreach r,$(PORT_RUNS),$(SIM_DIR)/obj_qk7_hp_bridge_tb/Vqk7_hp_bridge_tb \
		$(subst $(comma), ,$(r)) > $(SIM_DIR)/qk7_hp_bridge_tb$(r).log 2>&1 &) wait; \
	bad=0; $(foreach r,$(PORT_RUNS), \
		grep -E '^(PASS|FAIL|\[FAIL\])' $(SIM_DIR)/qk7_hp_bridge_tb$(r).log; \
		grep -q '^PASS' $(SIM_DIR)/qk7_hp_bridge_tb$(r).log || bad=1;) exit $$bad

# The Tcl scripts for the board against the RTL
jtag_check:
	$(call vlt_build,jtag_mem_tb,$(JTAG_SIM))
	set -o pipefail; $(TCLSH) $(HVL)/jtag_mem_test.tcl $(SIM_DIR)/obj_jtag_mem_tb/Vjtag_mem_tb \
		$(SIM_DIR) | tee $(SIM_DIR)/jtag_mem_test.log

# The consoles' picture: hdl/qk7_line_scaler.sv and hdl/qk7_dvi_out.sv, decoded from the wires
VIDEO_SIM := $(addprefix $(BOARD_ROOT)/hdl/, qk7_line_scaler.sv qk7_dvi_out.sv) \
	$(addprefix $(IP_ROOT)/units/display/dvi/hdl/, tmds_encoder.sv dvi_serializer.sv) $(HVL)/qk7_video_tb.sv
video_check:
	$(call vlt_build,qk7_video_tb,$(VIDEO_SIM))
	$(SIM_DIR)/obj_qk7_video_tb/Vqk7_video_tb | tee $(SIM_DIR)/qk7_video_tb.log | grep -E '^PASS|FAIL'
	@grep -q '^PASS' $(SIM_DIR)/qk7_video_tb.log

# The TurboDuo's whole image: a test HuCard from a card image, to the DVI encoders
TG16_SW  := $(TG16_ROOT)/sw
TG16_SIM := $(SIM_DIR)/tg16
tg16_check:
	mkdir -p $(TG16_SIM)
	python3 $(BOARD_ROOT)/../zedboard_xc7z020/tg16/sw/tg16_rom_image.py $(TG16_SIM)
	python3 $(TG16_SW)/tg16_cart_image.py $(TG16_SIM)/tg16_rom.bin $(TG16_SIM)/cart.bin $(TG16_SIM)/type.bin
	head -c 8192 $(TG16_SIM)/cart.bin > $(TG16_SIM)/part.bin
	python3 $(BOARD_ROOT)/../zedboard_xc7z020/sw/zedboard_sd_image.py $(TG16_SIM)/card.img TG16DUO \
		$(TG16_SIM)/part.bin@0x10000000 $(TG16_SIM)/type.bin@0x10140000
	$(call vlt_build,tg16_qk7_tb,$(VLT_CONSOLE) $(SOURCES_tg16) $(CONSOLE_MODELS) \
		$(BOARD_ROOT)/tg16/hvl/tg16_qk7_tb.sv)
	$(SIM_DIR)/obj_tg16_qk7_tb/Vtg16_qk7_tb +SD_IMAGE=$(TG16_SIM)/card.img +EXPECT=$(TG16_SIM)/part.bin \
		+BYTES=8192 +PPM=$(TG16_SIM)/frame.ppm > $(SIM_DIR)/tg16_qk7_tb.log 2>&1; \
		grep -E '^(PASS|FAIL|\[FAIL\])|lit,' $(SIM_DIR)/tg16_qk7_tb.log; grep -q '^PASS' $(SIM_DIR)/tg16_qk7_tb.log

probe_check:
	$(call vlt_build,hp_probe_tb,$(PROBE_SIM))
	@bad=0; for l in 16 24 32; do $(TCLSH) $(HVL)/hp_probe_test.tcl \
		$(SIM_DIR)/obj_hp_probe_tb/Vhp_probe_tb +UI_LAT=$$l > $(SIM_DIR)/hp_probe_test_$$l.log 2>&1 \
		|| bad=1; \
		grep -E 'FAIL|^PASS|first beat: ' $(SIM_DIR)/hp_probe_test_$$l.log; done; exit $$bad

#----------------------------------------------------------------------------------------
# The consoles' own benches for their memory modules, on the port: hvl/standin/ has modules
# with the names and ports of the consoles' models of the Zynq's memory, with the bridge and
# the timed controller model inside. Each bench runs alone, then with the other port busy,
# the controller refusing one command in five and its clock at 99 MHz (it drifts). Too slow
# for sim_check: about ten minutes.
#----------------------------------------------------------------------------------------
PS1       := $(IP_ROOT)/units/consoles/ps1
SS        := $(IP_ROOT)/units/consoles/ss
STANDIN   := $(HVL)/standin
PORT_SIM  := $(filter-out %/qk7_jtag_mem.sv %/qk7_ddr3_hp.sv,$(PORT_SOURCES)) \
	$(HVL)/qk7_ui_model.sv $(HVL)/qk7_axi_traffic.sv $(STANDIN)/qk7_port_harness.sv
CON_ps1_ddr_tb         := $(PS1)/hdl/ps1_ddr.sv $(STANDIN)/ps1_axi_mem_model.sv
CON_ps1_vram_ddr_tb    := $(PS1)/hdl/ps1_vram_ddr.sv $(STANDIN)/ps1_axi_mem_model.sv
CON_ps1_scanout_ddr_tb := $(PS1)/hdl/ps1_gpu_scanout.sv $(CON_ps1_vram_ddr_tb)
CON_ps1_gpu_wait_tb    := $(PS1)/hdl/ps1_vram.sv $(PS1)/hdl/ps1_gpu_scanout.sv $(PS1)/hdl/ps1_gpu.sv \
	$(CON_ps1_vram_ddr_tb)
CON_ss_ddr_tb          := -I$(SS)/hdl $(SS)/hdl/ss_ddr.sv $(STANDIN)/ss_axi_ddr_model.sv
CON_ss_ddr_arb_tb      := $(CON_ss_ddr_tb) $(SS)/hdl/ss_ddr_arb.sv
CON_tg16_ddr_cart_tb   := $(TG16_ROOT)/hdl/tg16_ddr_cart.sv $(STANDIN)/tg16_axi3_ddr_model.sv
CONSOLE_BENCHES ?= ps1_ddr_tb ps1_vram_ddr_tb ps1_scanout_ddr_tb ps1_gpu_wait_tb ss_ddr_tb \
	ss_ddr_arb_tb tg16_ddr_cart_tb

console_check: $(addprefix console_,$(CONSOLE_BENCHES))
console_%:
	@test -n "$(CON_$*)" || { echo "$*: not one of the consoles' benches here" >&2; exit 1; }
	$(call vlt_build,$*,$(CON_$*) $(wildcard $(PS1)/hvl/$*.sv $(SS)/hvl/$*.sv $(TG16_ROOT)/hvl/$*.sv) $(PORT_SIM))
	@for a in "" "+OTHER +UI_REFUSE=20 +UI_SLOW"; do \
		$(SIM_DIR)/obj_$*/V$* +SEED=1 $$a > $(SIM_DIR)/$*.log 2>&1; \
		if [ $$(grep -c PASS $(SIM_DIR)/$*.log) -ge 2 ] && grep -q '^PASS: memory port' $(SIM_DIR)/$*.log \
			&& ! sed 's/, 0 FAIL//' $(SIM_DIR)/$*.log | grep -q FAIL; then echo "PASS: $* $$a"; \
		else grep -m5 FAIL $(SIM_DIR)/$*.log; echo "FAIL: $* $$a"; exit 1; fi; done

sim_check: pin_check verilator_smoke ddr3_check port_check jtag_check probe_check video_check

clean:
	rm -rf $(BOARD_ROOT)/build
