# Author: Kyle D. Gilsdorf
# Triangle engine: so far only the first C++ model and the scenes to judge it by. There is no hardware yet.
#   make model       build/triangle_engine_model
#   make pictures    build/pictures/<scene>.gif and .png; SCENES="pill lift" for some of them
CXX    ?= g++
SCENES ?= pill lift corridor affine
MODEL  := build/triangle_engine_model

.PHONY: model pictures clean
model: $(MODEL)
$(MODEL): hvl/c_model/triangle_engine_model.cpp
	@mkdir -p $(@D)
	$(CXX) -std=c++17 -O2 -Wall -Wextra -o $@ $<
pictures: $(MODEL)
	python3 scripts/triangle_engine_scenes.py $(MODEL) build/pictures $(SCENES)
clean:
	rm -rf build
