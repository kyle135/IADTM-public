//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_scsi.sv
//  Module:      ip4_scsi
//  Description:
//      The IP4 board's SCSI: the WD33C93 (ip4_wd33c93), the disks it talks to
//      (ip4_scsi_disk) and the board's SCSI DMA address registers, on the local I/O bus
//      (the same bus as ip4_lio: one-clock strobes, word address from 0x1F80_0000,
//      big-endian lanes, lane k = bits [31-8k -: 8]). After the reference model,
//      tools/ip4sim.py:
//
//        0x1F90_0002  R/W 16-bit  dma_lo: bits 11-0 the address within a 4 KB page (counts
//                                 up), bit 15 the direction (not used: the WD33C93 says).
//                                 Any write starts again at page 0.
//        0x1F92_0002 + 4n (n 0-15) R/W 16-bit dma_hi[n]: page n's address bits 27-12
//        0x1FB0_0001  lane 1      WD33C93 address (write) / auxiliary status (read)
//        0x1FB0_0101  lane 1      WD33C93 register
//
//      Each byte the WD33C93 moves by DMA goes to or from dma_hi[page] << 12 | dma_lo[11:0]
//      through ip4_mem's DMA port; dma_lo counts up, and when it wraps the page steps.
//      i_scsi_rst is ip4_lio's o_scsi_rst. o_irq goes to ip4_lio's i_scsi_irq.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module ip4_scsi
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Reset, active low, synchronous
    input  wire           i_scsi_rst,           // WD33C93 master reset (from ip4_lio)
    //------------------------------------------//---------------------------------------
    // Local I/O bus                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write strobe
    input  wire           i_rd,                 // Read strobe
    input  wire  [21:2]   i_adr,                // Word address in the window
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [3:0]    i_be,                 // Byte lanes (big-endian)
    input  wire  [31:0]   i_wdat,               // Write data
    /* verilator lint_on UNUSEDSIGNAL */
    output logic [31:0]   o_rdat,               // Read data (combinational)
    output logic          o_irq,                // WD33C93 interrupt
    output logic          o_busy,               // The WD33C93 is working on its own
    output logic          o_disk_busy,          // A disk command is open
    //------------------------------------------//---------------------------------------
    // DMA to memory (ip4_mem)                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_dma_req,
    output logic          o_dma_we,
    output logic [27:0]   o_dma_adr,
    output logic [7:0]    o_dma_wdat,
    input  wire           i_dma_ack,
    input  wire  [7:0]    i_dma_rdat,
    //------------------------------------------//---------------------------------------
    // Disks                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]    i_present,            // Target n is there
    input  wire  [7:0]    i_cdrom,              // Target n is a CD-ROM
    input  wire  [255:0]  i_blocks,             // Target n's blocks, [32n +: 32]
    output logic          o_blk_req,            // Block port: see ip4_scsi_disk
    output logic          o_blk_we,
    output logic [2:0]    o_blk_id,
    output logic [31:0]   o_blk_lba,
    input  wire           i_blk_ack,
    input  wire           i_blk_rvalid,
    input  wire  [7:0]    i_blk_rdata,
    output logic          o_blk_rready,
    output logic          o_blk_wvalid,
    output logic [7:0]    o_blk_wdata,
    input  wire           i_blk_wready
);

    //-----------------------------------------------------------------------------------
    // Address decode (word offsets from 0x1F80_0000)
    //-----------------------------------------------------------------------------------
    localparam logic [21:2] A_DMA_LO  = 20'h40000;      // 0x1F90_0000
    localparam logic [21:6] A_DMA_HI  = 16'h4800;       // 0x1F92_0000-3F
    localparam logic [21:2] A_WD_AUX  = 20'hC0000;      // 0x1FB0_0000
    localparam logic [21:2] A_WD_DATA = 20'hC0040;      // 0x1FB0_0100

    wire w_lo   = (i_adr == A_DMA_LO);
    wire w_hi   = (i_adr[21:6] == A_DMA_HI);
    wire w_aux  = (i_adr == A_WD_AUX);
    wire w_data = (i_adr == A_WD_DATA);
    wire w_wd   = (w_aux || w_data) && i_be[1];

    //-----------------------------------------------------------------------------------
    // DMA registers and address
    //-----------------------------------------------------------------------------------
    logic [15:0] r_lo;
    logic [15:0] r_hi [0:15];
    logic [3:0]  r_page;

    always_ff @(posedge i_clk) begin : p_dma
        if (!i_rst_n) begin
            r_lo   <= '0;
            r_page <= '0;
            for (int n = 0; n < 16; n++) r_hi[n] <= '0;
        end else begin
            if (i_wr && w_lo) begin
                if (i_be[2]) r_lo[15:8] <= i_wdat[15:8];
                if (i_be[3]) r_lo[7:0]  <= i_wdat[7:0];
                r_page <= '0;
            end else if (o_dma_req && i_dma_ack) begin
                r_lo[11:0] <= r_lo[11:0] + 12'd1;
                if (r_lo[11:0] == 12'hFFF) r_page <= r_page + 4'd1;
            end
            if (i_wr && w_hi) begin
                if (i_be[2]) r_hi[i_adr[5:2]][15:8] <= i_wdat[15:8];
                if (i_be[3]) r_hi[i_adr[5:2]][7:0]  <= i_wdat[7:0];
            end
        end
    end : p_dma

    assign o_dma_adr = {r_hi[r_page], r_lo[11:0]};

    //-----------------------------------------------------------------------------------
    // The WD33C93 and the disks
    //-----------------------------------------------------------------------------------
    logic [7:0]  w_wd_rdat;
    logic        t_start, t_resp, t_in_valid, t_in_ready, t_out_valid, t_out_ready;
    logic        t_end, t_end_done;
    logic [2:0]  t_id, t_lun;
    logic [95:0] t_cdb;
    logic [1:0]  t_dir;
    logic [31:0] t_len;
    logic [7:0]  t_status, t_in_data, t_out_data;

    ip4_wd33c93 u_wd (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_mreset(i_scsi_rst),
        .i_rd(i_rd && w_wd), .i_wr(i_wr && w_wd), .i_a(w_data), .i_wdat(i_wdat[23:16]),
        .o_rdat(w_wd_rdat), .o_irq(o_irq), .o_busy(o_busy),
        .i_present(i_present),
        .o_t_start(t_start), .o_t_id(t_id), .o_t_lun(t_lun), .o_t_cdb(t_cdb),
        .i_t_resp(t_resp), .i_t_dir(t_dir), .i_t_len(t_len), .i_t_status(t_status),
        .i_t_in_valid(t_in_valid), .i_t_in_data(t_in_data), .o_t_in_ready(t_in_ready),
        .o_t_out_valid(t_out_valid), .o_t_out_data(t_out_data), .i_t_out_ready(t_out_ready),
        .o_t_end(t_end), .i_t_end_done(t_end_done),
        .o_drq(o_dma_req), .o_drq_we(o_dma_we), .o_drq_wdat(o_dma_wdat),
        .i_drq_ack(i_dma_ack), .i_drq_rdat(i_dma_rdat));

    ip4_scsi_disk u_disk (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_cdrom(i_cdrom), .i_blocks(i_blocks),
        .i_start(t_start), .i_id(t_id), .i_lun(t_lun), .i_cdb(t_cdb),
        .o_resp(t_resp), .o_dir(t_dir), .o_len(t_len), .o_status(t_status),
        .o_in_valid(t_in_valid), .o_in_data(t_in_data), .i_in_ready(t_in_ready),
        .i_out_valid(t_out_valid), .i_out_data(t_out_data), .o_out_ready(t_out_ready),
        .i_end(t_end), .o_end_done(t_end_done), .o_busy(o_disk_busy),
        .o_blk_req(o_blk_req), .o_blk_we(o_blk_we), .o_blk_id(o_blk_id), .o_blk_lba(o_blk_lba),
        .i_blk_ack(i_blk_ack), .i_blk_rvalid(i_blk_rvalid), .i_blk_rdata(i_blk_rdata),
        .o_blk_rready(o_blk_rready), .o_blk_wvalid(o_blk_wvalid), .o_blk_wdata(o_blk_wdata),
        .i_blk_wready(i_blk_wready));

    //-----------------------------------------------------------------------------------
    // Read data
    //-----------------------------------------------------------------------------------
    always_comb begin : p_rdat
        o_rdat = 32'd0;
        if (w_lo)                 o_rdat = {16'd0, r_lo};
        else if (w_hi)            o_rdat = {16'd0, r_hi[i_adr[5:2]]};
        else if (w_aux || w_data) o_rdat = {8'd0, w_wd_rdat, 16'd0};
    end : p_rdat

endmodule : ip4_scsi
`default_nettype wire
