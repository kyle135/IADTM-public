PROJECT := XCK70T
PROJECT_FILE := $(PROJECT).xpr
VIVADO ?= $(firstword $(wildcard /NAS/tools/xilinx/Vivado/2023.2/bin/vivado) $(wildcard /NAS/tools/Xilinx/Vivado/2023.2/bin/vivado))
VIVADO_BATCH := $(VIVADO) -mode batch -nojournal -nolog -notrace -source build.tcl

.PHONY: all build synth pnr bit sta clean help

all: bit

build: bit

synth: $(PROJECT_FILE)
	$(VIVADO_BATCH) -tclargs synth

pnr: $(PROJECT_FILE)
	$(VIVADO_BATCH) -tclargs pnr

bit: $(PROJECT_FILE)
	$(VIVADO_BATCH) -tclargs bit

sta: $(PROJECT_FILE)
	$(VIVADO_BATCH) -tclargs sta

clean:
	rm -rf .Xil
	rm -rf $(PROJECT).cache
	rm -rf $(PROJECT).gen
	rm -rf $(PROJECT).hw
	rm -rf $(PROJECT).ip_user_files
	rm -rf $(PROJECT).runs
	rm -rf $(PROJECT).sim
	rm -f vivado.jou vivado.log vivado_pid*.str

help:
	@printf '%s\n' \
	  'Targets:' \
	  '  make synth  - run Vivado synthesis (synth_1)' \
	  '  make pnr    - run implementation through route_design (impl_1)' \
	  '  make bit    - build bitstream (impl_1 -> write_bitstream)' \
	  '  make sta    - run timing analysis on routed design (impl_1)' \
	  '  make clean  - remove Vivado-generated build artifacts' \
	  '' \
	  'Variables:' \
	  '  VIVADO=/path/to/vivado'