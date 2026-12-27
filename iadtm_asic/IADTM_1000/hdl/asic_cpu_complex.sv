//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        asic_cpu_complex.sv
//  Module:      asic_cpu_complex
//  Description:
//      The IADTM_1000's four-core CPU: mips32_1x4 with the boot ROM and the address decoder
//      that mips32_1x4 leaves to its system. Physical address map:
//
//        0x0000_0000 .. 0x0FFF_FFFF  DDR2         i_* (fetches) and d_* (data)
//        0x1000_0000 .. 0x1000_FFFF  Peripherals  p_* (data only)
//        0x1100_0000 .. 0x11FF_FFFF  AXI fabric   x_* (data only): external SRAM and UART1
//        0x1FC0_0000 .. 0x1FC0_FFFF  Boot ROM     here; fetches use its port B
//        0x1FFE_0000 .. 0x1FFE_00FF  IRQ masks, IPIs and run control, inside mips32_1x4
//
//      A data access anywhere else reads 0 and completes; a fetch anywhere but the boot ROM
//      goes to i_*. Only core 0 leaves reset with rst_n: it starts the others through
//      START_PC and CORE_RUN (mips32_1x4_irq_ctrl).
//
//  Date:        2026-12-21
//---------------------------------------------------------------------------------------
`default_nettype none

module asic_cpu_complex
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // SoC clock
    input  wire         i_rst_n,                // Active-low reset, released on i_clk
    //------------------------------------------//---------------------------------------
    // Instruction AHB master (DDR2)            // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         i_HSEL,                 // Select
    output wire         i_HWRITE,               // Write enable (always 0)
    output wire [ 1:0]  i_HTRANS,               // Transfer type
    output wire [ 2:0]  i_HSIZE,                // Transfer size
    output wire [ 3:0]  i_HPROT,                // Protection
    output wire [31:0]  i_HADDR,                // Address
    output wire [31:0]  i_HWDATA,               // Write data (unused)
    input  wire [31:0]  i_HRDATA,               // Read data
    input  wire         i_HREADY,               // Transfer ready
    //------------------------------------------//---------------------------------------
    // Data AHB master (DDR2)                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         d_HSEL,                 // Select
    output wire         d_HWRITE,               // Write enable
    output wire [ 1:0]  d_HTRANS,               // Transfer type
    output wire [ 2:0]  d_HSIZE,                // Transfer size: stores can be a byte or halfword
    output wire [31:0]  d_HADDR,                // Address
    output wire [31:0]  d_HWDATA,               // Write data
    input  wire [31:0]  d_HRDATA,               // Read data
    input  wire         d_HREADY,               // Transfer ready
    //------------------------------------------//---------------------------------------
    // Peripheral AHB master                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         p_HSEL,                 // Select
    output wire         p_HWRITE,               // Write enable
    output wire [ 1:0]  p_HTRANS,               // Transfer type
    output wire [ 2:0]  p_HSIZE,                // Transfer size
    output wire [31:0]  p_HADDR,                // Address
    output wire [31:0]  p_HWDATA,               // Write data
    input  wire [31:0]  p_HRDATA,               // Read data
    input  wire         p_HREADY,               // Transfer ready
    //------------------------------------------//---------------------------------------
    // AXI fabric AHB master                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         x_HSEL,                 // Select: high only in the clock its address phase ends
    output wire         x_HWRITE,               // Write enable
    output wire [ 1:0]  x_HTRANS,               // Transfer type
    output wire [ 2:0]  x_HSIZE,                // Transfer size
    output wire [31:0]  x_HADDR,                // Address
    output wire [31:0]  x_HWDATA,               // Write data
    input  wire [31:0]  x_HRDATA,               // Read data
    input  wire         x_HREADY,               // Transfer ready
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [ 5:0]  i_hw_irq                // Peripheral lines, masked per core inside
);

    localparam logic [31:0] BOOT_BASE = 32'h1FC0_0000; // As ahb_decoder's slave 0
    localparam logic [31:0] BOOT_MASK = 32'hFFFF_0000; // 64 KB
    localparam logic [31:0] XBAR_BASE = 32'h1100_0000; // AXI fabric
    localparam logic [31:0] XBAR_MASK = 32'hFF00_0000; // 16 MB

    // Instruction bus of the four cores
    wire         w_i_HSEL;
    wire [ 1:0]  w_i_HTRANS;
    wire [31:0]  w_i_HRDATA;
    wire         w_i_HREADY;
    wire         w_iboot_sel;                   // Address phase is for the boot ROM
    reg          r_iboot_dp;                    // Data phase belongs to the boot ROM
    wire [31:0]  w_iboot_HRDATA;

    // Data bus of the four cores
    wire         w_d_HSEL, w_d_HWRITE;
    wire [ 1:0]  w_d_HTRANS;
    wire [ 2:0]  w_d_HSIZE;
    wire [ 3:0]  w_d_HPROT;
    wire [31:0]  w_d_HADDR, w_d_HWDATA, w_d_HRDATA;
    wire         w_d_HREADY;

    // Data bus behind the AXI fabric's window
    wire         w_x_stall;                     // The fabric holds the data phase
    reg          r_x_dp;                        // Data phase belongs to the fabric
    wire [31:0]  w_dec_HRDATA;                  // u_decoder's response
    wire         w_dec_HREADY;

    // Boot ROM, data side
    wire         w_boot_HSEL, w_boot_HWRITE;
    wire [ 1:0]  w_boot_HTRANS;
    wire [ 2:0]  w_boot_HSIZE;
    wire [31:0]  w_boot_HADDR, w_boot_HWDATA, w_boot_HRDATA;
    wire         w_boot_HREADY;

    //-----------------------------------------------------------------------------------
    // Four cores, their L1 caches, the bus arbiters and the interrupt and run control
    //-----------------------------------------------------------------------------------
    mips32_1x4
    #(  .CORE_RUN_RESET         ( 4'b0001                    ), // Core 0 starts the others
        .MULTIPLY_PIPE          ( 1'b1                       ), // No single-cycle multiply-accumulate path
        .ADDRESS_PIPE           ( 1'b1                       ), // Data TLB in a clock of its own
        .FAST_ADD               ( 1'b1                       ), // Adders that mapping keeps fast
        .ICACHE_HIT_PIPE        ( 1'b1                       ), // I-cache tag compare in a clock of its own
        .DCACHE_HIT_PIPE        ( 1'b1                       ), // D-cache tag compare too
        .TLB_WRITE_PIPE         ( 1'b1                       ), // and a TLB write's duplicate check
        .FP_COMPARE_PIPE        ( 1'b1                       ), // and an FP compare's exception
        .DATA_IDLE_READY        ( 1'b1                       )) // u_decoder is ready when idle
    u_mips32_1x4 (
        .clk                    ( i_clk                      ),
        .rst_n                  ( i_rst_n                    ),
        .i_HSEL                 ( w_i_HSEL                   ),
        .i_HADDR                ( i_HADDR                    ),
        .i_HWRITE               ( i_HWRITE                   ),
        .i_HSIZE                ( i_HSIZE                    ),
        .i_HTRANS               ( w_i_HTRANS                 ),
        .i_HPROT                ( i_HPROT                    ),
        .i_HWDATA               ( i_HWDATA                   ),
        .i_HRDATA               ( w_i_HRDATA                 ),
        .i_HREADY               ( w_i_HREADY                 ),
        .d_HSEL                 ( w_d_HSEL                   ),
        .d_HADDR                ( w_d_HADDR                  ),
        .d_HWRITE               ( w_d_HWRITE                 ),
        .d_HSIZE                ( w_d_HSIZE                  ),
        .d_HTRANS               ( w_d_HTRANS                 ),
        .d_HPROT                ( w_d_HPROT                  ),
        .d_HWDATA               ( w_d_HWDATA                 ),
        .d_HRDATA               ( w_d_HRDATA                 ),
        .d_HREADY               ( w_d_HREADY                 ),
        .hw_irq                 ( i_hw_irq                   ),
        .nmi                    ( '0                         ), // No NMI source
        .soft_reset             ( '0                         ), // No soft-reset source
        .dint                   ( '0                         ), // No EJTAG probe
        .dbg_tck                ( 1'b0                       ), // DEBUG_ENABLE = 0
        .dbg_tdi                ( 1'b0                       ),
        .dbg_tdo                (                            ),
        .dbg_cdr                ( 1'b0                       ),
        .dbg_sdr                ( 1'b0                       ),
        .dbg_udr                ( 1'b0                       ),
        .ej_tck                 ( 1'b0                       ), // EJTAG = 0
        .ej_tms                 ( 1'b0                       ),
        .ej_tdi                 ( 1'b0                       ),
        .ej_trst_n              ( 1'b0                       ),
        .ej_tdo                 (                            ),
        .ej_tdo_oe              (                            ),
        .ej_prrst               (                            ),
        .ej_perrst              (                            )
    );

    //-----------------------------------------------------------------------------------
    // Instruction side: the boot ROM's port B or i_*. The select is captured when HREADY
    // ends a data phase and steers the response of the next one.
    //-----------------------------------------------------------------------------------
    assign w_iboot_sel = w_i_HSEL && w_i_HTRANS[1] && ((i_HADDR & BOOT_MASK) == BOOT_BASE);
    assign i_HSEL      = w_i_HSEL && !w_iboot_sel;
    assign i_HTRANS    = w_iboot_sel ? 2'b00 : w_i_HTRANS;
    assign w_i_HRDATA  = r_iboot_dp ? w_iboot_HRDATA : i_HRDATA;
    assign w_i_HREADY  = r_iboot_dp ? 1'b1           : i_HREADY;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : IBOOT_DATA_PHASE
        if (!i_rst_n)         r_iboot_dp <= 1'b0;
        else if (w_i_HREADY)  r_iboot_dp <= w_iboot_sel;
    end

    //-----------------------------------------------------------------------------------
    // Data side: the AXI fabric's window is taken here, the rest by u_decoder. u_decoder has no
    // HREADY input, so it sees no address phase while the fabric holds the data phase.
    //-----------------------------------------------------------------------------------
    assign x_HSEL      = w_d_HSEL && w_d_HREADY && ((w_d_HADDR & XBAR_MASK) == XBAR_BASE);
    assign x_HWRITE    = w_d_HWRITE;
    assign x_HTRANS    = w_d_HTRANS;
    assign x_HSIZE     = w_d_HSIZE;
    assign x_HADDR     = w_d_HADDR;
    assign x_HWDATA    = w_d_HWDATA;
    assign w_x_stall   = r_x_dp && !x_HREADY;
    assign w_d_HRDATA  = r_x_dp ? x_HRDATA : w_dec_HRDATA;
    assign w_d_HREADY  = r_x_dp ? x_HREADY : w_dec_HREADY;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : XBAR_DATA_PHASE
        if (!i_rst_n)         r_x_dp <= 1'b0;
        else if (w_d_HREADY)  r_x_dp <= x_HSEL;
    end

    ahb_decoder u_decoder (
        .clk                    ( i_clk                      ),
        .rst_n                  ( i_rst_n                    ),
        .m_HSEL                 ( w_d_HSEL && !w_x_stall     ),
        .m_HWRITE               ( w_d_HWRITE                 ),
        .m_HTRANS               ( w_d_HTRANS                 ),
        .m_HSIZE                ( w_d_HSIZE                  ),
        .m_HPROT                ( w_d_HPROT                  ),
        .m_HADDR                ( w_d_HADDR                  ),
        .m_HWDATA               ( w_d_HWDATA                 ),
        .m_HRDATA               ( w_dec_HRDATA               ),
        .m_HREADY               ( w_dec_HREADY               ),
        .s0_HSEL                ( w_boot_HSEL                ),
        .s0_HWRITE              ( w_boot_HWRITE              ),
        .s0_HTRANS              ( w_boot_HTRANS              ),
        .s0_HSIZE               ( w_boot_HSIZE               ),
        .s0_HADDR               ( w_boot_HADDR               ),
        .s0_HWDATA              ( w_boot_HWDATA              ),
        .s0_HRDATA              ( w_boot_HRDATA              ),
        .s0_HREADY              ( w_boot_HREADY              ),
        .s1_HSEL                ( p_HSEL                     ),
        .s1_HWRITE              ( p_HWRITE                   ),
        .s1_HTRANS              ( p_HTRANS                   ),
        .s1_HSIZE               ( p_HSIZE                    ),
        .s1_HADDR               ( p_HADDR                    ),
        .s1_HWDATA              ( p_HWDATA                   ),
        .s1_HRDATA              ( p_HRDATA                   ),
        .s1_HREADY              ( p_HREADY                   ),
        .s2_HSEL                ( d_HSEL                     ),
        .s2_HWRITE              ( d_HWRITE                   ),
        .s2_HTRANS              ( d_HTRANS                   ),
        .s2_HSIZE               ( d_HSIZE                    ),
        .s2_HADDR               ( d_HADDR                    ),
        .s2_HWDATA              ( d_HWDATA                   ),
        .s2_HRDATA              ( d_HRDATA                   ),
        .s2_HREADY              ( d_HREADY                   )
    );

    //-----------------------------------------------------------------------------------
    // Boot ROM: this chip's image (sw/boot_rom.S, through hdl/boot_rom_image_pkg.sv)
    //-----------------------------------------------------------------------------------
    boot_rom_ahb u_boot_rom (
        .clk                    ( i_clk                      ),
        .rst_n                  ( i_rst_n                    ),
        .HSEL                   ( w_boot_HSEL                ),
        .HWRITE                 ( w_boot_HWRITE              ),
        .HTRANS                 ( w_boot_HTRANS              ),
        .HSIZE                  ( w_boot_HSIZE               ),
        .HADDR                  ( w_boot_HADDR               ),
        .HWDATA                 ( w_boot_HWDATA              ),
        .HRDATA                 ( w_boot_HRDATA              ),
        .HREADY                 ( w_boot_HREADY              ),
        .B_HSEL                 ( w_iboot_sel                ),
        .B_HTRANS               ( w_i_HTRANS                 ),
        .B_HADDR                ( i_HADDR                    ),
        .B_HRDATA               ( w_iboot_HRDATA             )
    );

endmodule : asic_cpu_complex
`default_nettype wire
