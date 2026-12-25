# Author: Kyle D. Gilsdorf
# SNES on the QMTECH EP4CGX150 core board. The built-in 32 KB ROM is the original demo in
# sw/snes_demo_rom.py, or SNES_ROM=<path> (a LoROM image of up to 32 KB); bigger cartridges are
# loaded into the SDRAM at run time with sw/snes_load.py. Generated memory files go in syn/.
QUARTUS ?= /NAS/tools/altera/18.0lite/quartus/bin
VERILATOR ?= /NAS/tools/verilator/5.052/bin/verilator
IP := $(abspath ../../../../../iadtm_ip/units)
SIM_DIR ?= /tmp/snes_board_tb
HDL := $(wildcard $(IP)/consoles/snes/hdl/*.sv) $(wildcard $(IP)/cpu/ricoh_5a22/hdl/*.sv) \
       $(IP)/cpu/sony_spc700/hdl/sony_spc700.sv hdl/snes_board.sv hdl/snes_cart_sdram.sv hdl/snes_uart_loader.sv
export CCACHE_DISABLE := 1

.PHONY: rom check sdram_check loader_check lint build program clean

rom:
	python3 sw/snes_demo_rom.py syn/snes_rom.mif syn/snes_rom.hex $(SNES_ROM)

lint:
	$(VERILATOR) --lint-only -Wall -Wno-UNOPTFLAT -Wno-PINCONNECTEMPTY -Wno-MULTITOP --sv --top-module snes_board \
	    -I$(IP)/cpu/ricoh_5a22/inc $(HDL) hdl/snes_board_top.sv 2>&1 | { grep -E 'snes_board' || true; }

# The SDRAM engine against the checking SDRAM model, with bus-like traffic.
sdram_check:
	$(VERILATOR) --binary --sv --timing --top-module snes_cart_sdram_tb -O3 -Wno-fatal -Wno-lint -Wno-TIMESCALEMOD \
	    --Mdir $(SIM_DIR)_sdram -o sim hdl/snes_cart_sdram.sv ../hvl/sdram_model.sv hvl/snes_cart_sdram_tb.sv
	$(SIM_DIR)_sdram/sim

# The UART loader alone, at the real 23 clocks a bit (with senders a clock off) and at 4.
loader_check:
	for c in 23 4; do \
	    $(VERILATOR) --binary --sv --timing --top-module snes_uart_loader_tb -GCPB=$$c -O2 -Wno-fatal -Wno-lint \
	        -Wno-TIMESCALEMOD --Mdir $(SIM_DIR)_loader$$c -o sim hdl/snes_uart_loader.sv hvl/snes_uart_loader_tb.sv \
	        && $(SIM_DIR)_loader$$c/sim || exit 1; \
	done

# The demo cartridge from reset, seen only through the board outputs; then a 128 KB HiROM image of
# the demo loaded over the UART (4 clocks a bit, to save time) and run from the SDRAM model.
check: rom sdram_check loader_check
	$(VERILATOR) --binary --sv --timing --top-module snes_board_tb -GCPB=4 -O3 --x-assign fast -Wno-fatal -Wno-lint \
	    -Wno-TIMESCALEMOD -Wno-MULTITOP -I$(IP)/cpu/ricoh_5a22/inc --Mdir $(SIM_DIR) -o sim $(HDL) \
	    ../hvl/sdram_model.sv hvl/snes_board_tb.sv
	python3 sw/snes_demo_rom.py --sfc $(SIM_DIR)/hirom.sfc --hirom --size 131072
	python3 sw/snes_load.py $(SIM_DIR)/hirom.sfc --out $(SIM_DIR)/hirom.bin
	$(SIM_DIR)/sim +ROMHEX=syn/snes_rom.hex +LOAD=$(SIM_DIR)/hirom.bin +PROBES=3

build: rom
	cd syn && $(QUARTUS)/quartus_map snes_board_top && $(QUARTUS)/quartus_fit snes_board_top \
	    && $(QUARTUS)/quartus_asm snes_board_top && $(QUARTUS)/quartus_sta snes_board_top

program:
	$(QUARTUS)/quartus_pgm -m jtag -o "p;syn/output/snes_board_top.sof"

clean:
	rm -rf syn/db syn/incremental_db syn/output syn/snes_rom.mif syn/snes_rom.hex
