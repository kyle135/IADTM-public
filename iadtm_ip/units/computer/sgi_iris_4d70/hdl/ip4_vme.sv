//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_vme.sv
//  Module:      ip4_vme
//  Description:
//      The SGI IP4 board's VME space with no cards in the crate, for physical addresses
//      0x1000_0000-0x1EFF_FFFF and 0x2000_0000-0x2FFF_FFFF. Behaviour follows the
//      reference model, tools/ip4sim.py (IP4.io_read, io_write and vme_ram).
//
//      With CPU config bit 11 (i_cfg_sla, VME slave enable) the board answers its own VME
//      cycles, which the PROM's VME test needs:
//        0x1C00_0000, 0x1E00_0000  A24, 8 MB   the board's RAM from 0
//        0x2000_0000               A32         the board's RAM from 0
//        0x1D10_1000-13FF          A16         mailbox, write only: o_mail for one clock.
//                                              ip4_lio checks CPU config bit 8 (MAIL)
//      Nothing answers any other access, or any without bit 11. A read then takes an AHB
//      error response, a bus error in the CPU. A write ends normally and pulses o_err with
//      its address: the CPU has gone on by then, and hears of it by interrupt 5, whose
//      address the PROM prints as "Write Bus Error Address".
//
//      CPU side: an AHB-Lite slave with ip4_mem's conventions: i_HADDR[1:0] is the
//      big-endian byte offset, offset k is byte lane 3-k (bits 31-8k down).
//
//      RAM side: ip4_mem's DMA port, a byte an access, lowest offset first. So a slave
//      read is not checked for parity, as in the model. A slave write clears the bytes'
//      bad-parity flags, where the model leaves them. The SCSI's DMA shares the port
//      through this block (i_scsi_*, the same handshake); a request that has started
//      keeps the port until its acknowledge, and the VME goes first when both ask.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module ip4_vme
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int RAM_BYTES = 8 << 20           // RAM size, as ip4_mem's, up to 128 MB
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Reset, active low, synchronous
    //------------------------------------------//---------------------------------------
    // AHB-Lite slave (CPU)                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_HSEL,               // Selected: an address in VME space
    input  wire  [31:0]   i_HADDR,              // Address
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [1:0]    i_HTRANS,             // Transfer type (NONSEQ and SEQ alike)
    input  wire  [2:0]    i_HSIZE,              // 0 byte, 1 halfword, 2 word (bit 2 unused)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire           i_HWRITE,             // Write
    input  wire  [31:0]   i_HWDATA,             // Write data
    input  wire  [3:0]    i_HWSTRB,             // Write strobes
    input  wire           i_HREADY,             // The bus's HREADY
    output logic [31:0]   o_HRDATA,             // Read data
    output logic          o_HREADYOUT,          // Transfer done
    output logic          o_HRESP,              // Error: nothing answered a read
    //------------------------------------------//---------------------------------------
    // CPU config and mailbox                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cfg_sla,            // CPU config bit 11: VME slave enable
    output logic          o_mail,               // The mailbox was written (one clock)
    output logic          o_err,                // Nothing answered a write (one clock)...
    output logic [31:0]   o_err_adr,            // ... to this word address
    //------------------------------------------//---------------------------------------
    // SCSI DMA in (ip4_scsi)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_scsi_req,
    input  wire           i_scsi_we,
    input  wire  [27:0]   i_scsi_adr,
    input  wire  [7:0]    i_scsi_wdat,
    output logic          o_scsi_ack,
    output logic [7:0]    o_scsi_rdat,
    //------------------------------------------//---------------------------------------
    // DMA out (ip4_mem)                        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_dma_req,
    output logic          o_dma_we,
    output logic [27:0]   o_dma_adr,
    output logic [7:0]    o_dma_wdat,
    input  wire           i_dma_ack,
    input  wire  [7:0]    i_dma_rdat
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] RAM_SIZE  = RAM_BYTES;
    localparam logic [31:23] A24_3D   = 9'h038;     // 0x1C00_0000
    localparam logic [31:23] A24_39   = 9'h03C;     // 0x1E00_0000
    localparam logic [31:28] A32_09   = 4'h2;       // 0x2000_0000
    localparam logic [31:10] MAILBOX  = 22'h074404; // 0x1D10_1000

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {S_IDLE, S_START, S_RAM, S_DONE, S_ERR1, S_ERR2} state_t;
    state_t      r_state;
    logic        r_wr;
    logic [31:2] r_adr;
    logic [3:0]  r_lanes;                       // Bytes a read reads
    logic [3:0]  r_todo;                        // Bytes still to move
    logic [31:0] r_rdat;
    logic        r_lock, r_lock_vme;            // A DMA request is open, and whose
    logic [1:0]  w_lane;                        // The byte moving now
    logic [27:0] w_ram_adr;
    logic        w_vme_req, w_vme_ack, w_gnt_vme;

    wire w_accept = i_HSEL && i_HTRANS[1] && i_HREADY;
    wire w_a24    = (r_adr[31:23] == A24_3D) || (r_adr[31:23] == A24_39);
    wire w_a32    = (r_adr[31:28] == A32_09);
    wire w_ram    = i_cfg_sla && (w_a24 || w_a32) && ({4'd0, w_ram_adr} < RAM_SIZE);
    wire w_mail   = i_cfg_sla && r_wr && (r_adr[31:10] == MAILBOX);
    wire [3:0] w_first = r_wr ? i_HWSTRB : r_lanes;
    wire [3:0] w_left  = r_todo & ~(4'b0001 << w_lane);

    // Bytes read, by size and offset (offset k is lane 3-k)
    function automatic logic [3:0] lanes_of(input logic [1:0] size, input logic [1:0] off);
        case (size)
            2'd0:    lanes_of = 4'b1000 >> off;
            2'd1:    lanes_of = off[1] ? 4'b0011 : 4'b1100;
            default: lanes_of = 4'b1111;
        endcase
    endfunction

    assign w_ram_adr = w_a24 ? {5'd0, r_adr[22:2], 2'b00} : {r_adr[27:2], 2'b00};
    assign w_lane    = r_todo[3] ? 2'd3 : r_todo[2] ? 2'd2 : r_todo[1] ? 2'd1 : 2'd0;

    //-----------------------------------------------------------------------------------
    // Control
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : p_ctl
        if (!i_rst_n) begin
            r_state <= S_IDLE;
            r_wr    <= 1'b0;
            r_adr   <= '0;
            r_lanes <= '0;
            r_todo  <= '0;
            r_rdat  <= '0;
        end else begin
            case (r_state)
                S_START:                                        // The data phase's first clock
                    if (w_ram) begin
                        r_todo  <= w_first;
                        r_state <= (w_first == 4'd0) ? S_DONE : S_RAM;
                    end else begin
                        r_state <= r_wr ? S_DONE : S_ERR1;
                    end
                S_RAM:
                    if (w_vme_ack) begin
                        r_todo                <= w_left;
                        r_rdat[8*w_lane +: 8] <= i_dma_rdat;
                        if (w_left == 4'd0) r_state <= S_DONE;
                    end
                S_ERR1:  r_state <= S_ERR2;
                default: begin                                  // S_IDLE, S_DONE, S_ERR2
                    r_state <= w_accept ? S_START : S_IDLE;
                    if (w_accept) begin
                        r_wr    <= i_HWRITE;
                        r_adr   <= i_HADDR[31:2];
                        r_lanes <= lanes_of(i_HSIZE[1:0], i_HADDR[1:0]);
                        r_rdat  <= '0;
                    end
                end
            endcase
        end
    end : p_ctl

    assign o_HREADYOUT = (r_state == S_IDLE) || (r_state == S_DONE) || (r_state == S_ERR2);
    assign o_HRESP     = (r_state == S_ERR1) || (r_state == S_ERR2);
    assign o_HRDATA    = r_rdat;
    assign o_mail      = (r_state == S_START) && w_mail;
    assign o_err       = (r_state == S_START) && r_wr && !w_ram && !w_mail;
    assign o_err_adr   = {r_adr, 2'b00};

    //-----------------------------------------------------------------------------------
    // The DMA port, shared with the SCSI
    //-----------------------------------------------------------------------------------
    assign w_vme_req = (r_state == S_RAM);
    assign w_gnt_vme = r_lock ? r_lock_vme : w_vme_req;

    always_ff @(posedge i_clk) begin : p_lock
        if (!i_rst_n) begin
            r_lock     <= 1'b0;
            r_lock_vme <= 1'b0;
        end else begin
            r_lock     <= o_dma_req && !i_dma_ack;
            r_lock_vme <= w_gnt_vme;
        end
    end : p_lock

    assign o_dma_req   = w_gnt_vme ? w_vme_req : i_scsi_req;
    assign o_dma_we    = w_gnt_vme ? r_wr : i_scsi_we;
    assign o_dma_adr   = w_gnt_vme ? {w_ram_adr[27:2], ~w_lane} : i_scsi_adr;
    assign o_dma_wdat  = w_gnt_vme ? i_HWDATA[8*w_lane +: 8] : i_scsi_wdat;
    assign w_vme_ack   = w_gnt_vme && i_dma_ack;
    assign o_scsi_ack  = !w_gnt_vme && i_dma_ack;
    assign o_scsi_rdat = i_dma_rdat;

endmodule : ip4_vme
`default_nettype wire
