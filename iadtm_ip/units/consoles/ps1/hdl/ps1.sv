//---------------------------------------------------------------------------------------
// File Name: ps1.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 Top-Level Wrapper
// Description: This module represents the top-level hardware description of the 
// PlayStation 1 (PS1) console.
//
//
//
// ┌──────────┬─────────────────────────────────────────────────────────────┐
// │ CPU      │ MIPS R3000A-compatible (LSI CoreWare CW33300) @ 33.8688 MHz │
// │ GPU      │ Custom 2D/3D rasterizer, 1 MB VRAM                          │
// │ SPU      │ 24-channel ADPCM, 512 KB sound RAM                          │
// │ Main RAM │ 2 MB                                                        │
// │ BIOS     │ 512 KB mask ROM                                             │
// │ CD-ROM   │ Sony custom controller, ~2x (300 KB/s)                      │
// │ I/O      │ 2x controller/memory-card ports, serial I/O                 │
// └──────────┴─────────────────────────────────────────────────────────────┘
//
//
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1
(   //-------------------------
    //
    //-----------------------------------
    input  wire     i_clk,
    input  wire     i_rst_n,



);



//    A2  ●────────●─┤ ■ ■ ├─●────────●  A3
//    D3  ●────────●─┤ ■ ■ ├─●─────  C4
//    C3  ●────────●─┤ ■ ■ ├─●────────●  D4
//                   └─────┘
// // ─ │┌ ┐└ ┘├ ┤ ┬ ┴ ┼



    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    // CPU: The PS1 is powered by a MIPS R3000A-compatible 32-bit RISC CPU, running at 
    // 33.8688 MHz. This CPU was manufactured by LSI Logic Corp. and included a 5 KB L1 cache 
    // 
.

endmodule : ps1
`default_nettype wire
