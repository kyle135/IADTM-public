//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_sdram.sv
//  Module:      sgi_sdram
//  Description:
//      The 4D/70's RAM in the core board's 16-bit SDRAM, on sdram_256m16_controller with
//      four-beat bursts. ip4_mem's words are 32 data bits and four "bad parity" flags, one a
//      byte. Each word takes four halfwords, so RAM takes twice its size:
//
//        halfword 0   data 31:16        halfword 1   flags of those two bytes (bits 8, 0)
//        halfword 2   data 15:0         halfword 3   flags of those two bytes
//
//      The controller has one pair of byte strobes for a whole burst, and in this order each
//      half of a burst wants the same pair. A word is one burst; a write inside one half is a
//      two-beat burst; a write to parts of both halves (SWL, SWR) is two of them.
//
//      A write is acknowledged when it is taken and finishes behind the CPU's back; the next
//      access waits for it, so nothing is seen out of order. A read is acknowledged with its
//      last beat. Accesses wait for the controller's 200 us power-up.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module sgi_sdram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int CLK_HZ    = 25_000_000,       // i_clk's frequency, whole MHz
    parameter int RAM_BYTES = 8 << 20,          // RAM size, a power of two up to 16 MB
    parameter int MA        = $clog2(RAM_BYTES) // RAM byte address width
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Reset, active low, synchronous
    //------------------------------------------//---------------------------------------
    // Memory port (sgi_iris_4d70)              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_mem_req,            // Access wanted (held until o_mem_ack)
    input  wire           i_mem_we,             // Write
    input  wire  [MA-1:2] i_mem_adr,            // Word address
    input  wire  [3:0]    i_mem_be,             // Lanes written, lane n = bits 8n+7:8n
    input  wire  [31:0]   i_mem_wdat,           // Write data
    input  wire  [3:0]    i_mem_wbad,           // Bad parity flags written
    output logic          o_mem_ack,            // Done (one clock)
    output logic [31:0]   o_mem_rdat,           // Read data, with o_mem_ack
    output logic [3:0]    o_mem_rbad,           // Bad parity flags read, with o_mem_ack
    //------------------------------------------//---------------------------------------
    // SDRAM                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_clk,             // Clock (i_clk inverted)
    output wire           o_sd_cke,             // Clock enable
    output wire           o_sd_cs_n,            // Chip select
    output wire           o_sd_ras_n,           // Row address strobe
    output wire           o_sd_cas_n,           // Column address strobe
    output wire           o_sd_we_n,            // Write enable
    output wire           o_sd_ldqm,            // DQ[7:0] mask
    output wire           o_sd_udqm,            // DQ[15:8] mask
    output wire  [1:0]    o_sd_bs,              // Bank
    output wire  [12:0]   o_sd_a,               // Address
    inout  wire  [15:0]   t_sd_dq               // Data
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {S_IDLE, S_CMD, S_WAIT} state_t;
    state_t        r_state;
    logic          r_we;
    logic [MA-1:2] r_adr;
    logic [3:0]    r_be;                        // Lanes still to write
    logic [31:0]   r_wdat;
    logic [3:0]    r_wbad;
    logic          r_half;                      // The burst starts at the low half
    logic [15:0]   c_wd;
    logic [15:0]   w_rd;
    wire           w_ready, w_rsp, w_rd_valid;
    wire  [1:0]    w_wr_beat, w_rd_beat;

    wire           w_full  = !r_we || (r_be == 4'b1111);
    wire           w_low   = !w_full && (r_be[3:2] == 2'b00);
    wire  [1:0]    w_strb  = w_low ? r_be[1:0] : r_be[3:2];
    wire  [23:0]   w_cmd_adr = 24'({r_adr, w_low, 1'b0});

    //-----------------------------------------------------------------------------------
    // Control
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : p_ctl
        if (!i_rst_n) begin
            r_state   <= S_IDLE;
            r_we      <= 1'b0;
            r_adr     <= '0;
            r_be      <= '0;
            r_wdat    <= '0;
            r_wbad    <= '0;
            r_half    <= 1'b0;
            o_mem_ack <= 1'b0;
        end else begin
            o_mem_ack <= 1'b0;
            case (r_state)
                S_IDLE:
                    if (i_mem_req && !o_mem_ack) begin
                        r_we      <= i_mem_we;
                        r_adr     <= i_mem_adr;
                        r_be      <= i_mem_be;
                        r_wdat    <= i_mem_wdat;
                        r_wbad    <= i_mem_wbad;
                        o_mem_ack <= i_mem_we;
                        if (!i_mem_we || (i_mem_be != 4'b0000)) r_state <= S_CMD;
                    end
                S_CMD:
                    if (w_ready) begin
                        r_half  <= w_low;
                        r_state <= S_WAIT;
                    end
                default: begin                                  // S_WAIT
                    if (!r_we && w_rd_valid && (w_rd_beat == 2'd3)) begin
                        o_mem_ack <= 1'b1;
                        r_state   <= S_IDLE;
                    end
                    if (r_we && w_rsp) begin
                        if (!w_full && !r_half && (r_be[1:0] != 2'b00)) begin
                            r_be[3:2] <= 2'b00;                 // Now the low half
                            r_state   <= S_CMD;
                        end else begin
                            r_state   <= S_IDLE;
                        end
                    end
                end
            endcase
        end
    end : p_ctl

    always_ff @(posedge i_clk) begin : p_read
        if (w_rd_valid) begin
            case (w_rd_beat)
                2'd0:    o_mem_rdat[31:16] <= w_rd;
                2'd1:    o_mem_rbad[3:2]   <= {w_rd[8], w_rd[0]};
                2'd2:    o_mem_rdat[15:0]  <= w_rd;
                default: o_mem_rbad[1:0]   <= {w_rd[8], w_rd[0]};
            endcase
        end
    end : p_read

    // Beat k of a burst: the controller asks for beat 0 with the command and for the others
    // during the burst, when r_half says where it started
    always_comb begin : p_wdata
        logic v_low;
        v_low = (r_state == S_CMD) ? w_low : (r_half || w_wr_beat[1]);
        if (w_wr_beat[0]) c_wd = v_low ? {7'd0, r_wbad[1], 7'd0, r_wbad[0]} : {7'd0, r_wbad[3], 7'd0, r_wbad[2]};
        else              c_wd = v_low ? r_wdat[15:0] : r_wdat[31:16];
    end : p_wdata

    //-----------------------------------------------------------------------------------
    // Controller
    //-----------------------------------------------------------------------------------
    /* verilator lint_off PINCONNECTEMPTY */
    sdram_256m16_controller #(
        .CLK_HZ(CLK_HZ), .BURST_LEN(4)
    ) u_ctl (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_cmd_valid(r_state == S_CMD), .i_cmd_write(r_we), .i_cmd_addr(w_cmd_adr),
        .i_cmd_wdata(c_wd), .i_cmd_wstrb(w_full ? 2'b11 : w_strb), .i_cmd_len(w_full ? 2'd3 : 2'd1),
        .o_cmd_ready(w_ready), .o_wr_beat(w_wr_beat),
        .o_rsp_valid(w_rsp), .o_rsp_rdata(), .o_rd_valid(w_rd_valid), .o_rd_beat(w_rd_beat), .o_rd_data(w_rd),
        .o_init_done(), .o_busy(),
        .o_sd_clk(o_sd_clk), .o_sd_cke(o_sd_cke), .o_sd_cs_n(o_sd_cs_n), .o_sd_ras_n(o_sd_ras_n),
        .o_sd_cas_n(o_sd_cas_n), .o_sd_we_n(o_sd_we_n), .o_sd_ldqm(o_sd_ldqm), .o_sd_udqm(o_sd_udqm),
        .o_sd_bs(o_sd_bs), .o_sd_a(o_sd_a), .t_sd_dq(t_sd_dq));
    /* verilator lint_on PINCONNECTEMPTY */

`ifndef SYNTHESIS
    initial if (RAM_BYTES > (16 << 20)) $fatal(1, "sgi_sdram: RAM and its flags need twice RAM_BYTES of 32 MB");
`endif

endmodule : sgi_sdram
`default_nettype wire
