# Author: Kyle D. Gilsdorf
SHELL := /bin/bash

# Local HVL smoke simulation for EP4CGX150 gate-level netlist.
SIM_LIB_DIR ?= /NAS/tools/altera/18.0lite/quartus/eda/sim_lib
NETLIST     ?= ../syn/simulation/modelsim/fpga_top.vo
SDF         ?= ../syn/simulation/modelsim/fpga_top_v.sdo
TB          ?= fpga_top_tb.sv
TOP         ?= fpga_top_tb
WORK        ?= work
RUN_TIME    ?= 2 ms
VCD_FILE    ?= fpga_top.vcd

VLIB ?= vlib
VLOG ?= vlog
VSIM ?= vsim

.PHONY: help sim compile run prep_sdf clean

help:
	@echo "Targets:"
	@echo "  make compile - build ModelSim/Questa work library and compile netlist + TB"
	@echo "  make run     - run headless simulation and write $(VCD_FILE)"
	@echo "  make sim     - compile + run"
	@echo "  make clean   - remove local simulation work library"
	@echo ""
	@echo "Variables (override with VAR=value):"
	@echo "  SIM_LIB_DIR=$(SIM_LIB_DIR)"
	@echo "  NETLIST=$(NETLIST)"
	@echo "  SDF=$(SDF)"
	@echo "  TB=$(TB)"
	@echo "  TOP=$(TOP)"
	@echo "  RUN_TIME=$(RUN_TIME)"
	@echo "  VCD_FILE=$(VCD_FILE)"

compile:
	rm -rf $(WORK)
	$(VLIB) $(WORK)
	$(VLOG) \
	  $(SIM_LIB_DIR)/altera_primitives.v \
	  $(SIM_LIB_DIR)/220model.v \
	  $(SIM_LIB_DIR)/altera_mf.v \
	  $(SIM_LIB_DIR)/cycloneiv_atoms.v \
	  $(NETLIST) \
	  $(TB)

prep_sdf:
	ln -sf $(SDF) fpga_top_v.sdo

run: prep_sdf
	$(VSIM) -c $(WORK).$(TOP) -do "vcd file $(VCD_FILE); vcd add -r /$(TOP)/*; run $(RUN_TIME); vcd flush; quit -f"

sim: compile run

clean:
	rm -rf $(WORK) transcript vsim.wlf fpga_top_v.sdo fpga_top_v.sdo_typ.csd $(VCD_FILE)
