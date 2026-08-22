PYTHON ?= python3

.PHONY: all gen clean

all: gen

gen:
	$(PYTHON) sdram_os/monitor_generator.py --boot-rom-out ../../hdl/boot_rom_ahb.sv --out-dir ../out

clean:
	rm -f out/stage1_words.txt out/stage2_words.txt
