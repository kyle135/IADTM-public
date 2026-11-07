# SNES on the QMTECH EP4CGX150 core board. SNES_ROM=<path> builds that LoROM image (up to 256 KB)
# in; without it, the original demo in sw/snes_demo_rom.py. Generated memory files go in syn/.
QUARTUS ?= /NAS/tools/altera/18.0/quartus/bin
VERILATOR ?= /NAS/tools/verilator/5.052/bin/verilator
IP := $(abspath ../../../../../iadtm_ip/units)
SIM_DIR ?= /tmp/snes_board_tb
HDL := $(wildcard $(IP)/consoles/snes/hdl/*.sv) $(wildcard $(IP)/cpu/ricoh_5a22/hdl/*.sv) \
       $(IP)/cpu/sony_spc700/hdl/sony_spc700.sv hdl/snes_board.sv
export CCACHE_DISABLE := 1

.PHONY: rom check lint build program clean

rom:
	python3 sw/snes_demo_rom.py syn/snes_rom.mif syn/snes_rom.hex $(SNES_ROM)

lint:
	$(VERILATOR) --lint-only -Wall -Wno-UNOPTFLAT -Wno-PINCONNECTEMPTY -Wno-MULTITOP --sv --top-module snes_board \
	    -I$(IP)/cpu/ricoh_5a22/inc $(HDL) hdl/snes_board_top.sv 2>&1 | { grep -E 'snes_board' || true; }

# The demo cartridge from reset, seen only through the board outputs.
check: rom
	$(VERILATOR) --binary --sv --timing --top-module snes_board_tb -O3 --x-assign fast -Wno-fatal -Wno-lint \
	    -Wno-TIMESCALEMOD -Wno-MULTITOP -I$(IP)/cpu/ricoh_5a22/inc --Mdir $(SIM_DIR) -o sim $(HDL) hvl/snes_board_tb.sv
	$(SIM_DIR)/sim +ROMHEX=syn/snes_rom.hex

build: rom
	cd syn && $(QUARTUS)/quartus_map snes_board_top && $(QUARTUS)/quartus_fit snes_board_top \
	    && $(QUARTUS)/quartus_asm snes_board_top && $(QUARTUS)/quartus_sta snes_board_top

program:
	$(QUARTUS)/quartus_pgm -m jtag -o "p;syn/output/snes_board_top.sof"

clean:
	rm -rf syn/db syn/incremental_db syn/output syn/snes_rom.mif syn/snes_rom.hex
