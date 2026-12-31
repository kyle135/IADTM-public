# triangle_engine

Author: Kyle D. Gilsdorf

🚧 **A model only; there is no hardware yet.** It is to be the 3D engine of [Greek](../../consoles/greek/README.md): triangles drawn line by line
without a frame buffer, 320 x 240, behind the sprites of the [sprite engine](../sprite_engine/README.md). The
[plan](../../consoles/greek/doc/GREEK_3D_PLAN.md) has the reasons and the steps, the [specification](doc/TRIANGLE_ENGINE_SPEC.md) (a draft) says how it is to work. This is step 1.

| File | What it is |
| --- | --- |
| [triangle_engine_model.cpp](hvl/c_model/triangle_engine_model.cpp) | Draws lists of triangles in whole numbers, with a depth buffer of one line; textures correct in perspective, or `affine`, bent as on a PS1. Counts clocks a line. The format of a list is at its top; it is the model's own, not the hardware's |
| [triangle_engine_scenes.py](scripts/triangle_engine_scenes.py) | Four scenes, with Greek's sprites in front |

```sh
make pictures                   # build/pictures/*.gif and *.png; needs g++, Python 3, NumPy and Pillow
make pictures SCENES="pill"
```

What the scenes take, as the model counts it (its dots, and 12 clocks for each triangle on a line; a line has 6,400):

| Scene | Triangles, at most | Busiest line, clocks |
| --- | ---: | ---: |
| `pill`: a pill that tumbles behind him | 356 | 850 |
| `lift`: a small glass lift on the hospital's front, one floor up, to a door; and the burning city | 609 | 3,949 |
| `corridor`: a flight through a corridor | 138 | 892 |

These are the model's figures, not a measurement of hardware. They leave out waiting for textures; the model prints that too. Nothing checks the model yet
except looking at its pictures and a comparison with its first version, which had wider numbers. Open: the author's word on the specification, and hand cases for the model.
