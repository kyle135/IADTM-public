# NES RTL Signal Flow Diagrams

This document complements the inline RTL comments with diagram-first views.
Use it while reading the modules:

1. hdl/nes_fpga_top.sv
2. hdl/nes_cpu_map.sv
3. hdl/nes_ppu_regs.sv
4. hdl/nes_vga_bg_test.sv

## 1) Top-Level Integration View

```mermaid
flowchart LR
    CLK[Board clk/rst] --> TOP[nes_fpga_top]
    TOP --> CPU[mos_6502]
    CPU -->|addr,wdata,rd/wr| MAP[nes_cpu_map]
    MAP -->|rdata,nmi_n| CPU
    MAP -->|PPU register outputs| VGA[nes_vga_bg_test]
    VGA -->|vblank| MAP
    MAP --> PAD1[nes_joypad p1]
    MAP --> PAD2[nes_joypad p2]
    VGA --> VGAOUT[VGA pins]
```

## 2) CPU Address Decode Map

```mermaid
flowchart TD
    A[CPU address and cycle type] --> D{Address range}
    D -->|0000-1FFF| RAM[2KB internal RAM mirrored]
    D -->|2000-3FFF| PPUWIN[PPU register window mirrored]
    D -->|4016| JOY1[Joypad 1 serial bit]
    D -->|4017| JOY2[Joypad 2 serial bit]
    D -->|8000-FFFF| PRG[PRG ROM lookup]
    D -->|other| DEF[return 00]
```

## 3) PPU Register Semantics State Flow

```mermaid
stateDiagram-v2
    [*] --> Idle

    Idle --> ScrollFirst: write 2005 (first)
    ScrollFirst --> ScrollSecond: write 2005 (second)
    ScrollSecond --> ScrollFirst: write 2005 (next pair)

    Idle --> AddrFirst: write 2006 (first)
    AddrFirst --> AddrSecond: write 2006 (second)
    AddrSecond --> AddrFirst: write 2006 (next pair)

    Idle --> DataWrite: write 2007
    DataWrite --> Idle: pulse o_ppu_data_wr

    Idle --> StatusRead: read 2002
    StatusRead --> Idle: clear vblank + clear latches
```

## 4) PPUDATA Write Path to Background Memories

```mermaid
sequenceDiagram
    participant CPU as CPU
    participant MAP as nes_cpu_map
    participant PPU as nes_ppu_regs
    participant VGA as nes_vga_bg_test

    CPU->>MAP: write 2006 high
    MAP->>PPU: reg=6 write
    CPU->>MAP: write 2006 low
    MAP->>PPU: reg=6 write
    CPU->>MAP: write 2007 data
    MAP->>PPU: reg=7 write
    PPU->>VGA: o_ppu_addr_hi/lo + o_ppu_data_out + o_ppu_data_wr
    VGA->>VGA: decode addr region and update CHR/NT/PAL memory
```

## 5) Background Pixel Reconstruction Pipeline

```mermaid
flowchart LR
    XY[Raster x,y] --> SCALE[2x viewport map]
    SCALE --> SCROLL[add PPUSCROLL x,y]
    SCROLL --> DECOMP[coarse and fine split]
    DECOMP --> NTADDR[nametable address]
    DECOMP --> ATADDR[attribute address]
    NTADDR --> TILEID[tile id fetch]
    ATADDR --> ATTR[attribute bits fetch]
    TILEID --> CHRADDR[pattern lo/hi addresses]
    CHRADDR --> BITS[bitplane bits]
    ATTR --> PALADDR[palette index combine]
    BITS --> PALADDR
    PALADDR --> PAL[palette RAM]
    PAL --> RGB[3-bit RGB output]
```

## 6) Vblank/NMI Control Loop

```mermaid
flowchart LR
    VBLK[Renderer vblank interval] --> PPUVBL[i_ppu_vblank]
    PPUVBL --> STATUS[PPUSTATUS bit7 set]
    STATUS --> NMI{o_ppu_ctrl bit7 set?}
    NMI -->|yes| CPUINT[nmi_n asserted low]
    NMI -->|no| CPUINTIDLE[nmi_n stays high]
    CPUREAD[CPU read 2002] --> CLR[clear status bit7 and write latches]
    CLR --> NMI
```

## 7) Study Tips

1. Read diagrams 1 and 2 before opening code.
2. While reading hdl/nes_cpu_map.sv, keep diagram 2 visible.
3. While reading hdl/nes_ppu_regs.sv, keep diagram 3 visible.
4. While reading hdl/nes_vga_bg_test.sv, keep diagrams 4 and 5 visible.
5. End with diagram 6 to understand frame-timing to CPU interrupt coupling.
