//---------------------------------------------------------------------------------------
//  File:        nes_cpu_map.sv
//  Module:      nes_cpu_map
//  Description:
//      Minimal NES CPU memory map wrapper for a 6502 core.
//      Implemented regions:
//        - 2 KB internal RAM mirrored at $0000-$1FFF
//        - PPU register window mirrored at $2000-$3FFF
//        - APU register window at $4000-$4015/$4017
//        - Joypad I/O at $4016/$4017
//        - NROM PRG ROM at $8000-$FFFF
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_cpu_map
(   //----------------------------------------------//-----------------------------------
    // Global Signals                               // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire        i_clk,                       //
    input  wire        i_rstn,                      //
    //----------------------------------------------//-----------------------------------
    // CPU Interface                                // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire [15:0] i_cpu_addr,                  //
    input  wire        i_cpu_rd_wr_n,               //
    input  wire [7:0]  i_cpu_wdata,                 //
    output logic [7:0] o_cpu_rdata,                 //
    output logic       o_cpu_ready_n,               // Active low while OAM DMA owns the bus
    //----------------------------------------------//-----------------------------------
    // Joy Pad                                      // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire [7:0]  i_joypad1_buttons,
    input  wire [7:0]  i_joypad2_buttons,
    input  wire        i_ppu_vblank,
    input  wire [7:0]  i_ppu_data_in,
    input  wire [7:0]  i_ppu_data_underlay,
    output wire        o_cpu_nmi_n,
    output wire        o_cpu_irq_n,
    //----------------------------------------------//-----------------------------------
    //
    //----------------------------------------------//-----------------------------------
    output logic [7:0] o_ppu_ctrl,
    output logic [7:0] o_ppu_mask,
    output logic [7:0] o_ppu_scroll_x,
    output logic [7:0] o_ppu_scroll_y,
    output logic [7:0] o_ppu_addr_hi,
    output logic [7:0] o_ppu_addr_lo,
    output logic [7:0] o_ppu_data_out,
    output logic       o_ppu_data_wr,
    output logic       o_ppu_oam_wr,
    output logic [7:0] o_ppu_oam_addr,
    output logic [7:0] o_ppu_oam_data,
    //----------------------------------------------//-----------------------------------
    //
    //----------------------------------------------//-----------------------------------
    output logic       o_apu_beep,
    output logic [7:0] o_apu_level
);

    // -------------------------------------------------------------------------
    // Architecture Note:
    // This module is the CPU-facing interconnect for the NES memory map.
    // The 6502 core only drives address, read/write direction, and write data.
    // Here we decode those signals and route each access to one logical region:
    //   1) $0000-$1FFF : 2KB internal RAM mirrored repeatedly
    //   2) $2000-$3FFF : PPU register window (8 registers mirrored)
    //   3) $4016/$4017 : joypad serial interfaces
    //   4) $8000-$FFFF : PRG ROM bytes (mapper-0 style in this phase)
    //
    // Think of this as a hardware equivalent of an OS memory map table.
    // -------------------------------------------------------------------------

    (* ramstyle = "M9K" *) logic [7:0] r_ram [0:2047];
    logic [7:0] r_ram_rdata;
    logic [7:0] r_open_bus;
    logic [7:0] r_prg_rdata;
    logic [10:0] r_ram_addr_q;
    logic [15:0] w_bus_addr;
    logic [7:0]  w_bus_rdata;

    logic       w_cpu_raw_wr;
    logic       w_cpu_rd;
    logic       w_cpu_wr;

    logic       w_ppu_sel;
    logic [2:0] w_ppu_reg;
    logic       w_ppu_rd;
    logic       w_ppu_wr;
    logic [7:0] w_ppu_rdata;

    logic       w_apu_rd;
    logic       w_apu_wr;
    logic [4:0] w_apu_reg;
    logic [7:0] w_apu_rdata;
    logic       w_apu_irq_n;

    logic       w_joy_strobe;
    logic       w_joy1_read_pulse;
    logic       w_joy2_read_pulse;
    logic       w_joy1_data;
    logic       w_joy2_data;

    logic       r_dma_write_held;
    logic       w_dma_start;
    logic       w_dma_active;
    logic [15:0] w_dma_source_addr;
    logic       w_dma_oam_wr;
    logic [7:0] w_dma_oam_addr;
    logic [7:0] w_dma_oam_data;
    logic       w_dmc_dma_request;
    logic [15:0] w_dmc_dma_addr;
    logic       w_dmc_dma_active;
    logic [15:0] w_dmc_dma_bus_addr;
    logic       w_dmc_dma_valid;
    logic [7:0] w_dmc_dma_data;
    logic       w_ppu_oam_wr;
    logic [7:0] w_ppu_oam_addr;
    logic [7:0] w_ppu_oam_data;

    // Read/write split from R/W# pin convention used by this 6502 core:
    //   1 -> read cycle, 0 -> write cycle.
    assign w_cpu_raw_wr = ~i_cpu_rd_wr_n;
    assign w_cpu_rd = i_cpu_rd_wr_n & ~w_dma_active & ~w_dmc_dma_active;
    assign w_cpu_wr = w_cpu_raw_wr & ~w_dma_active & ~w_dmc_dma_active;
    assign w_bus_addr = w_dma_active ? w_dma_source_addr :
                        w_dmc_dma_active ? w_dmc_dma_bus_addr : i_cpu_addr;
    assign w_dma_start = w_cpu_raw_wr && (i_cpu_addr == 16'h4014) &&
                         !r_dma_write_held && !w_dma_active && !w_dmc_dma_active;
    assign o_cpu_ready_n = ~(w_dma_active || w_dmc_dma_active);
    assign o_cpu_irq_n = w_apu_irq_n;
    assign o_ppu_oam_wr = w_dma_active ? w_dma_oam_wr : w_ppu_oam_wr;
    assign o_ppu_oam_addr = w_dma_active ? w_dma_oam_addr : w_ppu_oam_addr;
    assign o_ppu_oam_data = w_dma_active ? w_dma_oam_data : w_ppu_oam_data;

    // PPU register space selection and mirrored sub-register index extraction.
    // i_cpu_addr[2:0] maps to $2000..$2007 regardless of upper mirrored bits.
    assign w_ppu_sel = (i_cpu_addr >= 16'h2000) && (i_cpu_addr <= 16'h3FFF);
    assign w_ppu_reg = i_cpu_addr[2:0];
    assign w_ppu_rd  = w_ppu_sel & w_cpu_rd;
    assign w_ppu_wr  = w_ppu_sel & w_cpu_wr;

    assign w_apu_reg = i_cpu_addr[4:0];
    assign w_apu_rd  = w_cpu_rd & (i_cpu_addr == 16'h4015);
    assign w_apu_wr  = w_cpu_wr & (((i_cpu_addr >= 16'h4000) && (i_cpu_addr <= 16'h4013)) ||
                                   (i_cpu_addr == 16'h4015) || (i_cpu_addr == 16'h4017));

    // Joypad ports are read-driven shift interfaces.
    assign w_joy1_read_pulse = w_cpu_rd & (i_cpu_addr == 16'h4016);
    assign w_joy2_read_pulse = w_cpu_rd & (i_cpu_addr == 16'h4017);

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            w_joy_strobe <= 1'b0;
            r_dma_write_held <= 1'b0;
            r_ram_addr_q <= 11'h000;
            r_ram_rdata  <= 8'h00;
            r_open_bus   <= 8'h00;
        end else begin
            r_dma_write_held <= w_cpu_raw_wr && (i_cpu_addr == 16'h4014);

            // Use registered addresses and registered data to keep read access
            // strictly synchronous for Quartus RAM inference.
            r_ram_addr_q <= w_bus_addr[10:0];
            r_ram_rdata <= r_ram[r_ram_addr_q];

            // CPU writes to internal RAM. Using [10:0] intentionally applies
            // hardware mirroring of 2KB across $0000-$1FFF.
            if (w_cpu_wr && (i_cpu_addr <= 16'h1FFF)) begin
                r_ram[i_cpu_addr[10:0]] <= i_cpu_wdata;
            end

            if (w_cpu_wr)
                r_open_bus <= i_cpu_wdata;
            else if (w_cpu_rd)
                r_open_bus <= w_bus_rdata;

            // Joypad strobe control at $4016 bit0.
            // When software toggles this bit, nes_joypad modules handle load/shift.
            if (w_cpu_wr && (i_cpu_addr == 16'h4016)) begin
                w_joy_strobe <= i_cpu_wdata[0];
            end
        end
    end

    // Dedicated PRG ROM module keeps ROM storage and read path structurally
    // simple for Quartus block-memory inference.
    nes_prg_rom u_nes_prg_rom (
        .i_addr  (w_bus_addr[13:0]),
        .o_rdata (r_prg_rdata)
    );

    always_comb begin
        w_bus_rdata = r_open_bus;

        // Priority-ordered read mux. This deterministic order is part of the
        // software-visible contract and should be changed only intentionally.
        if (w_bus_addr <= 16'h1FFF) begin
            w_bus_rdata = r_ram_rdata;
        end else if ((w_bus_addr >= 16'h2000) && (w_bus_addr <= 16'h3FFF)) begin
            w_bus_rdata = w_ppu_rdata;
        end else if (w_bus_addr == 16'h4015) begin
            w_bus_rdata = w_apu_rdata;
        end else if (w_bus_addr == 16'h4016) begin
            w_bus_rdata = {7'b0000000, w_joy1_data};
        end else if (w_bus_addr == 16'h4017) begin
            w_bus_rdata = {7'b0000000, w_joy2_data};
        end else if (w_bus_addr >= 16'h8000) begin
            w_bus_rdata = r_prg_rdata;
        end

        o_cpu_rdata = w_bus_rdata;
    end


    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    // PPU register bank is a separate control-plane module.
    // It owns register semantics (latches, status side-effects, NMI policy),
    // while this module owns decode/routing.
    nes_ppu_regs u_nes_ppu_regs (
        .i_clk          (i_clk),
        .i_rstn         (i_rstn),
        .i_cpu_rd       (w_ppu_rd),
        .i_cpu_wr       (w_ppu_wr),
        .i_cpu_reg_addr (w_ppu_reg),
        .i_cpu_wdata    (i_cpu_wdata),
        .i_ppu_vblank       ( i_ppu_vblank),
        .i_ppu_data_in      ( i_ppu_data_in),
        .i_ppu_data_underlay( i_ppu_data_underlay),
        .o_cpu_rdata        ( w_ppu_rdata        ), // [8]
        .o_nmi_n            ( o_cpu_nmi_n        ),
        .o_ppu_ctrl         ( o_ppu_ctrl         ),
        .o_ppu_mask         ( o_ppu_mask         ),
        .o_oam_addr         ( w_ppu_oam_addr     ),
        .o_oam_data         ( w_ppu_oam_data     ),
        .o_ppu_scroll_x     ( o_ppu_scroll_x     ),
        .o_ppu_scroll_y     ( o_ppu_scroll_y     ),
        .o_ppu_addr_hi      ( o_ppu_addr_hi      ),
        .o_ppu_addr_lo      ( o_ppu_addr_lo      ),
        .o_ppu_data_out     ( o_ppu_data_out     ),
        .o_ppu_data_wr      ( o_ppu_data_wr      ), //
        .o_oam_wr           ( w_ppu_oam_wr       ));//

    nes_oam_dma u_nes_oam_dma (
        .i_clk            (i_clk),
        .i_rstn           (i_rstn),
        .i_start          (w_dma_start),
        .i_page           (i_cpu_wdata),
        .i_oam_start_addr (w_ppu_oam_addr),
        .i_source_data    (w_bus_rdata),
        .o_active         (w_dma_active),
        .o_source_addr    (w_dma_source_addr),
        .o_oam_wr         (w_dma_oam_wr),
        .o_oam_addr       (w_dma_oam_addr),
        .o_oam_data       (w_dma_oam_data)
    );

    nes_dmc_dma u_nes_dmc_dma (
        .i_clk         (i_clk),
        .i_rstn        (i_rstn),
        .i_request     (w_dmc_dma_request && !w_dma_active && !w_dma_start),
        .i_source_addr (w_dmc_dma_addr),
        .i_source_data (w_bus_rdata),
        .o_active      (w_dmc_dma_active),
        .o_bus_addr    (w_dmc_dma_bus_addr),
        .o_data_valid  (w_dmc_dma_valid),
        .o_data        (w_dmc_dma_data)
    );

    // Joypad modules implement serial button read protocol.
    nes_joypad u_nes_joypad_p1
    (   //------------------------------------------//-----------------------------------
        // Globals Signals                          // Size & Descriptions
        //------------------------------------------//-----------------------------------
        .i_clk              ( i_clk              ), // [1]
        .i_rstn             ( i_rstn             ), //
        .i_strobe           ( w_joy_strobe       ), //
        .i_read_pulse       ( w_joy1_read_pulse  ), //
        .i_buttons          ( i_joypad1_buttons  ), //
        .o_serial_data      ( w_joy1_data        ));//

    nes_joypad u_nes_joypad_p2
    (   //------------------------------------------//-----------------------------------
        // Globals Signals                          // Size & Descriptions
        //------------------------------------------//-----------------------------------
        .i_clk              ( i_clk              ), // [1]
        .i_rstn             ( i_rstn             ), // [1]
        //------------------------------------------//-----------------------------------
        // Joy Pad                                  // Size & Descriptions
        //------------------------------------------//-----------------------------------
        .i_strobe           ( w_joy_strobe       ), // [ ]
        .i_read_pulse       ( w_joy2_read_pulse  ), //
        .i_buttons          ( i_joypad2_buttons  ), //
        .o_serial_data      ( w_joy2_data        ));//

    nes_apu u_nes_apu
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Size & Descriptions
        //------------------------------------------//-----------------------------------
        .i_clk              ( i_clk              ), // [1]
        .i_rstn             ( i_rstn             ), //
        //------------------------------------------//-----------------------------------
        // CPU Interface
        //------------------------------------------//-----------------------------------
        .i_cpu_rd           ( w_apu_rd),
        .i_cpu_wr           ( w_apu_wr),
        .i_cpu_reg_addr     ( w_apu_reg),
        .i_cpu_wdata        ( i_cpu_wdata),
        .o_cpu_rdata        ( w_apu_rdata       ),
        .o_dmc_dma_request  ( w_dmc_dma_request ),
        .o_dmc_dma_addr     ( w_dmc_dma_addr    ),
        .i_dmc_dma_valid    ( w_dmc_dma_valid   ),
        .i_dmc_dma_data     ( w_dmc_dma_data    ),
        .o_irq_n            ( w_apu_irq_n       ),
        //------------------------------------------//-----------------------------------
        //------------------------------------------//-----------------------------------
        .o_audio_beep       ( o_apu_beep            ),
        .o_audio_level      ( o_apu_level           ));

endmodule
