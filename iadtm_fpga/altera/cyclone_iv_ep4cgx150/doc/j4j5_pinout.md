# QMTECH EP4CGX150 Core Board - J4/J5 Expansion Header Pinout

Extracted from QMTECH-EP4CGX150GX-CORE-BOARD-V01-20220207.pdf (schematic, page 2),
cross-checked against high-DPI renders. Net naming convention: schematic net `IO_<ball>` = FPGA ball.

**All VCCIO banks are 3.3 V** (per CoreBoard user manual: "all the FPGA banks IO power level is 3.3V").
Two HDR_32x2 connectors, 54 user-I/O pins each = **108 usable 3.3 V I/O total**.
Pins 1-4 = 3V3, 59-62 = GND, 63-64 = VIN on both.

## CONN A - low-column balls, FPGA banks 7 & 8  (board silk: J4)
| Odd pin | Ball | Bank | Even pin | Ball | Bank |
|--:|:--|:--:|--:|:--|:--:|
| 1 | 3V3 |  | 2 | 3V3 |  |
| 3 | 3V3 |  | 4 | 3V3 |  |
| 5 | C21 | 7 | 6 | B22 | 7 |
| 7 | B23 | 7 | 8 | A23 | 7 |
| 9 | B21 | 7 | 10 | A22 | 7 |
| 11 | C19 | 7 | 12 | B19 | 7 |
| 13 | A21 | 7 | 14 | A20 | 7 |
| 15 | A19 | 7 | 16 | A18 | 7 |
| 17 | C17 | 7 | 18 | B18 | 7 |
| 19 | C16 | 7 | 20 | B17 | 7 |
| 21 | A17 | 7 | 22 | A16 | 7 |
| 23 | B15 | 7 | 24 | A15 | 7 |
| 25 | C15 | 7 | 26 | C14 | 7 |
| 27 | C13 | 8 | 28 | B13 | 8 |
| 29 | C12 | 8 | 30 | C11 | 8 |
| 31 | A13 | 8 | 32 | A12 | 8 |
| 33 | B11 | 8 | 34 | A11 | 8 |
| 35 | B10 | 8 | 36 | A10 | 8 |
| 37 | C10 | 8 | 38 | B9 | 8 |
| 39 | A9 | 8 | 40 | A8 | 8 |
| 41 | A7 | 8 | 42 | A6 | 8 |
| 43 | B7 | 8 | 44 | B6 | 8 |
| 45 | B5 | 8 | 46 | A5 | 8 |
| 47 | B4 | 8 | 48 | A4 | 8 |
| 49 | C5 | 8 | 50 | C4 | 8 |
| 51 | A3 | 8 | 52 | A2 | 8 |
| 53 | B2 | 8 | 54 | B1 | 8 |
| 55 | D1 | 8 | 56 | C1 | 8 |
| 57 | E2 | 8 | 58 | E1 | 8 |
| 59 | GND |  | 60 | GND |  |
| 61 | GND |  | 62 | GND |  |
| 63 | VIN |  | 64 | VIN |  |

## CONN B - high-column balls, FPGA banks 3 & 4  (board silk: J5 / schematic U5)
| Odd pin | Ball | Bank | Even pin | Ball | Bank |
|--:|:--|:--:|--:|:--|:--:|
| 1 | 3V3 |  | 2 | 3V3 |  |
| 3 | 3V3 |  | 4 | 3V3 |  |
| 5 | AF24 | 4 | 6 | AF25 | 4 |
| 7 | AC21 | 4 | 8 | AD21 | 4 |
| 9 | AE23 | 4 | 10 | AF23 | 4 |
| 11 | AE22 | 4 | 12 | AF22 | 4 |
| 13 | AD20 | 4 | 14 | AE21 | 4 |
| 15 | AF20 | 4 | 16 | AF21 | 4 |
| 17 | AE19 | 4 | 18 | AF19 | 4 |
| 19 | AC19 | 4 | 20 | AD19 | 4 |
| 21 | AE18 | 4 | 22 | AF18 | 4 |
| 23 | AC18 | 4 | 24 | AD18 | 4 |
| 25 | AE17 | 4 | 26 | AF17 | 4 |
| 27 | AC17 | 4 | 28 | AD17 | 4 |
| 29 | AF15 | 4 | 30 | AF16 | 4 |
| 31 | AC16 | 4 | 32 | AD16 | 4 |
| 33 | AE14 | 4 | 34 | AE15 | 4 |
| 35 | AC15 | 4 | 36 | AD15 | 4 |
| 37 | AC14 | 4 | 38 | AD14 | 4 |
| 39 | AF11 | 3 | 40 | AF12 | 3 |
| 41 | AC10 | 3 | 42 | AD10 | 3 |
| 43 | AE9 | 3 | 44 | AF9 | 3 |
| 45 | AF7 | 3 | 46 | AF8 | 3 |
| 47 | AE7 | 3 | 48 | AF6 | 3 |
| 49 | AE5 | 3 | 50 | AE6 | 3 |
| 51 | AD5 | 3 | 52 | AD6 | 3 |
| 53 | AF4 | 3 | 54 | AF5 | 3 |
| 55 | AD3 | 3 | 56 | AE3 | 3 |
| 57 | AC4 | 3 | 58 | AD4 | 3 |
| 59 | GND |  | 60 | GND |  |
| 61 | GND |  | 62 | GND |  |
| 63 | VIN |  | 64 | VIN |  |
