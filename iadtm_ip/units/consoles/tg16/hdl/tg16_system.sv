//---------------------------------------------------------------------------------------
// File Name: tg16_system.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   TurboGrafx-16 FPGA
// Description: TurboGrafx-16 System Module
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_system
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter ROM_HEX = "../../../../iadtm_ip/units/consoles/tg16/sw/huc6280_system_smoke.hex",
    parameter bit CARTRIDGE_ENA = 1'b0,
    parameter bit EXTERNAL_CART_ENA = 1'b0,
    parameter CARTRIDGE_HEX = "",
    parameter integer TIMER_PRESCALE_CYCLES = 3072,
    // HuCard ROM in block RAM: a power of two up to 1 MB (mirrored over banks $00-$7F),
    // or 393216 (384 KB: banks $00-$3F the first 256 KB mirrored, $40-$7F the last 128 KB)
    parameter integer CART_BYTES = 1048576,
    // The TurboDuo's Super System Card and CD-ROM² unit: Super RAM (192 KB, banks $68-$7F,
    // over the HuCard), CD RAM (64 KB, $80-$87), backup RAM (2 KB at $F7, while
    // i_bram_ena), the CD interface at $FF:$1800-$1BFF (o_cd_*). The HuCard ROM is the
    // System Card's. With EXTERNAL_CART_ENA the two RAMs are on the external bus too.
    parameter bit CD_ENA = 1'b0,
    // The Arcade Card (with CD_ENA): its registers at $FF:$1A00-$1AFF and banks $40-$43
    // (tg16_arcade); its 2 MB RAM in block RAM, or with EXTERNAL_CART_ENA on the external
    // bus with o_cart_ac high and the RAM's byte address on o_cart_adr
    parameter bit AC_ENA = 1'b0,
    // The SuperGrafx: 32 KB of work RAM at banks $F8-$FB (not 8 KB mirrored)
    parameter bit SGX_ENA = 1'b0,
    localparam integer CART_A = (CART_BYTES == 393216) ? 19 : $clog2(CART_BYTES)
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_clk,               // System Clock
    input  wire        i_rst_n,              // Asynchronous Reset (Active Low)
    //--------------------------------------//-------------------------------------------
    // System Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_ready,             // CPU Ready Signal
    input  wire        i_irq1_n,            // CPU IRQ1 (Active Low)
    input  wire        i_irq2_n,            // CPU IRQ2 (Active Low)
    input  wire        i_nmi_n,             // CPU NMI (Active Low)
    //--------------------------------------//-------------------------------------------
    // System I/O Signals                   // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [7:0]  i_controller,        // Controller Port Inputs
    input  wire [7:0]  i_video_rdat,        // Video Data Bus Inputs
    output wire [7:0]  o_gpio,              // GPIO Bus Outputs
    //--------------------------------------//-------------------------------------------
    // System Memory Signals                // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [20:0] o_phy_adr,           // CPU Physical Address Bus
    output wire        o_rd_n,              // CPU Read Signal (Active Low)
    output wire        o_wr_n,              // CPU Write Signal (Active Low)
    output wire        o_video_acc,         // Video Access Signal
    output wire        o_video_vdc_sel,     // Video VDC Select Signal
    output wire        o_video_wr,          // Video Write Signal
    output wire [2:0]  o_video_adr,         // Video Address Bus
    output wire [7:0]  o_video_wdat,        // Video Write Data Bus
    output wire [1:0]  o_video_blk,         // A4:A3 (the SuperGrafx's video chip select)
    output wire        o_video_st,          // The access is an ST0/ST1/ST2
    output wire [20:0] o_cart_adr,          // External Cartridge Address Bus
    output wire        o_cart_cs_n,         // External Cartridge Chip Select (Active Low)
    output wire        o_cart_rd_n,         // External Cartridge Read (Active Low)
    output wire        o_cart_wr_n,         // External Cartridge Write (Active Low)
    output wire [7:0]  o_cart_wdat,         // External Cartridge Write Data Bus
    input  wire [7:0]  i_cart_rdat,         // External Cartridge Read Data Bus
    input  wire        i_cart_ready,        // External Cartridge Ready Signal
    output wire        o_cart_ac,           // The external cycle is the Arcade Card's RAM
    output wire        o_cart_ena,          // The CPU ends its cycle here if ready (an
                                            // external cycle: if i_cart_ready too)
    input  wire        i_hucard,            // CD_ENA: the card is a plain HuCard, not the System
                                            // Card: no Super RAM, no Arcade Card (its own banks)
    input  wire        i_cart_we,           // Internal cartridge ROM write (a loader)
    input  wire [CART_A-1:0] i_cart_wadr,   // Its ROM byte address
    input  wire [7:0]  i_cart_wdat,         // Its data
    output wire        o_cd_acc,            // CD interface access (one clock, CD_ENA)
    output wire        o_cd_wr,             // It is a write
    output wire [9:0]  o_cd_adr,            // A9:A0
    output wire [7:0]  o_cd_wdat,           // Write data
    input  wire [7:0]  i_cd_rdat,           // Read data
    input  wire        i_bram_ena,          // Backup RAM unlocked
    output wire        o_sync,              // CPU Sync Signal
    output wire        o_high_speed,        // CPU High Speed Signal
    output wire [9:0]  o_audio,             // Audio Bus
    output wire signed [15:0] o_audio_left, // PSG left, signed
    output wire signed [15:0] o_audio_right,// PSG right
    output wire [7:0]  o_debug_wram0,       // Debug Work RAM 0
    output wire [7:0]  o_debug_wram1        // Debug Work RAM 1
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    wire  [7:0] w_boot_rom_rdat;            // Boot ROM Read Data
    wire  [7:0] w_cart_rom_rdat;            // Internal Cartridge ROM Read Data
    wire  [7:0] w_cart_rdat;                // Selected Cartridge Read Data
    wire  [7:0] w_work_ram_rdat;            // Work RAM Read Data
    tri   [7:0] w_dat_bus;                 // CPU Data Bus
    wire        w_memory_clk;               // Memory Clock
    wire        w_cpu_ena;               // CPU Enable Signal
    wire        w_boot_rom_sel;             // Boot ROM Selected Signal
    wire        w_cart_sel;                 // Cartridge Selected Signal
    wire        w_work_ram_sel;             // Work RAM Selected Signal
    wire        w_vdc_sel;                  // VDC Selected Signal
    wire        w_vce_sel;                  // VCE Selected Signal
    wire        w_external_cart_cycle;       // External Cartridge Cycle Active
    wire        w_sram_sel;                 // Super RAM, banks $68-$7F (CD_ENA)
    wire        w_cdram_sel;                // CD RAM, banks $80-$87 (CD_ENA)
    wire        w_xram_sel;                 // Either
    wire        w_bram_sel;                 // Backup RAM, bank $F7 (CD_ENA)
    wire        w_cd_sel;                   // CD interface, $FF:$1800-$1BFF (CD_ENA)
    wire  [7:0] w_xram_rdat;                // Super RAM and CD RAM read data
    wire  [7:0] w_bram_rdat;                // Backup RAM read data
    wire  [17:0] w_xram_adr;                // CD RAM at 0-64 KB, Super RAM at 64-256 KB
    logic [3:0] r_cpu_phase;                // CPU Phase Register
    localparam int WRAM_A = SGX_ENA ? 15 : 13;  // Work RAM: 32 KB or 8 KB (mirrored)
    wire        w_ac_io;                    // Arcade Card registers, $FF:$1A00-$1AFF (AC_ENA)
    wire        w_ac_bank;                  // Arcade Card banks $40-$43 (AC_ENA)
    wire        w_ac_mem;                   // An Arcade Card data access: its RAM
    wire [20:0] w_ac_adr;                   // The RAM byte
    wire  [7:0] w_ac_rdat;                  // Register read data
    wire  [7:0] w_ac_mem_rdat;              // RAM read data
    wire        w_cyc_end;                  // The CPU ends a bus cycle at this clock

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_boot_rom_sel = !CARTRIDGE_ENA &&
                                 (o_phy_adr[20:13] == 8'h00);
    assign w_sram_sel  = CD_ENA && !i_hucard && (o_phy_adr[20:13] >= 8'h68) && (o_phy_adr[20:13] <= 8'h7F);
    assign w_cdram_sel = CD_ENA && (o_phy_adr[20:16] == 5'b10000);          // $80-$87
    assign w_xram_sel  = w_sram_sel || w_cdram_sel;
    assign w_bram_sel  = CD_ENA && (o_phy_adr[20:13] == 8'hF7);
    assign w_ac_io     = AC_ENA && !i_hucard && (o_phy_adr[20:8] == 13'h1FFA);          // $FF:$1A00
    assign w_ac_bank   = AC_ENA && !i_hucard && (o_phy_adr[20:15] == 6'h10);            // $40-$43
    assign w_cd_sel    = CD_ENA && (o_phy_adr[20:10] == 11'h7FE) && !w_ac_io; // $FF:$1800
    assign w_xram_adr  = w_cdram_sel ? {2'b00, o_phy_adr[15:0]} :
                                       o_phy_adr[17:0];   // Banks $68-$7F: 8-31
    assign w_cart_sel = CARTRIDGE_ENA && !o_phy_adr[20] && !w_sram_sel && !w_ac_bank; // $00-$7F
    assign w_work_ram_sel = (o_phy_adr[20:13] >= 8'hF8) &&
                                 (o_phy_adr[20:13] <= 8'hFB);
    assign w_vdc_sel = (o_phy_adr[20:10] == 11'h7F8);
    assign w_vce_sel = (o_phy_adr[20:10] == 11'h7F9);
    assign w_external_cart_cycle = CARTRIDGE_ENA && EXTERNAL_CART_ENA &&
                                   (w_cart_sel || w_xram_sel || w_ac_mem);
    assign w_cyc_end = w_cpu_ena && i_ready && (!w_external_cart_cycle || i_cart_ready) &&
                       (!o_rd_n || !o_wr_n);
    assign w_memory_clk = ~i_clk;
    assign w_cpu_ena = (r_cpu_phase == 4'd0) ||
                          (o_high_speed && ((r_cpu_phase == 4'd3) ||
                                            (r_cpu_phase == 4'd6) ||
                                            (r_cpu_phase == 4'd9)));

    assign w_dat_bus = !o_rd_n ?
                        (w_ac_mem ? (EXTERNAL_CART_ENA ? i_cart_rdat : w_ac_mem_rdat) :
                         w_ac_io ? w_ac_rdat :
                         w_boot_rom_sel ? w_boot_rom_rdat :
                         w_cart_sel ? w_cart_rdat :
                         w_work_ram_sel ? w_work_ram_rdat :
                         w_xram_sel ? (EXTERNAL_CART_ENA ? i_cart_rdat : w_xram_rdat) :
                         w_bram_sel ? ((i_bram_ena && (o_phy_adr[12:11] == 2'b00)) ? w_bram_rdat : 8'hFF) :
                         w_cd_sel ? i_cd_rdat :
                         (w_vdc_sel || w_vce_sel) ? i_video_rdat :
                         8'hFF) : 8'hZZ;
    assign w_cart_rdat = EXTERNAL_CART_ENA ? i_cart_rdat : w_cart_rom_rdat;
    assign o_video_acc = w_cpu_ena &&
                            (w_vdc_sel || w_vce_sel) &&
                            (!o_rd_n || !o_wr_n);
    assign o_video_vdc_sel = w_vdc_sel;
    assign o_video_wr = !o_wr_n;
    assign o_video_adr = o_phy_adr[2:0];
    assign o_video_wdat = w_dat_bus;
    assign o_video_blk  = o_phy_adr[4:3];
    assign o_cd_acc  = w_cpu_ena && w_cd_sel && (!o_rd_n || !o_wr_n);
    assign o_cd_wr   = !o_wr_n;
    assign o_cd_adr  = o_phy_adr[9:0];
    assign o_cd_wdat = w_dat_bus;
    assign o_cart_adr = w_ac_mem ? w_ac_adr : o_phy_adr;
    assign o_cart_ac  = w_ac_mem;
    assign o_cart_cs_n = ~w_external_cart_cycle;
    assign o_cart_rd_n = ~(w_external_cart_cycle && o_wr_n);
    assign o_cart_wr_n = ~(w_external_cart_cycle && !o_wr_n);
    assign o_cart_wdat = !o_wr_n ? w_dat_bus : 8'h00;
    assign o_cart_ena  = w_cpu_ena && i_ready;

    `ifdef VERILATOR
    assign o_debug_wram0 = u_work_ram.mem[0];
    assign o_debug_wram1 = u_work_ram.mem[1];
`else
    assign o_debug_wram0 = 8'h00;
    assign o_debug_wram1 = 8'h00;
`endif


    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n)
            r_cpu_phase <= 4'd0;
        else if (r_cpu_phase == 4'd11)
            r_cpu_phase <= 4'd0;
        else
            r_cpu_phase <= r_cpu_phase + 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Paramweters                             // Descriptions
        //-----------------------------------------//------------------------------------
        .D                    ( 8               ), // Data Width
        .N                    ( 8192            ), // Memory Depth
        .A                    ( 13              ), // Address Width
        .REGISTERED           ( 1'b1            ), // Registered Output
        .MEM_INIT_FILE        ( ROM_HEX         )) // Initialization File
    u_boot_rom                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk                ( w_memory_clk    ), // [ 1] Memory Clock
        .i_rst_n               ( 1'b1            ), // [ 1] Asynchronous Reset (Active Low)
        //-----------------------------------------//------------------------------------
        // Port A Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_wadr               ( 13'd0           ), // [13] Write Address
        .i_wena               ( 1'b0            ), // [ 1] Write Enable (Active High)
        .i_wstrb              ( 1'b0            ), // [ 1] Write Strobe (Active High)
        .i_wdat               ( 8'd0            ), // [ 8] Write Data
        //-----------------------------------------//------------------------------------
        // Port B Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_radr               ( o_phy_adr       ), // [13] Read Address
        .i_rena               ( 1'b1            ), // [ 1] Read Enable (Active High)
        .i_rstrb              ( 1'b1            ), // [ 1] Read byte enable (READ_STRB=0: unused)
        .i_einj_mask          ( 8'd0            ), // [ 8] Error injection mask (INJECT_PORT=0: unused)
        .o_rdat               ( w_boot_rom_rdat ));// [ 8] Read Data

    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                    ( 8               ), // Data Width
        .N                    ( SGX_ENA ? 32768 : 8192 ), // Memory Depth
        .A                    ( WRAM_A          ), // Address Width
        .REGISTERED           ( 1'b1            )) // Registered Output
    u_work_ram                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk                ( w_memory_clk    ), // [ 1] Memory Clock
        .i_rst_n               ( 1'b1            ), // [ 1] Asynchronous Reset (Active Low)
        //-----------------------------------------//------------------------------------
        // Port A Signals                          // Descriptions
        //-----------------------------------------//------------------------------------
        .i_wadr               ( o_phy_adr[WRAM_A-1:0] ), // Write Address
        .i_wena               (!o_wr_n &&          // [ 1] Write Enable (Active High)
                                w_work_ram_sel  ), //
        .i_wstrb              ( 1'b1            ), // [ 1] Write Strobe (Active High)
        .i_wdat               ( w_dat_bus      ), // [ 8] Write Data
        .i_radr               ( o_phy_adr[WRAM_A-1:0] ), // Read Address
        .i_rena               ( 1'b1            ), // [ 1] Read Enable (Active High)
        .i_rstrb              ( 1'b1            ), // [ 1] Read byte enable (READ_STRB=0: unused)
        .i_einj_mask          ( 8'd0            ), // [ 8] Error injection mask (INJECT_PORT=0: unused)
        .o_rdat               ( w_work_ram_rdat ));// [ 8] Read Data

    generate
        if (CD_ENA) begin : GEN_BRAM
            // 2 KB, written while unlocked (bank $F7, its first 2 KB)
            simple_dual_port_memory
            #(  .D            ( 8               ),
                .N            ( 2048            ),
                .A            ( 11              ),
                .REGISTERED   ( 1'b1            ))
            u_bram
            (   .i_clk        ( w_memory_clk    ),
                .i_rst_n      ( 1'b1            ),
                .i_wadr       ( o_phy_adr[10:0] ),
                .i_wena       ( !o_wr_n && w_bram_sel && i_bram_ena && (o_phy_adr[12:11] == 2'b00) ),
                .i_wstrb      ( 1'b1            ),
                .i_wdat       ( w_dat_bus       ),
                .i_radr       ( o_phy_adr[10:0] ),
                .i_rena       ( 1'b1            ),
                .i_rstrb      ( 1'b1            ),
                .i_einj_mask  ( 8'd0            ),
                .o_rdat       ( w_bram_rdat     ));
        end
        else begin : GEN_BRAM_UNUSED
            assign w_bram_rdat = 8'hFF;
        end

        if (CD_ENA && !EXTERNAL_CART_ENA) begin : GEN_XRAM
            // Super RAM and CD RAM in one 256 KB memory
            simple_dual_port_memory
            #(  .D            ( 8               ),
                .N            ( 262144          ),
                .A            ( 18              ),
                .REGISTERED   ( 1'b1            ))
            u_xram
            (   .i_clk        ( w_memory_clk    ),
                .i_rst_n      ( 1'b1            ),
                .i_wadr       ( w_xram_adr      ),
                .i_wena       ( !o_wr_n && w_xram_sel ),
                .i_wstrb      ( 1'b1            ),
                .i_wdat       ( w_dat_bus       ),
                .i_radr       ( w_xram_adr      ),
                .i_rena       ( 1'b1            ),
                .i_rstrb      ( 1'b1            ),
                .i_einj_mask  ( 8'd0            ),
                .o_rdat       ( w_xram_rdat     ));
        end
        else begin : GEN_XRAM_UNUSED
            assign w_xram_rdat = 8'hFF;
        end

        if (AC_ENA) begin : GEN_AC
            tg16_arcade u_arcade
            (   .i_clk        ( i_clk           ),
                .i_rst_n      ( i_rst_n         ),
                .i_io         ( w_ac_io         ),
                .i_bank       ( w_ac_bank       ),
                .i_adr        ( o_phy_adr[7:0]  ),
                .i_bank_port  ( o_phy_adr[14:13]),
                .i_wr         ( !o_wr_n         ),
                .i_wdat       ( w_dat_bus       ),
                .i_end        ( w_cyc_end       ),
                .o_rdat       ( w_ac_rdat       ),
                .o_mem        ( w_ac_mem        ),
                .o_mem_adr    ( w_ac_adr        ));

            if (!EXTERNAL_CART_ENA) begin : GEN_AC_RAM
                // 2 MB (simulation; a board puts it on the external bus)
                simple_dual_port_memory
                #(  .D            ( 8               ),
                    .N            ( 2097152         ),
                    .A            ( 21              ),
                    .REGISTERED   ( 1'b1            ))
                u_ac_ram
                (   .i_clk        ( w_memory_clk    ),
                    .i_rst_n      ( 1'b1            ),
                    .i_wadr       ( w_ac_adr        ),
                    .i_wena       ( !o_wr_n && w_ac_mem ),
                    .i_wstrb      ( 1'b1            ),
                    .i_wdat       ( w_dat_bus       ),
                    .i_radr       ( w_ac_adr        ),
                    .i_rena       ( 1'b1            ),
                    .i_rstrb      ( 1'b1            ),
                    .i_einj_mask  ( 8'd0            ),
                    .o_rdat       ( w_ac_mem_rdat   ));
            end
            else begin : GEN_AC_RAM_EXT
                assign w_ac_mem_rdat = 8'hFF;
            end
        end
        else begin : GEN_AC_UNUSED
            assign w_ac_rdat     = 8'hFF;
            assign w_ac_mem      = 1'b0;
            assign w_ac_adr      = '0;
            assign w_ac_mem_rdat = 8'hFF;
        end

        if (CARTRIDGE_ENA && !EXTERNAL_CART_ENA) begin : GEN_CART_ROM
            // The ROM byte for the CPU's bank: 384 KB as a real 3 Mbit HuCard, otherwise
            // the address mirrored to the ROM's size
            wire [CART_A-1:0] w_cart_rom_adr = (CART_BYTES == 393216) ?
                CART_A'(o_phy_adr[19] ? {2'b10, o_phy_adr[16:0]} : {1'b0, o_phy_adr[17:0]}) :
                o_phy_adr[CART_A-1:0];

            simple_dual_port_memory
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .D            ( 8               ), // Data Width
                .N            ( CART_BYTES      ), // Number of Elements in the ROM
                .A            ( CART_A          ), // Address Width
                .REGISTERED   ( 1'b1            ), // Registered, on the memory clock as the RAM
                .MEM_INIT_FILE( CARTRIDGE_HEX   )) // Initialization File
            u_cart_rom                             //------------------------------------
            (   .i_clk        ( w_memory_clk    ),
                .i_rst_n      ( 1'b1            ),
                .i_wadr       ( i_cart_wadr     ),
                .i_wena       ( i_cart_we       ),
                .i_wstrb      ( 1'b1            ),
                .i_wdat       ( i_cart_wdat     ),
                .i_radr       ( w_cart_rom_adr  ),
                .i_rena       ( 1'b1            ),
                .i_rstrb      ( 1'b1            ),
                .i_einj_mask  ( 8'd0            ),
                .o_rdat       ( w_cart_rom_rdat ));
        end
        else begin : GEN_CART_ROM_UNUSED
            assign w_cart_rom_rdat = 8'hEA;
        end
    endgenerate

    huc6280
    #(  //-----------------------------------------//-------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//-------------------------------
        .TIMER_PRESCALE_CYCLES( TIMER_PRESCALE_CYCLES )) // Timer Prescale Cycles
    u_cpu                                          //-------------------------------
    (   //-----------------------------------------//-------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//-------------------------------
        .i_clk                ( i_clk           ), // [ 1] System Clock
        .o_clk_n              (                 ), // [ 1] Inverted System Clock
        .i_rst_n               ( i_rst_n          ), // [ 1] Asynchronous Reset (Active Low)
        //-----------------------------------------//-------------------------------
        // CPU Signals                             // Size & Descriptions
        //-----------------------------------------//-------------------------------
        .o_cer_n              (                 ), // [ 1] CPU Clock Enable (Active Low)
        .o_ce7_n              (                 ), // [ 1] CPU Clock Enable (Active Low)
        .o_cek_n              (                 ), // [ 1] CPU Clock Enable (Active Low)
        .o_adr                ( o_phy_adr       ), // [21] CPU Physical Address Bus
        .t_dat                ( w_dat_bus      ), // [ 8] CPU Data Bus
        .o_rd_n               ( o_rd_n          ), // [ 1] CPU Read Signal (Active Low)
        .o_wr_n               ( o_wr_n          ), // [ 1] CPU Write Signal (Active Low)
        .i_gpi                ( i_controller    ), // [ 8] CPU General Purpose Inputs
        .o_gpo                ( o_gpio          ), // [ 8] CPU General Purpose Outputs
        .i_irq1_n             ( i_irq1_n        ), // [ 1] CPU IRQ1 (Active Low)
        .i_irq2_n             ( i_irq2_n        ), // [ 1] CPU IRQ2 (Active Low)
        .i_nmi_n              ( i_nmi_n         ), // [ 1] CPU NMI (Active Low)
        .i_eat                ( 4'hF            ), //  [ 4] CPU EAT Inputs
        .o_hsm                ( o_high_speed    ), // [ 1] CPU High Speed Mode
        .o_sync               ( o_sync          ), // [ 1] CPU Sync Signal
        .o_audio              ( o_audio         ), // [10] CPU Audio Bus
        .o_audio_left         ( o_audio_left    ), // [16] PSG left
        .o_audio_right        ( o_audio_right   ), // [16] PSG right
        .o_st                 ( o_video_st      ), // [ 1] ST0/ST1/ST2 write
        .i_rdy                ( w_cpu_ena          // [ 1] CPU Ready Signal (Active High)
                    && i_ready
                    && (!w_external_cart_cycle || i_cart_ready) ));//

endmodule : tg16_system
`default_nettype wire
