SHELL := /bin/bash

# Local HVL smoke simulation for EP4CGX150 gate-level netlist.
SIM_LIB_DIR ?= /NAS/tools/altera/18.0/quartus/eda/sim_lib
NETLIST     ?= ../syn/simulation/modelsim/fpga_top.vo
SDF         ?= ../syn/simulation/modelsim/fpga_top_v.sdo
TB          ?= fpga_top_tb.sv
TOP         ?= fpga_top_tb
WORK        ?= work

VLIB ?= vlib
VLOG ?= vlog
VSIM ?= vsim

.PHONY: help sim compile run prep_sdf clean

help:
	@echo "Targets:"
	@echo "  make compile - build ModelSim/Questa work library and compile netlist + TB"
	@echo "  make run     - run headless simulation for 2 ms"
	@echo "  make sim     - compile + run"
	@echo "  make clean   - remove local simulation work library"
	@echo ""
	@echo "Variables (override with VAR=value):"
	@echo "  SIM_LIB_DIR=$(SIM_LIB_DIR)"
	@echo "  NETLIST=$(NETLIST)"
	@echo "  SDF=$(SDF)"
	@echo "  TB=$(TB)"
	@echo "  TOP=$(TOP)"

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
	$(VSIM) -c $(WORK).$(TOP) -do "run 2 ms; quit -f"

sim: compile run

clean:
	rm -rf $(WORK) transcript vsim.wlf fpga_top_v.sdo fpga_top_v.sdo_typ.csd
