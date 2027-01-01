# triangle_engine

Author: Kyle D. Gilsdorf

🚧 **A draft; all six steps of its plan are done,** the last one the lift rides in [Charon](../../consoles/greek/sw/charon/README.md). Triangles of one colour, shaded, see-through or with textures right in perspective, depth and added light are there in RTL and draw dot for dot what the model does, in Questa and Verilator.
It is the 3D engine of [Greek](../../consoles/greek/README.md), where a [pill](../../consoles/greek/sw/pill/pill.c) runs on the ZedBoard, LD1 and LD2 off (reported by the author, 2026-12-31). Triangles drawn line by line
without a frame buffer, 320 x 240, behind the sprites of the [sprite engine](../sprite_engine/README.md). The
[plan](../../consoles/greek/doc/GREEK_3D_PLAN.md) has the reasons and the steps, the [specification](doc/TRIANGLE_ENGINE_SPEC.md) says how it works.

Since then it has a [geometry unit](doc/GEOMETRY_UNIT_SPEC.md) that turns and projects corners instead of the SH-2: in RTL, the same as its model bit for bit, and in Greek's bitstream. Charon's lift rides use it, and run smoothly on the ZedBoard (reported by the author, 2026-12-31).

Alone in Vivado 2024.2 for the ZedBoard's xc7z020-1 it meets 100 MHz with 0.29 ns to spare: 6,315 LUTs, 5,661 registers, 56.5 block RAMs, 17 DSPs. In Greek, with everything else, 0.326 ns are left.

| File | What it is |
| --- | --- |
| [triangle_engine.sv](hdl/triangle_engine.sv) | The engine; its blocks are beside it |
| [triangle_engine_model.cpp](hvl/c_model/triangle_engine_model.cpp) | The model: by the engine's register writes, in whole numbers, dot for dot. Textures also `affine`, bent as on a PS1. Counts clocks a line |
| [triangle_engine_main.cpp](hvl/c_model/triangle_engine_main.cpp) | Lists of triangles to pictures; the format of a list is at its top |
| [triangle_engine_tb.sv](hvl/triangle_engine_tb.sv) | Random pictures: each plane, each dot and each late line against the model, with a memory of random speed. `+SEED=`, `+PICTURES=` |
| [triangle_engine_scene_tb.sv](hvl/triangle_engine_scene_tb.sv) | Four pictures of the scenes and four of the road, at Greek's pace; `+SAVE=<directory>` writes them, `+LATENCY=<clocks>` makes the memory slower |
| [triangle_engine_scenes.py](scripts/triangle_engine_scenes.py) | Four scenes, with Greek's sprites in front |
| [triangle_engine_geometry.cpp](hvl/c_model/triangle_engine_geometry.cpp) | The geometry unit's model, in front of the engine's; [triangle_engine_cutter.cpp](hvl/c_model/triangle_engine_cutter.cpp) stands in for the program that cuts triangles |
| [triangle_engine_road.py](scripts/triangle_engine_road.py) | A road for it, as register writes |

```sh
make questa_all                 # both benches; or make verilator_all
make model_test                 # the model's hand cases
make geometry_test              # the geometry unit's cases
make road_pictures              # build/pictures/road.gif and .png, and what each picture takes: road.txt
make rtl_pictures               # what the engine itself draws: build/pictures/*_rtl.bmp
make vivado_project             # for its timing alone
make pictures                   # build/pictures/*.gif and *.png; needs g++, Python 3, NumPy and Pillow
make pictures SCENES="pill"
```

What the scenes take, as the model counts it (its dots, and 12 clocks for each triangle on a line; a line has 6,400):

| Scene | Triangles, at most | Busiest line, clocks |
| --- | ---: | ---: |
| `pill`: a pill that tumbles behind him | 356 | 850 |
| `lift`: a small glass lift on the hospital's front, one floor up, to a door; and the burning city | 610 | 3,949 |
| `corridor`: a flight through a corridor | 138 | 892 |

These are the model's figures, with textures. They leave out waiting for them; the model prints that too. What the RTL takes, waiting included, is in
[section 10](doc/TRIANGLE_ENGINE_SPEC.md#10-clocks) of the specification: at most 3,219 clocks a line in these scenes, with a memory that answers after 40.
