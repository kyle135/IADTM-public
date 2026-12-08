//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_apu.sv
//  Module:      snes_apu
//  Description:
//      SNES APU: the sony_spc700 core, snes_dsp, 64 KB of RAM and the S-SMP registers at
//      $00F0-$00FF. The DSP has the RAM port for the first part of each CPU cycle and the
//      CPU has it for the rest, so the two never collide.
//        $F1  control: bits 2:0 timer enables (0 to 1 clears that timer), bit 4 clears the
//             input latches of ports 0/1, bit 5 of ports 2/3, bit 7 maps the boot ROM
//        $F2/$F3  DSP address and data; address bit 7 reads a mirror and blocks writes
//        $F4-$F7  a read returns the byte the main CPU wrote, a write goes to o_apu_from
//        $FA-$FC  timer targets (0 means 256); timers 0/1 tick at 8 kHz, timer 2 at 64 kHz
//        $FD-$FF  4-bit timer counters, cleared by a read
//      Writes to $F0-$FF also reach the RAM below them; $F0, $F1 and $FA-$FC read as 0.
//      The boot ROM at $FFC0-$FFFF is original code, not Nintendo's IPL ROM, and speaks the
//      same upload protocol: it clears $00-$EF, sets ports 0/1 to $AA/$BB, waits for $CC
//      on port 0, then loads blocks at the address in ports 2/3 while port 1 is nonzero
//      (each block's first byte has index 0 on port 0; a kick of last index + 2 or more
//      ends it), and jumps to that address when port 1 is zero.
//      The CPU clock is a phase accumulator on the 21.477 MHz master clock (1.024 MHz).
//
//  Date:        2026-11-05
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_apu
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Ports to the main CPU                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]   i_apu_to,             // Bytes from the CPU {port3..port0}
    input  wire  [3:0]    i_apu_wr,             // CPU write strobe per port
    output logic [31:0]   o_apu_from,           // Bytes to the CPU {port3..port0}
    //------------------------------------------//---------------------------------------
    // Audio                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [15:0]   o_left,               // Left sample, signed
    output wire  [15:0]   o_right,              // Right sample, signed
    output wire           o_valid               // One pulse per sample (32 kHz)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [15:0] PHASE_STEP = 16'd3125;      // 3125 / 65536 x 21.477 MHz = 1.024 MHz
    localparam logic [11:0] ADR_REGS   = 12'h00F;       // $00F0-$00FF
    localparam logic [9:0]  ADR_BOOT   = 10'h3FF;       // $FFC0-$FFFF
    localparam logic [3:0]  REG_CONTROL = 4'h1;
    localparam logic [3:0]  REG_DSP_ADR = 4'h2;
    localparam logic [3:0]  REG_DSP_DAT = 4'h3;
    localparam int          BOOT_BYTES = 64;
    // Original boot code (see the unit README for the listing).
    localparam logic [7:0]  BOOT_ROM [0:BOOT_BYTES-1] = '{
        8'hCD, 8'hEF, 8'hBD, 8'hE8, 8'h00, 8'h5D, 8'hAF, 8'hC8,     // $FFC0
        8'hF0, 8'hD0, 8'hFB, 8'h8F, 8'hAA, 8'hF4, 8'h8F, 8'hBB,     // $FFC8
        8'hF5, 8'h78, 8'hCC, 8'hF4, 8'hD0, 8'hFB, 8'hBA, 8'hF6,     // $FFD0
        8'hDA, 8'h00, 8'hE4, 8'hF4, 8'hEB, 8'hF5, 8'hC4, 8'hF4,     // $FFD8
        8'hF0, 8'h19, 8'hEB, 8'hF4, 8'hD0, 8'hFC, 8'h7E, 8'hF4,     // $FFE0
        8'hD0, 8'h0D, 8'hE4, 8'hF5, 8'hCB, 8'hF4, 8'hD7, 8'h00,     // $FFE8
        8'hFC, 8'hD0, 8'hF3, 8'hAB, 8'h01, 8'h2F, 8'hEF, 8'h10,     // $FFF0
        8'hED, 8'h2F, 8'hDB, 8'h1F, 8'h10, 8'hFF, 8'hC0, 8'hFF      // $FFF8
    };

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    (* ramstyle = "M9K, no_rw_check" *) logic [7:0] r_ram [0:65535];
    logic [7:0]  r_ram_q;                       // RAM at the current address
    logic [7:0]  r_rdat;                        // CPU read data, valid long before w_ce
    logic [16:0] r_phase;                       // CPU clock phase; bit 16 is the carry
    logic [31:0] r_in;                          // Input latches of the four ports
    logic [7:0]  r_dsp_adr;                     // $F2
    logic        r_boot_en;                     // $F1 bit 7
    logic [2:0]  r_tmr_en;                      // $F1 bits 2:0
    logic [6:0]  r_tmr_div;                     // Free-running timer prescaler
    logic [7:0]  r_tmr_tgt [0:2];               // $FA-$FC
    logic [7:0]  r_tmr_stage [0:2];             // Counts up to the target
    logic [3:0]  r_tmr_cnt [0:2];               // $FD-$FF

    // Combinational signals
    logic [7:0]  c_reg_q;                       // Register read data
    logic [2:0]  c_tmr_tick;                    // Prescaler tick per timer

    // Wire / connectivity signals
    wire  [15:0] w_adr;                         // CPU address
    wire  [7:0]  w_wdat;                        // CPU write data
    wire  [7:0]  w_rdat;                        // Read data for the CPU address
    wire  [1:0]  w_tmr_sel;                     // Timer of a $FD-$FF read
    wire         w_rd;                          // CPU read cycle
    wire         w_wr;                          // CPU write cycle
    wire         w_ce;                          // One pulse per CPU cycle
    wire         w_reg_sel;                     // CPU address is $00F0-$00FF
    wire         w_boot_sel;                    // CPU address is the mapped boot ROM
    wire         w_reg_wr;                      // Register write, once per access
    wire         w_reg_rd;                      // Register read, once per access
    wire  [3:0]  w_reg;                         // Register number
    wire         w_dsp_wr;                      // DSP register write
    wire  [7:0]  w_dsp_q;                       // DSP register at r_dsp_adr
    wire         w_dsp_busy;                    // The DSP owns the RAM port
    wire  [15:0] w_dsp_ram_adr;
    wire         w_dsp_ram_wr;
    wire  [7:0]  w_dsp_ram_wdat;
    wire  [15:0] w_ram_adr;                     // RAM port

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_ce       = r_phase[16];
    assign w_reg_sel  = (w_adr[15:4] == ADR_REGS);
    assign w_boot_sel = r_boot_en && (w_adr[15:6] == ADR_BOOT);
    assign w_reg      = w_adr[3:0];
    assign w_reg_wr   = w_ce && w_wr && w_reg_sel;
    assign w_reg_rd   = w_ce && w_rd && w_reg_sel;
    assign w_tmr_sel  = w_reg[1:0] - 2'd1;
    assign w_dsp_wr   = w_reg_wr && (w_reg == REG_DSP_DAT) && !r_dsp_adr[7];
    assign w_ram_adr  = w_dsp_busy ? w_dsp_ram_adr : w_adr;
    assign w_rdat     = w_reg_sel ? c_reg_q : w_boot_sel ? BOOT_ROM[w_adr[5:0]] : r_ram_q;

    always_comb begin : REG_READ
        c_reg_q = r_ram_q;                      // $F8 and $F9 are plain memory
        case (w_reg)
            4'h0, REG_CONTROL, 4'hA, 4'hB, 4'hC: c_reg_q = 8'h00;
            REG_DSP_ADR: c_reg_q = r_dsp_adr;
            REG_DSP_DAT: c_reg_q = w_dsp_q;
            4'h4, 4'h5, 4'h6, 4'h7: c_reg_q = r_in[{w_reg[1:0], 3'b000} +: 8];
            4'hD:    c_reg_q = {4'h0, r_tmr_cnt[0]};
            4'hE:    c_reg_q = {4'h0, r_tmr_cnt[1]};
            4'hF:    c_reg_q = {4'h0, r_tmr_cnt[2]};
            default: ;
        endcase
        c_tmr_tick = {r_tmr_div[3:0] == 4'hF, r_tmr_div == 7'h7F, r_tmr_div == 7'h7F};
    end : REG_READ

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : MEMORIES
        r_ram_q <= r_ram[w_ram_adr];
        r_rdat  <= w_rdat;
        if (w_dsp_busy) begin
            if (w_dsp_ram_wr) r_ram[w_ram_adr] <= w_dsp_ram_wdat;
        end
        else if (w_ce && w_wr) begin
            r_ram[w_ram_adr] <= w_wdat;
        end
    end : MEMORIES

    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_phase    <= '0;
            r_in       <= '0;
            o_apu_from <= '0;
            r_dsp_adr  <= '0;
            r_boot_en  <= 1'b1;
            r_tmr_en   <= '0;
            r_tmr_div  <= '0;
            for (int i = 0; i < 3; i++) begin
                r_tmr_tgt[i]   <= '0;
                r_tmr_stage[i] <= '0;
                r_tmr_cnt[i]   <= '0;
            end
        end
        else begin
            r_phase <= {1'b0, r_phase[15:0]} + {1'b0, PHASE_STEP};

            // CPU writes to the ports, then the APU's clear of the same latch
            for (int i = 0; i < 4; i++)
                if (i_apu_wr[i]) r_in[8*i +: 8] <= i_apu_to[8*i +: 8];

            // Timers
            if (w_reg_rd && (w_reg >= 4'hD)) r_tmr_cnt[w_tmr_sel] <= 4'd0;
            if (w_ce) begin
                r_tmr_div <= r_tmr_div + 7'd1;
                for (int i = 0; i < 3; i++) begin
                    if (r_tmr_en[i] && c_tmr_tick[i]) begin
                        if ((r_tmr_stage[i] + 8'd1) == r_tmr_tgt[i]) begin
                            r_tmr_stage[i] <= 8'd0;
                            // A read in the same cycle returns the old count; the tick survives.
                            r_tmr_cnt[i]   <= (w_reg_rd && (w_reg >= 4'hD) && (w_tmr_sel == 2'(i)))
                                              ? 4'd1 : (r_tmr_cnt[i] + 4'd1);
                        end
                        else begin
                            r_tmr_stage[i] <= r_tmr_stage[i] + 8'd1;
                        end
                    end
                end
            end
            // Register writes
            if (w_reg_wr) begin
                case (w_reg)
                    REG_CONTROL: begin
                        r_boot_en <= w_wdat[7];
                        r_tmr_en  <= w_wdat[2:0];
                        for (int i = 0; i < 3; i++) begin
                            if (w_wdat[i] && !r_tmr_en[i]) begin
                                r_tmr_stage[i] <= 8'd0;
                                r_tmr_cnt[i]   <= 4'd0;
                            end
                        end
                        if (w_wdat[4]) r_in[15:0]  <= 16'd0;
                        if (w_wdat[5]) r_in[31:16] <= 16'd0;
                    end
                    REG_DSP_ADR: r_dsp_adr <= w_wdat;
                    4'h4, 4'h5, 4'h6, 4'h7: o_apu_from[{w_reg[1:0], 3'b000} +: 8] <= w_wdat;
                    4'hA:    r_tmr_tgt[0] <= w_wdat;
                    4'hB:    r_tmr_tgt[1] <= w_wdat;
                    4'hC:    r_tmr_tgt[2] <= w_wdat;
                    default: ;
                endcase
            end
        end
    end : REGISTERS

    //-----------------------------------------------------------------------------------
    //  Module instances
    //-----------------------------------------------------------------------------------
    snes_dsp
    u_dsp
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_ce               ( w_ce              ), // [I][1]   One phase per CPU cycle
        //-----------------------------------------//------------------------------------
        // Registers                               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_reg_adr          ( r_dsp_adr[6:0]    ), // [I][7]   Register address
        .i_reg_wr           ( w_dsp_wr          ), // [I][1]   Register write
        .i_reg_wdat         ( w_wdat            ), // [I][8]   Register write data
        .o_reg_rdat         ( w_dsp_q           ), // [O][8]   Register read data
        //-----------------------------------------//------------------------------------
        // Sound RAM                               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_busy             ( w_dsp_busy        ), // [O][1]   DSP owns the RAM port
        .o_ram_adr          ( w_dsp_ram_adr     ), // [O][16]  RAM address
        .o_ram_wr           ( w_dsp_ram_wr      ), // [O][1]   RAM write
        .o_ram_wdat         ( w_dsp_ram_wdat    ), // [O][8]   RAM write data
        .i_ram_rdat         ( r_ram_q           ), // [I][8]   RAM read data
        //-----------------------------------------//------------------------------------
        // Audio                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_left             ( o_left            ), // [O][16]  Left sample
        .o_right            ( o_right           ), // [O][16]  Right sample
        .o_valid            ( o_valid           )); // [O][1]   Sample strobe

    sony_spc700
    u_cpu
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]   Reset active-low
        .i_ce               ( w_ce              ), // [I][1]   CPU cycle enable
        //-----------------------------------------//------------------------------------
        // Memory bus                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_dat              ( r_rdat            ), // [I][8]   Read data
        .o_adr              ( w_adr             ), // [O][16]  Address
        .o_dat              ( w_wdat            ), // [O][8]   Write data
        .o_rd               ( w_rd              ), // [O][1]   Read cycle
        .o_wr               ( w_wr              )); // [O][1]   Write cycle

endmodule : snes_apu
`default_nettype wire
