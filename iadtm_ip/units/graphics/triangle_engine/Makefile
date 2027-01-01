# Author: Kyle D. Gilsdorf
# Triangle engine: build step 5 of 6 (../../consoles/greek/doc/GREEK_3D_PLAN.md).
#   make verilator_all, make questa_all      the engine against its model, with random pictures and with scenes
#   make model       build/triangle_engine_model
#   make model_test  its hand cases
#   make pictures    build/pictures/<scene>.gif and .png; SCENES="pill lift" for some of them
#   make geometry_test, make road_pictures   the geometry unit's model (doc/GEOMETRY_UNIT_SPEC.md): its cases, and a road
#   make rtl_pictures  the engine itself draws some of the scenes, to build/pictures/<scene>_<picture>_rtl.bmp
#   make vivado_project  a Vivado project of the engine alone, for its timing at 100 MHz
SHELL                   := /bin/bash
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME    := graphics
UNIT_NAME  := triangle_engine
TOP_NAME   := triangle_engine
# No bench here uses UVM
VERILATOR_USE_UVM := 0
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
# The model is C++, whose library Questa's link has with g++ only
QUESTA_DPI_CC     := $(patsubst %gcc.exe,%g++.exe,$(QUESTA_DPI_CC))
TOPS              := triangle_engine triangle_engine_scene
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
C_INCLUDE         := $(sort $(ALL_C_INCLUDE))
C_FILES           := $(sort $(ALL_C_FILES))

SCENES ?= pill lift corridor affine
MODEL  := build/triangle_engine_model
GEOMETRY := build/triangle_engine_geometry
$(MODEL):    MODEL_PARTS := model cases main
$(GEOMETRY): MODEL_PARTS := model geometry cutter geometry_cases geometry_main
model: $(MODEL)
$(MODEL) $(GEOMETRY): $(wildcard hvl/c_model/*.cpp hvl/c_model/*.h)
	@mkdir -p $(@D)
	$(CXX) -std=c++17 -O2 -Wall -Wextra -o $@ $(patsubst %,hvl/c_model/triangle_engine_%.cpp,$(MODEL_PARTS))
model_test: $(MODEL)
	./$(MODEL) test
geometry_test: $(GEOMETRY)
	./$(GEOMETRY) test
road_pictures: $(GEOMETRY) $(MODEL)
	python3 scripts/triangle_engine_road.py $(GEOMETRY) $(MODEL) build/pictures
pictures: $(MODEL)
	python3 scripts/triangle_engine_scenes.py $(MODEL) build/pictures $(SCENES)
# The scenes' lists, which the scene bench reads
LISTS := $(addprefix build/pictures/,$(addsuffix .lst,pill lift corridor))
$(LISTS) &: $(MODEL) scripts/triangle_engine_scenes.py
	python3 scripts/triangle_engine_scenes.py $(MODEL) build/pictures pill lift corridor
	touch $(LISTS)
ROAD := build/pictures/road.geo
$(ROAD): $(GEOMETRY) $(MODEL) scripts/triangle_engine_road.py
	python3 scripts/triangle_engine_road.py $(GEOMETRY) $(MODEL) build/pictures
	touch $(ROAD)
.verilator.simulate.timestamp .questa.simulate.timestamp: $(LISTS) $(ROAD)
rtl_pictures: .verilator.compile.timestamp $(LISTS) $(ROAD)
	./obj_dir_triangle_engine_scene/Vtriangle_engine_scene_tb +SAVE=build/pictures | tee build/rtl_pictures.log
	@grep -q '^PASS' build/rtl_pictures.log

VIVADO_PART ?= xc7z020clg484-1
vivado_project:
	@test -x "$(XILINX_SYNTH_VIVADO)" || { echo "[vivado_project] ERROR: Vivado not found. Set XILINX_SYNTH_VIVADO." 1>&2; exit 1; }
	mkdir -p build/vivado
	cd build/vivado && $(XILINX_SYNTH_VIVADO) -nojournal -nolog -source $(CURDIR)/syn/triangle_engine_project.tcl -tclargs $(VIVADO_PART)

clean:
	-rm -rf build obj_dir_* *.log *.timestamp xsim.dir *.jou *.pb *.wdb
verilator_all: .verilator.simulate.timestamp
questa_all:    .questa.simulate.timestamp
.PHONY: model model_test geometry_test road_pictures pictures rtl_pictures vivado_project clean verilator_all questa_all
