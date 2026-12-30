# Author: Kyle D. Gilsdorf
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := graphics
UNIT_NAME  := sprite_engine
TOP_NAME   := sprite_engine
# No bench here uses UVM
VERILATOR_USE_UVM := 0
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
# The model is C++, whose library Questa's link has with g++ only. Other units have models in C
QUESTA_DPI_CC     := $(patsubst %gcc.exe,%g++.exe,$(QUESTA_DPI_CC))
# The RTL against the reference model: full size, small, small with a background that comes in, one
# whole scene without and one with a background, and two engines one behind the other; and the
# model's own bench
TOPS              := sprite_engine sprite_engine_small sprite_engine_bg sprite_engine_scene sprite_engine_scene_bg \
                     sprite_engine_two sprite_engine_model
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
C_INCLUDE         := $(sort $(ALL_C_INCLUDE))
C_FILES           := $(sort $(ALL_C_FILES))

#----------------------------------------------------------------------------------------
# The reference model by itself, without a simulator. Its output is in build/.
#   make model          build/sprite_engine_model
#   make model_test     its hand cases
#   make pictures       draws every scene of hvl/scenes to build/<scene>.bmp
#   make scene_check    each scene, drawn over DPI in Verilator and from its packed hex
#                       files, has the CRC that the program printed
#   make rtl_pictures   the RTL draws every scene to build/<scene>_rtl.bmp in Verilator, each dot
#                       held against the model's
#   make budget_check   the RTL takes the clocks that sprite_engine_budget.py works out, in each
#                       line of its turned and scaled scenes
#----------------------------------------------------------------------------------------
MODEL_DIR   := $(SPRITE_ENGINE_HVL_DIRECTORY)/c_model
MODEL       := build/sprite_engine_model
MODEL_FILES := $(addprefix $(MODEL_DIR)/sprite_engine_,model.cpp scene.cpp cases.cpp main.cpp)
SCENES      := $(sort $(basename $(notdir $(wildcard hvl/scenes/*.txt))))
$(MODEL): $(MODEL_FILES) $(wildcard $(MODEL_DIR)/*.h)
	mkdir -p build
	$(CXX) -std=c++14 -O2 -Wall -Wextra -pedantic -o $@ $(MODEL_FILES)
build/art/.done: scripts/sprite_engine_art.py scripts/sprite_engine_reef.py scripts/sprite_engine_deep.py \
                 scripts/sprite_engine_cabin.py scripts/sprite_engine_treasure.py scripts/sprite_engine_ruins.py
	python3 scripts/sprite_engine_art.py build/art
	touch $@
model: $(MODEL)
model_test: $(MODEL)
	./$(MODEL) test
pictures: $(MODEL) build/art/.done
	@for s in $(SCENES); do ./$(MODEL) draw hvl/scenes/$$s.txt build/$$s.bmp || exit 1; done
scene_check: $(MODEL) build/art/.done .verilator.compile.timestamp
	@for s in $(SCENES); do \
		crc=$$(./$(MODEL) draw hvl/scenes/$$s.txt build/$$s.bmp | sed 's/.*crc //'); \
		./$(MODEL) pack hvl/scenes/$$s.txt build/$$s || exit 1; \
		if ! ./$(MODEL) run build/$$s build/packed.bmp | grep -q "crc $$crc"; then \
			echo "FAIL $$s: packed, it gives another picture"; exit 1; \
		fi; \
		./obj_dir_sprite_engine_model/Vsprite_engine_model_tb \
			+SCENE=hvl/scenes/$$s.txt +CRC=$$crc > build/$$s.log; \
		if ! grep -q '^PASS' build/$$s.log; then cat build/$$s.log; exit 1; fi; \
		grep 'over DPI' build/$$s.log; \
	done; \
	echo "PASS: $(words $(SCENES)) scenes, the same over DPI and packed"
rtl_pictures: .verilator.compile.timestamp
	@mkdir -p build; for s in $(SCENES); do \
		bench=sprite_engine_scene; if grep -q '^background' hvl/scenes/$$s.txt; then bench=sprite_engine_scene_bg; fi; \
		./obj_dir_$$bench/V$${bench}_tb +SCENE=hvl/scenes/$$s.txt \
			+PICTURE=build/$${s}_rtl.bmp > build/$${s}_rtl.log; \
		cat build/$${s}_rtl.log; grep -q '^PASS' build/$${s}_rtl.log || exit 1; \
	done
budget_check: .verilator.compile.timestamp
	@mkdir -p build
	python3 scripts/sprite_engine_budget.py rtl build/budget.txt
	./obj_dir_sprite_engine/Vsprite_engine_tb +BUDGET=build/budget.txt > build/budget.log
	@cat build/budget.log; grep -q '^PASS' build/budget.log
#----------------------------------------------------------------------------------------
# A Vivado project of the engine alone, for its timing at 100 MHz: made on the first run,
# opened with the file list's sources on the next.
#   make vivado_project                              the ZedBoard's part
#   make vivado_project VIVADO_PART=xc7k325tffg676-1 the QMTECH Kintex-7 board's
#----------------------------------------------------------------------------------------
VIVADO_PART ?= xc7z020clg484-1
vivado_project:
	@test -x "$(XILINX_SYNTH_VIVADO)" || { \
		echo "[vivado_project] ERROR: Vivado not found. Set XILINX_SYNTH_VIVADO." 1>&2; \
		exit 1; \
	}
	mkdir -p build/vivado
	cd build/vivado && $(XILINX_SYNTH_VIVADO) -nojournal -nolog \
		-source $(CURDIR)/syn/sprite_engine_project.tcl -tclargs $(VIVADO_PART)

# The scene benches draw scenes that need their art
.verilator.simulate.timestamp: build/art/.done

clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp
verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp
.PHONY: clean verilator_all xilinx_all questa_all model model_test pictures scene_check rtl_pictures budget_check vivado_project
