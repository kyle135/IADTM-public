//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_scsi_disk.sv
//  Module:      ip4_scsi_disk
//  Description:
//      SCSI disks for ip4_wd33c93, run a command at a time as the reference model's
//      ScsiDisk (tools/scsi.py) runs them, with their blocks on a block port. Up to eight
//      targets share it; which IDs are present is the controller's input, and i_cdrom and
//      i_blocks give each one's kind and size.
//
//      Commands: TEST UNIT READY, REQUEST SENSE, INQUIRY, MODE SENSE(6), READ CAPACITY,
//      READ(6) and (10), WRITE(6) and (10), MODE SELECT(6) and (10) (data taken and
//      dropped), and START STOP, SEND DIAGNOSTIC, RESERVE, RELEASE, PREVENT ALLOW,
//      VERIFY, SYNCHRONIZE CACHE and FORMAT UNIT with no data. A LUN other than 0, a read
//      past the end, a write to a CD-ROM or any other command gives CHECK CONDITION and
//      sense data, which REQUEST SENSE returns once.
//
//      Exchange: i_start with the target, LUN and CDB (held until o_resp); o_resp with the
//      direction (0 none, 1 in, 2 out), the bytes the target has (in) or wants (out) and
//      the status. Data moves on the in or out stream (valid/ready). i_end says the
//      controller has taken or given all it will; the disk drops what is left of a block
//      it is reading, writes what it has of a block (reading the rest first), and answers
//      o_end_done.
//
//      Block port: o_blk_req with o_blk_we, the target and the block, held until
//      i_blk_ack; then 512 bytes in order, on i_blk_rvalid/o_blk_rready for a read or
//      o_blk_wvalid/i_blk_wready for a write.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module ip4_scsi_disk
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [63:0]  VENDOR     = "IADTM   ",          // INQUIRY vendor, 8 characters
    parameter logic [127:0] PRODUCT_HD = "IP4 DISK IMAGE  ",  // INQUIRY product, a disk
    parameter logic [127:0] PRODUCT_CD = "IP4 CDROM IMAGE ",  // INQUIRY product, a CD-ROM
    parameter logic [31:0]  REVISION   = "0001"               // INQUIRY revision
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Reset, active low, synchronous
    //------------------------------------------//---------------------------------------
    // Targets                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]    i_cdrom,              // Target n is a CD-ROM (read only)
    input  wire  [255:0]  i_blocks,             // Target n's size in blocks, [32n +: 32]
    //------------------------------------------//---------------------------------------
    // Exchange with the controller             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_start,              // A command (one clock)
    input  wire  [2:0]    i_id,                 // Its target...
    input  wire  [2:0]    i_lun,                // ... LUN ...
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [95:0]   i_cdb,                // ... and CDB, byte 0 in bits 95-88
    /* verilator lint_on UNUSEDSIGNAL */
    output logic          o_resp,               // The command is taken (one clock):
    output logic [1:0]    o_dir,                //   0 no data, 1 in, 2 out
    output logic [31:0]   o_len,                //   bytes it has (in) or wants (out)
    output logic [7:0]    o_status,             //   status: 0 GOOD, 2 CHECK CONDITION
    output logic          o_in_valid,           // In stream: a byte for the controller
    output logic [7:0]    o_in_data,
    input  wire           i_in_ready,
    input  wire           i_out_valid,          // Out stream: a byte from the controller
    input  wire  [7:0]    i_out_data,
    output logic          o_out_ready,
    input  wire           i_end,                // The controller is done (one clock)
    output logic          o_end_done,           // So is the disk (one clock)
    output logic          o_busy,               // A command is open
    //------------------------------------------//---------------------------------------
    // Block port                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_blk_req,            // A block wanted (held until i_blk_ack)
    output logic          o_blk_we,             // Write
    output logic [2:0]    o_blk_id,             // Target
    output logic [31:0]   o_blk_lba,            // Block
    input  wire           i_blk_ack,            // Taken
    input  wire           i_blk_rvalid,         // Read data, 512 bytes
    input  wire  [7:0]    i_blk_rdata,
    output logic          o_blk_rready,
    output logic          o_blk_wvalid,         // Write data, 512 bytes
    output logic [7:0]    o_blk_wdata,
    input  wire           i_blk_wready
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {
        T_IDLE, T_GEN, T_RREQ, T_RDAT, T_WRECV, T_WREQ, T_WDAT, T_MREQ, T_MDAT, T_DISC,
        T_WAITEND, T_DONE
    } state_t;
    localparam logic [1:0] G_SENSE = 2'd0, G_INQ = 2'd1, G_MODE = 2'd2, G_CAP = 2'd3;
    localparam logic [1:0] D_NONE = 2'd0, D_IN = 2'd1, D_OUT = 2'd2;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t      r_state;
    logic        r_endq;                        // i_end seen
    logic [2:0]  r_id;
    logic [31:0] r_lba;
    logic [16:0] r_nblk;                        // Blocks to read or write
    logic [16:0] r_bi;                          // Block being moved
    logic [8:0]  r_bc;                          // Byte within it
    logic [8:0]  r_k;                           // Write: bytes in the buffer
    logic        r_merge;                       // Write: the last block, read and merged
    logic [1:0]  r_gen;
    logic [5:0]  r_idx;                         // Generated data: next byte
    logic [5:0]  r_glen;                        // Generated data: bytes
    logic        r_g_cd, r_g_sv;
    logic [3:0]  r_g_key;
    logic [7:0]  r_g_asc;
    logic [31:0] r_g_blocks;
    // Sense, per target
    logic [7:0]  r_sv;
    logic [3:0]  r_key [0:7];
    logic [7:0]  r_asc [0:7];
    // Write buffer
    logic [7:0]  r_buf [0:511];
    logic [7:0]  r_wq;                          // Buffer read data
    logic        r_wv;                          // r_wq is a byte to send
    logic [8:0]  r_wi;                          // Index of r_wq

    //-----------------------------------------------------------------------------------
    // Command decode
    //-----------------------------------------------------------------------------------
    wire [7:0]  c0 = i_cdb[95:88];
    /* verilator lint_off UNUSEDSIGNAL */
    wire [7:0]  c1 = i_cdb[87:80];
    /* verilator lint_on UNUSEDSIGNAL */
    wire [7:0]  c2 = i_cdb[79:72];
    wire [7:0]  c3 = i_cdb[71:64];
    wire [7:0]  c4 = i_cdb[63:56];
    wire [7:0]  c5 = i_cdb[55:48];
    wire [7:0]  c7 = i_cdb[39:32];
    wire [7:0]  c8 = i_cdb[31:24];
    wire [31:0] w_blocks = i_blocks[32*i_id +: 32];
    wire        w_cd     = i_cdrom[i_id];
    wire [31:0] w_lba    = (c0 == 8'h08 || c0 == 8'h0A) ? {11'd0, c1[4:0], c2, c3} : {c2, c3, c4, c5};
    wire [16:0] w_n      = (c0 == 8'h08 || c0 == 8'h0A) ? ((c4 == 8'd0) ? 17'd256 : {9'd0, c4})
                                                        : {1'b0, c7, c8};
    wire [32:0] w_end    = {1'b0, w_lba} + {16'd0, w_n};
    wire [7:0]  w_alloc  = (c0 == 8'h03 && c4 == 8'd0) ? 8'd4 : c4;   // REQUEST SENSE: 0 means 4

    logic [1:0]  d_dir;
    logic [31:0] d_len;
    state_t      d_mode;                        // The state after o_resp
    logic [1:0]  d_gen;
    logic [5:0]  d_glen;
    logic        d_check;
    logic [3:0]  d_key;
    logic [7:0]  d_asc;

    function automatic logic [5:0] min_len(input logic [7:0] a, input logic [5:0] most);
        min_len = (a > {2'b00, most}) ? most : a[5:0];
    endfunction

    always_comb begin : p_decode
        d_dir   = D_NONE;
        d_len   = 32'd0;
        d_mode  = T_WAITEND;
        d_gen   = G_SENSE;
        d_glen  = 6'd0;
        d_check = 1'b0;
        d_key   = 4'h0;
        d_asc   = 8'h00;
        if (i_lun != 3'd0) begin
            d_check = 1'b1; d_key = 4'h5; d_asc = 8'h25;    // logical unit not supported
        end else begin
            case (c0)
                8'h00, 8'h1B, 8'h1D, 8'h16, 8'h17, 8'h1E, 8'h2B, 8'h35, 8'h04: ;
                8'h03: begin d_dir = D_IN; d_mode = T_GEN; d_gen = G_SENSE; d_glen = min_len(w_alloc, 6'd18); end
                8'h12: begin d_dir = D_IN; d_mode = T_GEN; d_gen = G_INQ;   d_glen = min_len(c4, 6'd36); end
                8'h1A: begin d_dir = D_IN; d_mode = T_GEN; d_gen = G_MODE;  d_glen = min_len(c4, 6'd12); end
                8'h25: begin d_dir = D_IN; d_mode = T_GEN; d_gen = G_CAP;   d_glen = 6'd8; end
                8'h08, 8'h28:
                    if (w_end > {1'b0, w_blocks}) begin
                        d_check = 1'b1; d_key = 4'h5; d_asc = 8'h21; // LBA out of range
                    end else begin
                        d_dir  = D_IN;
                        d_mode = (w_n == 17'd0) ? T_WAITEND : T_RREQ;
                        d_len  = {6'd0, w_n, 9'd0};
                    end
                8'h0A, 8'h2A:
                    if (w_cd) begin
                        d_check = 1'b1; d_key = 4'h7; d_asc = 8'h27; // write protected
                    end else begin
                        d_dir  = D_OUT;
                        d_mode = T_WRECV;
                        d_len  = {6'd0, w_n, 9'd0};
                    end
                8'h15: begin d_dir = D_OUT; d_mode = T_DISC; d_len = {24'd0, c4}; end
                8'h55: begin d_dir = D_OUT; d_mode = T_DISC; d_len = {16'd0, c7, c8}; end
                default: begin d_check = 1'b1; d_key = 4'h5; d_asc = 8'h20; end  // invalid opcode
            endcase
        end
        if (d_dir == D_IN && d_mode == T_GEN) d_len = {26'd0, d_glen};
    end : p_decode

    //-----------------------------------------------------------------------------------
    // Generated data
    //-----------------------------------------------------------------------------------
    logic [7:0]  g_byte;
    wire  [31:0] w_last = r_g_blocks - 32'd1;
    wire         w_big  = (r_g_blocks[31:24] != 8'd0);

    always_comb begin : p_gen
        g_byte = 8'h00;
        case (r_gen)
            G_SENSE:
                case (r_idx)
                    6'd0:  g_byte = r_g_sv ? 8'h70 : 8'h00;
                    6'd2:  g_byte = {4'h0, r_g_key};
                    6'd7:  g_byte = r_g_sv ? 8'd10 : 8'h00;
                    6'd12: g_byte = r_g_asc;
                    default: ;
                endcase
            G_INQ:
                if (r_idx == 6'd0)       g_byte = r_g_cd ? 8'h05 : 8'h00;
                else if (r_idx == 6'd1)  g_byte = r_g_cd ? 8'h80 : 8'h00;
                else if (r_idx == 6'd2 || r_idx == 6'd3) g_byte = 8'h01;
                else if (r_idx == 6'd4)  g_byte = 8'd31;
                else if (r_idx >= 6'd8 && r_idx < 6'd16)  g_byte = VENDOR[8*(15 - r_idx) +: 8];
                else if (r_idx >= 6'd16 && r_idx < 6'd32)
                    g_byte = r_g_cd ? PRODUCT_CD[8*(31 - r_idx) +: 8] : PRODUCT_HD[8*(31 - r_idx) +: 8];
                else if (r_idx >= 6'd32 && r_idx < 6'd36) g_byte = REVISION[8*(35 - r_idx) +: 8];
            G_MODE:
                case (r_idx)
                    6'd0:  g_byte = 8'd11;
                    6'd3:  g_byte = 8'd8;
                    6'd5:  g_byte = w_big ? 8'hFF : r_g_blocks[23:16];
                    6'd6:  g_byte = w_big ? 8'hFF : r_g_blocks[15:8];
                    6'd7:  g_byte = w_big ? 8'hFF : r_g_blocks[7:0];
                    6'd10: g_byte = 8'h02;
                    default: ;
                endcase
            default:                                            // G_CAP
                case (r_idx)
                    6'd0: g_byte = w_last[31:24];
                    6'd1: g_byte = w_last[23:16];
                    6'd2: g_byte = w_last[15:8];
                    6'd3: g_byte = w_last[7:0];
                    6'd6: g_byte = 8'h02;
                    default: ;
                endcase
        endcase
    end : p_gen

    //-----------------------------------------------------------------------------------
    // Streams and the block port
    //-----------------------------------------------------------------------------------
    always_comb begin : p_io
        o_in_valid   = 1'b0;
        o_in_data    = g_byte;
        o_out_ready  = 1'b0;
        o_blk_req    = 1'b0;
        o_blk_we     = 1'b0;
        o_blk_rready = 1'b0;
        case (r_state)
            T_GEN:   o_in_valid = (r_idx < r_glen);
            T_RREQ:  o_blk_req = 1'b1;
            T_RDAT: begin
                o_in_valid   = i_blk_rvalid && !r_endq;
                o_in_data    = i_blk_rdata;
                o_blk_rready = r_endq || i_in_ready;
            end
            T_WRECV: o_out_ready = 1'b1;
            T_DISC:  o_out_ready = 1'b1;
            T_WREQ:  begin o_blk_req = 1'b1; o_blk_we = 1'b1; end
            T_MREQ:  o_blk_req = 1'b1;
            T_MDAT:  o_blk_rready = 1'b1;
            default: ;
        endcase
    end : p_io

    assign o_blk_id     = r_id;
    assign o_blk_lba    = r_lba + {15'd0, r_bi};
    assign o_blk_wvalid = (r_state == T_WDAT) && r_wv;
    assign o_blk_wdata  = r_wq;
    assign o_busy       = (r_state != T_IDLE);

    // The buffer: written from the out stream or the merge read, read toward the block port
    wire       w_wsend   = (r_state == T_WDAT) && r_wv && i_blk_wready;
    wire [8:0] w_raddr   = w_wsend ? r_wi + 9'd1 : r_wi;
    wire       w_buf_we  = ((r_state == T_WRECV) && i_out_valid) ||
                           ((r_state == T_MDAT) && i_blk_rvalid && (r_bc >= r_k));
    wire [8:0] w_buf_wa  = (r_state == T_WRECV) ? r_k : r_bc;
    wire [7:0] w_buf_wd  = (r_state == T_WRECV) ? i_out_data : i_blk_rdata;

    always_ff @(posedge i_clk) begin : p_buf
        if (w_buf_we) r_buf[w_buf_wa] <= w_buf_wd;
        r_wq <= r_buf[w_raddr];
    end : p_buf

    //-----------------------------------------------------------------------------------
    // Control
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : p_ctl
        if (!i_rst_n) begin
            r_state    <= T_IDLE;
            r_endq     <= 1'b0;
            r_id       <= '0;
            r_lba      <= '0;
            r_nblk     <= '0;
            r_bi       <= '0;
            r_bc       <= '0;
            r_k        <= '0;
            r_merge    <= 1'b0;
            r_gen      <= G_SENSE;
            r_idx      <= '0;
            r_glen     <= '0;
            r_g_cd     <= 1'b0;
            r_g_sv     <= 1'b0;
            r_g_key    <= '0;
            r_g_asc    <= '0;
            r_g_blocks <= '0;
            r_sv       <= '0;
            for (int t = 0; t < 8; t++) begin
                r_key[t] <= '0;
                r_asc[t] <= '0;
            end
            r_wv       <= 1'b0;
            r_wi       <= '0;
            o_resp     <= 1'b0;
            o_dir      <= '0;
            o_len      <= '0;
            o_status   <= '0;
            o_end_done <= 1'b0;
        end else begin
            o_resp     <= 1'b0;
            o_end_done <= 1'b0;
            if (i_end) r_endq <= 1'b1;

            case (r_state)
                T_IDLE:
                    if (i_start) begin
                        r_state    <= d_mode;
                        r_id       <= i_id;
                        r_lba      <= w_lba;
                        r_nblk     <= w_n;
                        r_bi       <= '0;
                        r_bc       <= '0;
                        r_k        <= '0;
                        r_merge    <= 1'b0;
                        r_gen      <= d_gen;
                        r_idx      <= '0;
                        r_glen     <= d_glen;
                        r_g_cd     <= w_cd;
                        r_g_blocks <= w_blocks;
                        r_g_sv     <= r_sv[i_id];
                        r_g_key    <= r_key[i_id];
                        r_g_asc    <= r_asc[i_id];
                        o_resp     <= 1'b1;
                        o_dir      <= d_dir;
                        o_len      <= d_len;
                        o_status   <= d_check ? 8'h02 : 8'h00;
                        if (d_check) begin
                            r_sv[i_id]  <= 1'b1;
                            r_key[i_id] <= d_key;
                            r_asc[i_id] <= d_asc;
                        end else if (i_lun == 3'd0 && c0 == 8'h03) begin   // sense given once
                            r_sv[i_id]  <= 1'b0;
                            r_key[i_id] <= 4'h0;
                            r_asc[i_id] <= 8'h00;
                        end
                    end
                T_GEN: begin
                    if (o_in_valid && i_in_ready) r_idx <= r_idx + 6'd1;
                    if (r_endq) r_state <= T_DONE;
                end
                T_RREQ:
                    if (i_blk_ack) begin
                        r_state <= T_RDAT;
                        r_bc    <= '0;
                    end
                T_RDAT:
                    if (i_blk_rvalid && o_blk_rready) begin
                        r_bc <= r_bc + 9'd1;
                        if (r_bc == 9'd511) begin
                            r_bi <= r_bi + 17'd1;
                            if (r_endq)                        r_state <= T_DONE;
                            else if (r_bi + 17'd1 == r_nblk)   r_state <= T_WAITEND;
                            else                               r_state <= T_RREQ;
                        end
                    end
                T_WRECV:
                    if (i_out_valid) begin
                        r_k <= r_k + 9'd1;
                        if (r_k == 9'd511) r_state <= T_WREQ;
                    end else if (r_endq) begin
                        r_state <= (r_k == 9'd0) ? T_DONE : T_MREQ;
                    end
                T_WREQ:
                    if (i_blk_ack) begin
                        r_state <= T_WDAT;
                        r_wi    <= '0;
                        r_wv    <= 1'b0;
                    end
                T_WDAT:
                    if (!r_wv) begin
                        r_wv <= 1'b1;                           // r_wq now holds byte 0
                    end else if (i_blk_wready) begin
                        r_wi <= r_wi + 9'd1;
                        if (r_wi == 9'd511) begin
                            r_wv    <= 1'b0;
                            r_bi    <= r_bi + 17'd1;
                            r_k     <= '0;
                            r_state <= r_merge ? T_DONE : T_WRECV;
                        end
                    end
                T_MREQ:
                    if (i_blk_ack) begin
                        r_state <= T_MDAT;
                        r_bc    <= '0;
                    end
                T_MDAT:
                    if (i_blk_rvalid) begin
                        r_bc <= r_bc + 9'd1;
                        if (r_bc == 9'd511) begin
                            r_merge <= 1'b1;
                            r_state <= T_WREQ;
                        end
                    end
                T_DISC, T_WAITEND:
                    if (r_endq) r_state <= T_DONE;
                default: begin                                  // T_DONE
                    o_end_done <= 1'b1;
                    r_endq     <= 1'b0;
                    r_state    <= T_IDLE;
                end
            endcase
        end
    end : p_ctl

endmodule : ip4_scsi_disk
`default_nettype wire
