//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_mem.sv
//  Module:      ip4_mem
//  Description:
//      The SGI IP4 board's memory controller with byte parity, for physical addresses
//      0x0000_0000-0x0FFF_FFFF. Behaviour follows the reference model, tools/ip4sim.py
//      (IP4.store, IP4.load and IP4.scsi_dma); doc/prom_analysis.md describes it.
//
//      CPU side: an AHB-Lite slave (the core's data bus, mips32_1 d_H*), with write strobes
//      (bit n = HWDATA[8n+7:8n]; big-endian, so the byte at offset k is bit 3-k). RAM is
//      RAM_BYTES from 0. Past its end, reads give 0 and writes are dropped, without an
//      error (the PROM sizes memory that way).
//
//      Parity: each RAM byte keeps a "bad parity" flag beside it. A CPU write stores the flag
//      set while the CPU config's bit 13 (i_cfg_bad, write bad parity) is set, and clear
//      otherwise. While bit 10 (i_cfg_rpar, check parity) is set, a CPU read that finds a
//      flagged byte among the bytes it reads (by HSIZE and HADDR) takes an AHB error
//      response, which the core takes as a data bus error, and o_par_err reports it to
//      ip4_lio for one clock: o_par_bits = bytes found (bit 7 = offset 0 ... bit 4 =
//      offset 3) | 0x04 (CPU), o_par_adr = the word address. SCSI DMA writes clear the flag;
//      DMA reads are not checked, as in the model.
//
//      DMA side: one byte an access. Hold i_dma_req until o_dma_ack, which comes in the
//      clock the access is done, with o_dma_rdat for a read; drop the request after it.
//      A DMA access waiting when the memory is free goes before the CPU's.
//
//      Memory side: one word an access, 32 data bits and 4 flags, lane n = bits 8n+7:8n.
//      o_mem_req holds until the clock of i_mem_ack, which carries i_mem_rdat/i_mem_rbad
//      for a read. How the board stores the 36-bit words is the board's business.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module ip4_mem
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int RAM_BYTES = 8 << 20,          // RAM size, a power of two up to 128 MB
    parameter int MA        = $clog2(RAM_BYTES) // RAM byte address width
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Reset, active low, synchronous
    //------------------------------------------//---------------------------------------
    // AHB-Lite slave (CPU)                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_HSEL,               // Selected: physical 0x0000_0000-0x0FFF_FFFF
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [31:0]   i_HADDR,              // Address (bits 27-0 used)
    input  wire  [1:0]    i_HTRANS,             // Transfer type (NONSEQ and SEQ alike)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire           i_HWRITE,             // Write
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [2:0]    i_HSIZE,              // 0 byte, 1 halfword, 2 word (bit 2 unused)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire  [31:0]   i_HWDATA,             // Write data
    input  wire  [3:0]    i_HWSTRB,             // Write strobes
    input  wire           i_HREADY,             // The bus's HREADY
    output logic [31:0]   o_HRDATA,             // Read data
    output logic          o_HREADYOUT,          // Transfer done
    output logic          o_HRESP,              // Error (parity)
    //------------------------------------------//---------------------------------------
    // CPU config and parity report             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cfg_bad,            // CPU config bit 13: write bad parity
    input  wire           i_cfg_rpar,           // CPU config bit 10: check parity
    output logic          o_par_err,            // A CPU read found bad parity (one clock)...
    output logic [7:0]    o_par_bits,           // ... the parity register bits to set
    output logic [31:0]   o_par_adr,            // ... and the word address
    //------------------------------------------//---------------------------------------
    // SCSI DMA                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_dma_req,            // Access wanted (hold until o_dma_ack)
    input  wire           i_dma_we,             // Write
    input  wire  [27:0]   i_dma_adr,            // Byte address
    input  wire  [7:0]    i_dma_wdat,           // Write data
    output logic          o_dma_ack,            // Done
    output logic [7:0]    o_dma_rdat,           // Read data, with o_dma_ack
    //------------------------------------------//---------------------------------------
    // Memory                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem_req,            // Access wanted (held until i_mem_ack)
    output logic          o_mem_we,             // Write
    output logic [MA-1:2] o_mem_adr,            // Word address
    output logic [3:0]    o_mem_be,             // Lanes written
    output logic [31:0]   o_mem_wdat,           // Write data
    output logic [3:0]    o_mem_wbad,           // Bad parity flags written
    input  wire           i_mem_ack,            // Done
    input  wire  [31:0]   i_mem_rdat,           // Read data, with i_mem_ack
    input  wire  [3:0]    i_mem_rbad            // Bad parity flags read, with i_mem_ack
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {S_IDLE, S_DMA, S_CPU, S_DONE, S_ERR1, S_ERR2} state_t;
    state_t      r_state;

    // The AHB data phase waiting to be served
    logic        r_dp;                          // A data phase is open
    logic        r_dp_wr;
    logic [27:0] r_dp_adr;
    logic [3:0]  r_dp_lanes;                    // Bytes a read reads
    logic [31:0] r_rdat;
    logic [1:0]  r_dma_lane;

    wire         w_accept = i_HSEL && i_HTRANS[1] && i_HREADY;
    wire         w_in_ram = (r_dp_adr < 28'(RAM_BYTES));
    wire         w_dma_in = (i_dma_adr < 28'(RAM_BYTES));
    wire  [3:0]  w_found  = i_mem_rbad & r_dp_lanes;

    // Bytes read, by size and offset (offset k is lane 3-k)
    function automatic logic [3:0] lanes_of(input logic [1:0] size, input logic [1:0] off);
        case (size)
            2'd0:    lanes_of = 4'b1000 >> off;
            2'd1:    lanes_of = off[1] ? 4'b0011 : 4'b1100;
            default: lanes_of = 4'b1111;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Control
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : p_ctl
        if (!i_rst_n) begin
            r_state    <= S_IDLE;
            r_dp       <= 1'b0;
            r_dp_wr    <= 1'b0;
            r_dp_adr   <= '0;
            r_dp_lanes <= '0;
            r_rdat     <= '0;
            r_dma_lane <= '0;
            o_mem_req  <= 1'b0;
            o_mem_we   <= 1'b0;
            o_mem_adr  <= '0;
            o_mem_be   <= '0;
            o_mem_wdat <= '0;
            o_mem_wbad <= '0;
            o_par_err  <= 1'b0;
            o_par_bits <= '0;
            o_par_adr  <= '0;
        end else begin
            o_par_err <= 1'b0;

            // AHB: a data phase ends in a clock with HREADY high; an address phase is taken then
            if (i_HREADY) r_dp <= w_accept;
            if (w_accept) begin
                r_dp_wr    <= i_HWRITE;
                r_dp_adr   <= i_HADDR[27:0];
                r_dp_lanes <= lanes_of(i_HSIZE[1:0], i_HADDR[1:0]);
            end

            case (r_state)
                S_IDLE:
                    if (i_dma_req && w_dma_in) begin            // DMA first
                        r_state    <= S_DMA;
                        r_dma_lane <= ~i_dma_adr[1:0];
                        o_mem_req  <= 1'b1;
                        o_mem_we   <= i_dma_we;
                        o_mem_adr  <= i_dma_adr[MA-1:2];
                        o_mem_be   <= 4'b1000 >> i_dma_adr[1:0];
                        o_mem_wdat <= {4{i_dma_wdat}};
                        o_mem_wbad <= 4'b0000;
                    end else if (r_dp && !w_in_ram) begin       // past the end of RAM
                        r_state <= S_DONE;
                        r_rdat  <= '0;
                    end else if (r_dp) begin
                        r_state    <= S_CPU;
                        o_mem_req  <= 1'b1;
                        o_mem_we   <= r_dp_wr;
                        o_mem_adr  <= r_dp_adr[MA-1:2];
                        o_mem_be   <= r_dp_wr ? i_HWSTRB : 4'b1111;
                        o_mem_wdat <= i_HWDATA;
                        o_mem_wbad <= {4{i_cfg_bad}};
                    end
                S_DMA:
                    if (i_mem_ack) begin
                        r_state   <= S_IDLE;
                        o_mem_req <= 1'b0;
                    end
                S_CPU:
                    if (i_mem_ack) begin
                        o_mem_req <= 1'b0;
                        r_rdat    <= i_mem_rdat;
                        if (!r_dp_wr && i_cfg_rpar && (|w_found)) begin
                            r_state    <= S_ERR1;
                            o_par_err  <= 1'b1;
                            o_par_bits <= {w_found, 4'b0100};
                            o_par_adr  <= {4'd0, r_dp_adr[27:2], 2'b00};
                        end else begin
                            r_state <= S_DONE;
                        end
                    end
                S_ERR1:  r_state <= S_ERR2;
                default: r_state <= S_IDLE;                     // S_DONE, S_ERR2
            endcase
        end
    end : p_ctl

    //-----------------------------------------------------------------------------------
    // Outputs
    //-----------------------------------------------------------------------------------
    assign o_HREADYOUT = !r_dp || (r_state == S_DONE) || (r_state == S_ERR2);
    assign o_HRESP     = (r_state == S_ERR1) || (r_state == S_ERR2);
    assign o_HRDATA    = r_rdat;

    // DMA past the end of RAM: done at once, reads 0
    assign o_dma_ack   = ((r_state == S_DMA) && i_mem_ack) || (i_dma_req && !w_dma_in);
    assign o_dma_rdat  = !w_dma_in ? 8'h00 : i_mem_rdat[8*r_dma_lane +: 8];

endmodule : ip4_mem
`default_nettype wire
