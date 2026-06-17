
Sega Master System




Compatible with the Intel 8080 instruction set but with expanded features The Copetti site.

Handles 8‑bit data and addresses up to 64 KB of memory.

CPU

Zilog Z80A running at ~3.58 MHz (3,579,545 Hz NTSC / 3,546,895 Hz PAL) wiki.retrotechcollection.com.

Compatible with the Intel 8080 instruction set but with expanded features The Copetti site.

Handles 8‑bit data and addresses up to 64 KB of memory.

Memory

8 KB work RAM for general processing.

16 KB video RAM for graphics wiki.retrotechcollection.com.

ROM cartridges (up to 4 Mbit) and optional Sega Cards (256 Kbit) for storage wiki.retrotechcollection.com.
Graphics

Video Display Processor (VDP): 315‑5124/5246 series, producing a 256×192 resolution with up to 32 colors on‑screen from a 64‑color palette wiki.retrotechcollection.com.

Graphics organization:

Background layer (tile map + tile data)

Sprites (up to 8–16 per scanline, depending on mode)

Collision detection via hardware registers cesarmiquel.github.io.

Modularity: Supports multiple graphics modes and tile-based rendering.



## Memory Map

### Introduction
This page gives a fast reference to the memory maps of Sega 8-bit consoles. See other pages for more detailed information.

###
Master System/Mark III/Game Gear

| Region        | Maps to                      |
| ------------- | ---------------------------- |
| \$0000-\$03ff | ROM (unpaged)                |
| \$0400-\$3fff | ROM mapper slot 0            |
| \$4000-\$7fff | ROM mapper slot 1            |
| \$8000-\$bfff | ROM/RAM mapper slot 2        |
| \$c000-\$dfff | System RAM                   |
| \$e000-\$fff7 | System RAM (mirror)          |
| \$fff8        | 3D glasses control           |       
| \$fff9-\$fffb | 3D glasses control (mirrors) |
| \$fffc	    | Cartridge RAM mapper control |
| \$fffd	    | Mapper slot 0 control        |
| \$fffe	    | Mapper slot 1 control        |   
| \$ffff	    | Mapper slot 2 control        |


# Registers

Registers are fast memory areas inside the CPU which are used to temporarily store data. In most cases, you must copy data from memory into a register before performing an operation on it, or use a register as an index into memory.

The Z80 has 26 accessible bytes of this kind of internal memory, whose bytes (sometimes words) all have their own names. Some internal registers also exist. The registers (with their number of bits in parentheses) are:

|  Register  | Width | Description   |
| ---------- | ----- | ------------- |
| A          | 8     | General purpose register A |
| B          | 8     | General purpose register B |
| C          | 8     | General purpose register C |
| D          | 8     | General purpose register D |
| E          | 8     | General purpose register E |
| F          | 8     | Flags register; its bits give information about the results of the operation carried out by the preceding instruction(s). It cannot be accessed directly either. |
| A'         | 8     | Alternate General Purpose register A |
| B'         | 8     | Alternate General Purpose register B |
| C'         | 8     | Alternate General Purpose register C |
| D'         | 8     | Alternate General Purpose register D |
| E'         | 8     | Alternate General Purpose register E |
| F'         | 8     | Alternate General Purpose register F |
| H          | 8     |               |
| L          | 8     |               |
| H'         | 8     |               |
| L'         | 8     |               |
| IX         | 16    |               |
| IY         | 16    |               |
| SP         | 16    | Stack pointer. The stack is a place where the values of 16-bit register pairs can be saved for later retrieval. |
| I          | 8     | Interrupt Vector              | 
| R          | 8      |Refresh register, whose value is incremented by the Z80 as it reads instructions from memory (only affecting the low seven bits). The value read from the R register can be used as a (not very) random number, or used as part of a more complex random number generator.|
| PC         | 16    | Program Counter. Always contains the address of the next instruction to be executed. It cannot be accessed directly by any of the instructions, but can be manipulated using the stack. |


A, B, C, D, E, H, and L can be directly accessed by the instructions of the CPU, and the pairs BC, DE and HL can be treated together as if they were 16-bit registers. In this case B, D and H are the more significant bytes (holding the greater powers) of these words, respectively. A and F are actually independent of each other, but they are sometimes paired.

IX and IY are 16 bits long, and they are very similar to HL in functionality. These three are often used to address the memory, i.e. to determine which byte of the memory we are referring to. IX and IY are only divisible into 8-bit parts using undocumented instructions. These instructions are actually officially defined in later versions of the CPU, and they work on every Z80, even on the older ones. The term 'undocumented' is rather traditional. IX is divided into IXH and IXL, while the two halves of IY can be referred to as IYH and IYL.

The registers denoted by apostrophes are the shadow registers. They always come in pairs. There are special instructions that exchange the values of the shadow registers with their corresponding pairs, and neither of the other instructions can access them. They are normally used for saving data, but in a different manner than that of the stack.

All the registers have some kind of special role. These roles are connected to certain instructions, and will be explained by the documentation for those instructions. Besides these special roles, most of the registers can be used for general purpose data storage. The exceptions are F, PC, R and I; SP can be used for storing data temporarily, but this usage is not recommended.

