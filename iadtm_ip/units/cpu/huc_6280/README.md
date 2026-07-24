# HuC6280

**Unit path:** `iadtm_ip/units/cpu/huc6280`

## Overview

Placeholder CPU directory for a future HuC6280-compatible core. The repository
currently contains HDL staging files and documentation notes only.


|                              |               |
| Addressing mode              | Notation      |
| ---------------------------- | ------------- |
| Implied                      | IMPLID        | 
| Immediate                    | IMM           |
| Zero page                    | ZP            |
| Zero page X-register indexed | ZP, X         |
| Zero page Y-register indexed | ZP, Y         |
| Zero page relative           | ZP, REL       |
| Zero page indirect           | (IND)         |
| Zero page indexed indirect   | (IND, X)      |
| Zero page indirect indexed   | (IND) ,Y      |
| Absolute                     | ABS           |
| Absolute X-register indexed  | ABS, X        |
| Absolute Y-register indexed  | ABS, Y        |
| Absolute indirect            | (ABS)         |
| Absolute indexed indirect    | (ABS, X)      |
| Relative                     | REL           |
| Immediate zero page          | IMM, ZP       |
| Immediate zero page indexed  |
| Immediate absolute           |
| Immediate absolute indexed   |
| Accumulator                  |

C 

## Verification

No HVL testbench directory is present yet.

## Known Issues / TODO

- Define ISA coverage goals and compatibility targets.
- Add include fragments, build targets, and verification collateral.