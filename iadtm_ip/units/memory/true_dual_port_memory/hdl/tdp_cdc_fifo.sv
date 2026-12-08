`default_nettype none
//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tdp_cdc_fifo.sv
//  Module:      tdp_cdc_fifo
//  Description:
//      Clock-domain-crossing FIFO built directly on true_dual_port_memory: port A is the
//      write side (i_wclk), port B the read side (i_rclk). The only logic around the RAM is a
//      pair of Gray-coded pointers, a two-flop synchronizer per direction and the full / empty
//      comparison; it needs no other unit (compare fifo_asynchronous, which uses separate
//      counter, Gray-code and synchronizer units and watermark outputs).
//
//      The write and read widths may differ (DW and DR, integer multiples of one another).
//      The FIFO is a bit stream: a write word appends DW bits, a read word takes the next DR
//      bits, and the least significant bits of a wide word are the earliest narrow words. A
//      32-bit word written to a DR = 8 FIFO reads back as its four bytes, least significant
//      byte first; four bytes written to a DR = 32 FIFO read back as one word with the first
//      byte in the least significant bits.
//
//      N is the depth in write words and must be a power of two (at least 2); the capacity in
//      bits is N * DW. The read side holds N * DW / DR words. o_full is high when another
//      write word would not fit, o_empty is high when fewer than one read word is stored. The
//      flags come from registered pointers plus the synchronized pointer of the other domain,
//      so they are conservative: o_full may stay high for a few clocks after a read frees
//      space and o_empty for a few clocks after a write, but data is never overwritten or
//      read before it is written.
//
//      Read data is registered in the RAM: o_rdat is valid the clock after i_rena is accepted
//      (i_rena while o_empty is ignored, i_wena while o_full is ignored).
//
//      Reset: i_wrst_n and i_rrst_n are asynchronous active-low resets of their own domain.
//      Assert them together while both clocks run (or hold both low long enough for the other
//      domain's synchronizer to clear) and release them together; the FIFO is then empty.
//---------------------------------------------------------------------------------------
module tdp_cdc_fifo
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int DW = 32,              // Write data width in bits
    parameter int DR = DW,              // Read data width in bits
    parameter int N  = 16               // Depth in write words (power of two)
)  (//----------------------------------//--------------------------------------------------
    // Write interface (i_wclk domain)  // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire              i_wclk,    // Write clock
    input  wire              i_wrst_n,  // Write-side reset (active low, asynchronous)
    input  wire              i_wena,    // Write enable (ignored while o_full)
    input  wire [DW-1:0]     i_wdat,    // Write data
    output wire              o_full,    // Another write word does not fit
    //----------------------------------//--------------------------------------------------
    // Read interface (i_rclk domain)   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire              i_rclk,    // Read clock
    input  wire              i_rrst_n,  // Read-side reset (active low, asynchronous)
    input  wire              i_rena,    // Read enable (ignored while o_empty)
    output wire [DR-1:0]     o_rdat,    // Read data, valid the clock after an accepted i_rena
    output wire              o_empty    // Fewer than one read word stored
);

    //-----------------------------------------------------------------------------------
    // Geometry
    //-----------------------------------------------------------------------------------
    localparam int DM  = (DW < DR) ? DW : DR;          // Storage word (the narrower side)
    localparam int RW  = DW / DM;                      // Storage words per write word
    localparam int RR  = DR / DM;                      // Storage words per read word
    localparam int LRW = $clog2(RW);                   // log2(RW)
    localparam int LRR = $clog2(RR);                   // log2(RR)
    localparam int A   = $clog2(N);                    // Write address width
    localparam int AR  = A + LRW - LRR;                // Read address width
    localparam int CAP = N * RW;                       // Capacity in storage words
    localparam int PW  = A + LRW + 1;                  // Pointer width in storage-word units (with wrap bit)
    localparam int PW1 = PW + 1;                       // One bit more, for the full comparison

    //-----------------------------------------------------------------------------------
    // Gray code helpers (the pointers are at most 32 bits)
    //-----------------------------------------------------------------------------------
    function automatic [31:0] bin2gray(input [31:0] b);
        bin2gray = b ^ (b >> 1);
    endfunction

    function automatic [31:0] gray2bin(input [31:0] g, input int w);
        reg [31:0] b;
        integer    i;
        begin
            b = g;
            for (i = 30; i >= 0; i = i - 1)
                if (i < w - 1) b[i] = g[i] ^ b[i + 1];
            gray2bin = b;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Pointers (word counts of each side, with one wrap bit) and their Gray copies
    //-----------------------------------------------------------------------------------
    reg  [A:0]   r_wptr;                               // Write words accepted (write domain)
    reg  [AR:0]  r_rptr;                               // Read words accepted (read domain)
    reg  [A:0]   r_wgray;                              // Gray copy of r_wptr (write domain)
    reg  [AR:0]  r_rgray;                              // Gray copy of r_rptr (read domain)

    (* ASYNC_REG = "TRUE" *) reg [A:0]  r_wgray_s1, r_wgray_s2;   // r_wgray in the read domain
    (* ASYNC_REG = "TRUE" *) reg [AR:0] r_rgray_s1, r_rgray_s2;   // r_rgray in the write domain

    /* verilator lint_off UNUSEDSIGNAL */       // the helpers work on 32 bits, only the low pointer bits are used
    wire [31:0]   w_wptr_in_r32 = gray2bin({{(31-A){1'b0}}, r_wgray_s2}, A + 1);   // Write pointer seen by the read side
    wire [A:0]    w_wptr_in_r   = w_wptr_in_r32[A:0];
    wire [31:0]   w_rptr_in_w32 = gray2bin({{(31-AR){1'b0}}, r_rgray_s2}, AR + 1); // Read pointer seen by the write side
    wire [AR:0]   w_rptr_in_w   = w_rptr_in_w32[AR:0];
    wire [31:0]   w_wgray_nxt   = bin2gray({{(31-A){1'b0}}, r_wptr + 1'b1});       // Gray code of the next write pointer
    wire [31:0]   w_rgray_nxt   = bin2gray({{(31-AR){1'b0}}, r_rptr + 1'b1});      // Gray code of the next read pointer
    /* verilator lint_on UNUSEDSIGNAL */

    // Both pointers in storage-word units, modulo 2 * CAP
    wire [PW-1:0] w_wptr_n_w = PW'(r_wptr) << LRW;                 // write side, own pointer
    wire [PW-1:0] w_rptr_n_w = PW'(w_rptr_in_w) << LRR;            // write side, read pointer (synchronized)
    wire [PW-1:0] w_wptr_n_r = PW'(w_wptr_in_r) << LRW;            // read side, write pointer (synchronized)
    wire [PW-1:0] w_rptr_n_r = PW'(r_rptr) << LRR;                 // read side, own pointer

    wire [PW-1:0] w_occ_w = w_wptr_n_w - w_rptr_n_w;               // Words stored, as the write side sees it
    wire [PW-1:0] w_occ_r = w_wptr_n_r - w_rptr_n_r;               // Words stored, as the read side sees it

    assign o_full  = (PW1'(w_occ_w) + PW1'(RW)) > PW1'(CAP);
    assign o_empty = w_occ_r < PW'(RR);

    wire w_wr_ok = i_wena & ~o_full;
    wire w_rd_ok = i_rena & ~o_empty;

    //-----------------------------------------------------------------------------------
    // Write domain
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_wclk or negedge i_wrst_n) begin : WRITE_POINTER
        if (!i_wrst_n) begin
            r_wptr  <= '0;
            r_wgray <= '0;
        end else if (w_wr_ok) begin
            r_wptr  <= r_wptr + 1'b1;
            r_wgray <= w_wgray_nxt[A:0];
        end
    end : WRITE_POINTER

    always_ff @(posedge i_wclk or negedge i_wrst_n) begin : READ_POINTER_SYNC
        if (!i_wrst_n) begin
            r_rgray_s1 <= '0;
            r_rgray_s2 <= '0;
        end else begin
            r_rgray_s1 <= r_rgray;
            r_rgray_s2 <= r_rgray_s1;
        end
    end : READ_POINTER_SYNC

    //-----------------------------------------------------------------------------------
    // Read domain
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_rclk or negedge i_rrst_n) begin : READ_POINTER
        if (!i_rrst_n) begin
            r_rptr  <= '0;
            r_rgray <= '0;
        end else if (w_rd_ok) begin
            r_rptr  <= r_rptr + 1'b1;
            r_rgray <= w_rgray_nxt[AR:0];
        end
    end : READ_POINTER

    always_ff @(posedge i_rclk or negedge i_rrst_n) begin : WRITE_POINTER_SYNC
        if (!i_rrst_n) begin
            r_wgray_s1 <= '0;
            r_wgray_s2 <= '0;
        end else begin
            r_wgray_s1 <= r_wgray;
            r_wgray_s2 <= r_wgray_s1;
        end
    end : WRITE_POINTER_SYNC

    //-----------------------------------------------------------------------------------
    // Storage: port A writes, port B reads (registered)
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  .D             ( DW        ),
        .N             ( N         ),
        .A             ( A         ),
        .REGISTERED    ( 1         ),
        .RESET_RDAT    ( 0         ),
        .DA            ( DW        ),
        .DB            ( DR        ),
        .AB            ( AR        ))
    u_ram
    (   .i_aclk        ( i_wclk                      ),
        .i_arst_n      ( 1'b1                        ),
        .i_aadr        ( r_wptr[A-1:0]               ),
        .i_aena        ( w_wr_ok                     ),
        .i_awena       ( 1'b1                        ),
        .i_awstrb      ( {((DW+7)/8){1'b1}}          ),
        .i_awdat       ( i_wdat                      ),
        /* verilator lint_off PINCONNECTEMPTY */
        .o_ardat       (                             ),
        /* verilator lint_on PINCONNECTEMPTY */
        .i_bclk        ( i_rclk                      ),
        .i_brst_n      ( 1'b1                        ),
        .i_badr        ( r_rptr[AR-1:0]              ),
        .i_bena        ( w_rd_ok                     ),
        .i_bwena       ( 1'b0                        ),
        .i_bwstrb      ( {((DR+7)/8){1'b0}}          ),
        .i_bwdat       ( {DR{1'b0}}                  ),
        .o_brdat       ( o_rdat                      ));

endmodule : tdp_cdc_fifo
`default_nettype wire
