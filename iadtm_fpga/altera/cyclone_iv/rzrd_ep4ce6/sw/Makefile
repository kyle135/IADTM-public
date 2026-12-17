# Author: Kyle D. Gilsdorf
PYTHON ?= python3
CA65   ?= ca65
LD65   ?= ld65

# EhBASIC + platform monitor boot ROM ($C000-$FFFF). fpga_top loads the hex
# image (one byte per line, index 0 == $C000) into the boot ROM via $readmemh.
ROM_BIN := ehbasic/ehbasic_rom.bin
ROM_HEX := ehbasic/ehbasic_rom.hex
ROM_OBJ := out/iadtm_mon.o

.PHONY: all gen rom clean

all: gen

gen:
	$(PYTHON) sdram_os/monitor_generator.py --boot-rom-out ../../hdl/boot_rom_ahb.sv --out-dir ../out

rom: $(ROM_HEX)

$(ROM_BIN): ehbasic/iadtm_mon.asm ehbasic/basic_ca65.asm ehbasic/iadtm.cfg
	mkdir -p out
	$(CA65) -I ehbasic -o $(ROM_OBJ) ehbasic/iadtm_mon.asm
	$(LD65) -C ehbasic/iadtm.cfg -o $@ $(ROM_OBJ)
	test "$$(wc -c < $@)" -eq 16384

$(ROM_HEX): $(ROM_BIN)
	od -An -v -tx1 -w1 $< | tr -d ' ' > $@

clean:
	rm -f out/stage1_words.txt out/stage2_words.txt $(ROM_OBJ)
