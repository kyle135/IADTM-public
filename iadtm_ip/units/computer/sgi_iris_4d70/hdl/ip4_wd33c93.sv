//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_wd33c93.sv
//  Module:      ip4_wd33c93
//  Description:
//      The WD33C93 SCSI controller as the IP4 board's software sees it, a SCSI command at
//      a time, after the reference model (tools/scsi.py, class Wd33c93, which follows
//      MAME's wd33c9x.cpp). There is no SCSI bus: a Select-and-Transfer runs its command on
//      ip4_scsi_disk and moves the data through the board's DMA (a byte at a time) or the
//      Data register (polled), then leaves the count, target status, command phase 0x60
//      and a 0x16 interrupt as the chip does.
//
//      Host side: i_a = 0 is the address register (write) and auxiliary status (read),
//      i_a = 1 the register it selects, with auto-increment except on Command, Data and
//      Auxiliary Status. Own ID reads back what was written (the CDB size); the Reset
//      command copies it in. Registers 0x1A-0x1E read 0xFF. Each interrupt has its status
//      in a queue of four (a status equal to the last one queued is dropped); reading
//      SCSI Status takes the next.
//
//      Commands: Reset, Abort, Assert ATN and Negate ACK (nothing), Disconnect, Select
//      (with ATN) (a service-required interrupt in the first phase, or a time-out), Select
//      (with ATN) and Transfer, Set IDI. Transfer Info and the rest are invalid (LCI and
//      0x40), as in the model. A command written while one is still running is ignored.
//
//      i_mreset (the board's SCSI reset) and i_rst_n reset the chip; it comes out with a
//      reset interrupt (status 0x00). o_busy is high while it has work of its own to do,
//      not while it waits for the host.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module ip4_wd33c93
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Reset, active low, synchronous
    input  wire           i_mreset,             // Master reset (held)
    //------------------------------------------//---------------------------------------
    // Host                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rd,                 // Read strobe (one clock)
    input  wire           i_wr,                 // Write strobe (one clock)
    input  wire           i_a,                  // 0 address / auxiliary status, 1 register
    input  wire  [7:0]    i_wdat,               // Write data
    output logic [7:0]    o_rdat,               // Read data (before the read's effects)
    output logic          o_irq,                // INTRQ
    output logic          o_busy,               // Working on its own
    //------------------------------------------//---------------------------------------
    // Targets                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]    i_present,            // Target n answers selection
    output logic          o_t_start,            // See ip4_scsi_disk
    output logic [2:0]    o_t_id,
    output logic [2:0]    o_t_lun,
    output logic [95:0]   o_t_cdb,
    input  wire           i_t_resp,
    input  wire  [1:0]    i_t_dir,
    input  wire  [31:0]   i_t_len,
    input  wire  [7:0]    i_t_status,
    input  wire           i_t_in_valid,
    input  wire  [7:0]    i_t_in_data,
    output logic          o_t_in_ready,
    output logic          o_t_out_valid,
    output logic [7:0]    o_t_out_data,
    input  wire           i_t_out_ready,
    output logic          o_t_end,
    input  wire           i_t_end_done,
    //------------------------------------------//---------------------------------------
    // DMA, a byte at a time                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_drq,                // A byte to move (held until i_drq_ack)
    output logic          o_drq_we,             // To memory
    output logic [7:0]    o_drq_wdat,           // The byte, to memory
    input  wire           i_drq_ack,            // Moved
    input  wire  [7:0]    i_drq_rdat            // The byte, from memory
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [4:0] R_OWN_ID = 5'h00, R_CONTROL = 5'h01, R_CDB1 = 5'h03,
                           R_TARGET_LUN = 5'h0F, R_PHASE = 5'h10, R_COUNT_MSB = 5'h12,
                           R_COUNT_MID = 5'h13, R_COUNT_LSB = 5'h14, R_DEST_ID = 5'h15,
                           R_STATUS = 5'h17, R_COMMAND = 5'h18, R_DATA = 5'h19, R_AUX = 5'h1F;
    localparam logic [7:0] ST_RESET = 8'h00, ST_RESET_EAF = 8'h01, ST_SEL_XFER = 8'h16,
                           ST_INVALID = 8'h40, ST_SEL_TIMEOUT = 8'h42;
    localparam logic [1:0] D_IN = 2'd1, D_OUT = 2'd2;

    typedef enum logic [3:0] {
        C_IDLE, C_START, C_IN_GET, C_IN_DMA, C_IN_POLL, C_OUT_DMA, C_OUT_PUT, C_OUT_POLL,
        C_END, C_FIN
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t      r_state;
    logic [7:0]  r_reg [0:31];                  // 0x01-0x16 and 0x17 (status), 0x18 (command)
    /* verilator lint_off UNUSEDSIGNAL */
    logic [7:0]  r_own;                         // Own ID as the Reset command set it (EAF used)
    /* verilator lint_on UNUSEDSIGNAL */
    logic [7:0]  r_cmdlen;                      // Own ID as written (the CDB size)
    logic [4:0]  r_addr;
    logic        r_int, r_lci, r_bsy;
    logic [7:0]  r_q [0:3];                     // Interrupt statuses waiting
    logic [2:0]  r_qcnt;
    logic        r_dma;                         // The command moves data by DMA
    logic [23:0] r_n;                           // Its transfer count
    logic [31:0] r_total;                       // Bytes to move
    logic [31:0] r_moved;
    logic [23:0] r_rem;                         // Count left at the end
    logic [7:0]  r_byte;                        // The byte in hand
    logic [7:0]  r_tstatus;                     // The target's status, shown at the end

    wire         w_dbr = (r_state == C_IN_POLL) || (r_state == C_OUT_POLL);
    wire  [7:0]  w_aux = {r_int, r_lci, r_bsy, 4'b0000, w_dbr};
    wire  [2:0]  w_id  = r_reg[R_DEST_ID][2:0];
    wire  [23:0] w_n   = {r_reg[R_COUNT_MSB], r_reg[R_COUNT_MID], r_reg[R_COUNT_LSB]};

    // CDB size: by group code, or Own ID's low bits with EAF
    logic [3:0] w_cdb_len;
    always_comb begin : p_cdb_len
        case (r_reg[R_CDB1][7:5])
            3'd1, 3'd2: w_cdb_len = 4'd10;
            3'd5:       w_cdb_len = 4'd12;
            default:    w_cdb_len = 4'd6;
        endcase
        if (r_own[3] && r_cmdlen[3:0] != 4'd0) w_cdb_len = r_cmdlen[3:0];
    end : p_cdb_len

    always_comb begin : p_cdb
        for (int i = 0; i < 12; i++)
            o_t_cdb[95 - 8*i -: 8] = (i < {28'd0, w_cdb_len}) ? r_reg[3 + i] : 8'h00;  // CDB_1 = 0x03
    end : p_cdb

    assign o_t_id   = w_id;
    assign o_t_lun  = r_reg[R_TARGET_LUN][7] ? r_reg[R_TARGET_LUN][2:0] : 3'd0;

    //-----------------------------------------------------------------------------------
    // Host reads
    //-----------------------------------------------------------------------------------
    always_comb begin : p_rdat
        if (!i_a)                       o_rdat = w_aux;
        else if (r_addr == R_OWN_ID)    o_rdat = r_cmdlen;
        else if (r_addr == R_DATA)      o_rdat = (r_state == C_IN_POLL) ? r_byte : 8'h00;
        else if (r_addr == R_AUX)       o_rdat = w_aux;
        else if (r_addr >= 5'h1A)       o_rdat = 8'hFF;
        else                            o_rdat = r_reg[r_addr];
    end : p_rdat

    assign o_irq         = r_int;
    assign o_busy        = !(r_state == C_IDLE || r_state == C_IN_POLL || r_state == C_OUT_POLL) ||
                           (!r_int && r_qcnt != 3'd0) || i_mreset;
    assign o_t_in_ready  = (r_state == C_IN_GET);
    assign o_t_out_valid = (r_state == C_OUT_PUT);
    assign o_t_out_data  = r_byte;
    assign o_drq         = (r_state == C_IN_DMA) || (r_state == C_OUT_DMA);
    assign o_drq_we      = (r_state == C_IN_DMA);
    assign o_drq_wdat    = r_byte;

    //-----------------------------------------------------------------------------------
    // Control
    //-----------------------------------------------------------------------------------
    // Work values for one clock: the interrupt status to push, and the flags after this
    // clock's changes, before the queue moves.
    logic        v_push;
    logic [7:0]  v_push_st;
    logic        v_int, v_bsy, v_drop;
    logic [2:0]  v_cnt;
    logic [7:0]  v_q [0:3];
    logic [7:0]  v_st;
    wire         w_data_rd = i_rd && i_a && (r_addr == R_DATA);
    wire         w_data_wr = i_wr && i_a && (r_addr == R_DATA);
    wire         w_cmd_wr  = i_wr && i_a && (r_addr == R_COMMAND);
    wire  [6:0]  w_cc      = i_wdat[6:0];

    /* verilator lint_off BLKSEQ */
    always_ff @(posedge i_clk) begin : p_ctl
        if (!i_rst_n || i_mreset) begin
            r_state  <= C_IDLE;
            for (int r = 0; r < 32; r++) r_reg[r] <= 8'h00;
            r_reg[R_STATUS] <= ST_RESET;                // the reset interrupt, taken at once
            r_own    <= '0;
            r_cmdlen <= '0;
            r_addr   <= '0;
            r_int    <= 1'b1;
            r_lci    <= 1'b0;
            r_bsy    <= 1'b0;
            for (int k = 0; k < 4; k++) r_q[k] <= 8'h00;
            r_qcnt   <= '0;
            r_dma    <= 1'b0;
            r_n      <= '0;
            r_total  <= '0;
            r_moved  <= '0;
            r_rem    <= '0;
            r_byte   <= '0;
            r_tstatus <= '0;
            o_t_start <= 1'b0;
            o_t_end   <= 1'b0;
        end else begin
            v_push    = 1'b0;
            v_push_st = 8'h00;
            v_int     = r_int;
            v_bsy     = r_bsy;
            v_drop    = 1'b0;
            o_t_start <= 1'b0;
            o_t_end   <= 1'b0;

            //---------------------------------------------------------------------------
            // Host access
            //---------------------------------------------------------------------------
            if (i_wr && !i_a) r_addr <= i_wdat[4:0];
            if (i_wr && i_a) begin
                if (r_addr == R_STATUS || r_addr == R_AUX || r_addr >= 5'h1A || r_addr == R_DATA) begin
                    // read-only, or the Data register (below): no increment
                end else if (r_addr == R_COMMAND) begin
                    if (r_state == C_IDLE) r_reg[R_COMMAND] <= i_wdat;
                end else begin
                    if (r_addr == R_OWN_ID) r_cmdlen <= i_wdat;
                    else                    r_reg[r_addr] <= i_wdat;
                    r_addr <= r_addr + 5'd1;
                end
            end
            if (i_rd && i_a) begin
                if (r_addr == R_STATUS) v_int = 1'b0;
                if (r_addr != R_COMMAND && r_addr != R_AUX && r_addr != R_DATA)
                    r_addr <= r_addr + 5'd1;
            end

            //---------------------------------------------------------------------------
            // Commands
            //---------------------------------------------------------------------------
            case (r_state)
                C_IDLE:
                    if (w_cmd_wr) begin
                        case (w_cc)
                            7'h00: begin                            // Reset
                                r_own <= r_cmdlen;
                                for (int r = 1; r <= 5'h15; r++) r_reg[r] <= 8'h00;
                                r_reg[R_COMMAND] <= 8'h00;
                                v_drop    = 1'b1;
                                v_int     = 1'b0;
                                v_push    = 1'b1;
                                v_push_st = r_cmdlen[3] ? ST_RESET_EAF : ST_RESET;
                            end
                            7'h01: begin                            // Abort
                                v_push    = 1'b1;
                                v_push_st = r_own[3] ? ST_RESET_EAF : ST_RESET;
                            end
                            7'h02, 7'h03: ;                         // Assert ATN, Negate ACK
                            7'h04: v_bsy = 1'b0;                    // Disconnect
                            7'h06, 7'h07: begin                     // Select (with ATN)
                                v_push    = 1'b1;
                                v_push_st = !i_present[w_id] ? ST_SEL_TIMEOUT
                                          : (w_cc == 7'h06) ? 8'h8E : 8'h8A;  // MSG OUT / COMMAND
                            end
                            7'h08, 7'h09:                           // Select (with ATN) and Transfer
                                if (!i_present[w_id]) begin
                                    r_reg[R_PHASE] <= 8'h00;
                                    v_push    = 1'b1;
                                    v_push_st = ST_SEL_TIMEOUT;
                                end else begin
                                    v_bsy = 1'b1;
                                    r_reg[R_PHASE] <= 8'h30 + {4'd0, w_cdb_len};
                                    r_dma     <= (r_reg[R_CONTROL][7:5] != 3'd0);
                                    r_n       <= i_wdat[7] ? 24'd1 : w_n;
                                    r_moved   <= '0;
                                    o_t_start <= 1'b1;
                                    r_state   <= C_START;
                                end
                            7'h0F: r_reg[R_CONTROL] <= r_reg[R_CONTROL] | 8'h04;   // Set IDI
                            default: begin                          // invalid here
                                r_lci     <= 1'b1;
                                v_push    = 1'b1;
                                v_push_st = ST_INVALID;
                            end
                        endcase
                    end
                C_START:
                    if (i_t_resp) begin
                        r_total <= ({8'd0, r_n} != 32'd0 && i_t_len > {8'd0, r_n}) ? {8'd0, r_n} : i_t_len;
                        r_rem   <= ({8'd0, r_n} > i_t_len) ? r_n - i_t_len[23:0] : 24'd0;
                        r_tstatus <= i_t_status;
                        if (i_t_dir == D_IN && i_t_len != 32'd0)
                            r_state <= C_IN_GET;
                        else if (i_t_dir == D_OUT && !r_dma)        // polled: DBR even for none
                            r_state <= C_OUT_POLL;
                        else if (i_t_dir == D_OUT && i_t_len != 32'd0)
                            r_state <= C_OUT_DMA;
                        else begin
                            r_state <= C_END;
                            o_t_end <= 1'b1;
                        end
                    end
                C_IN_GET:
                    if (i_t_in_valid) begin
                        r_byte  <= i_t_in_data;
                        r_moved <= r_moved + 32'd1;
                        r_state <= r_dma ? C_IN_DMA : C_IN_POLL;
                    end
                C_IN_DMA:
                    if (i_drq_ack) begin
                        if (r_moved == r_total) begin
                            r_state <= C_END;
                            o_t_end <= 1'b1;
                        end else begin
                            r_state <= C_IN_GET;
                        end
                    end
                C_IN_POLL:
                    if (w_data_rd) begin
                        if (r_moved == r_total) begin
                            r_state <= C_END;
                            o_t_end <= 1'b1;
                        end else begin
                            r_state <= C_IN_GET;
                        end
                    end
                C_OUT_DMA:
                    if (i_drq_ack) begin
                        r_byte  <= i_drq_rdat;
                        r_state <= C_OUT_PUT;
                    end
                C_OUT_PUT:
                    if (i_t_out_ready) begin
                        r_moved <= r_moved + 32'd1;
                        if (r_moved + 32'd1 == r_total) begin
                            r_state <= C_END;
                            o_t_end <= 1'b1;
                        end else begin
                            r_state <= r_dma ? C_OUT_DMA : C_OUT_POLL;
                        end
                    end
                C_OUT_POLL:
                    if (w_data_wr) begin
                        if (r_moved < r_total) begin
                            r_byte  <= i_wdat;
                            r_state <= C_OUT_PUT;
                        end else begin
                            r_state <= C_END;
                            o_t_end <= 1'b1;
                        end
                    end else if (w_data_rd && r_moved >= r_total) begin
                        r_state <= C_END;
                        o_t_end <= 1'b1;
                    end
                C_END:
                    if (i_t_end_done) r_state <= C_FIN;
                default: begin                                      // C_FIN
                    {r_reg[R_COUNT_MSB], r_reg[R_COUNT_MID], r_reg[R_COUNT_LSB]} <= r_rem;
                    r_reg[R_PHASE] <= 8'h60;
                    r_reg[R_TARGET_LUN] <= r_tstatus;
                    v_bsy     = 1'b0;
                    v_push    = 1'b1;
                    v_push_st = ST_SEL_XFER;
                    r_state   <= C_IDLE;
                end
            endcase

            //---------------------------------------------------------------------------
            // Interrupt queue: take the next status if none is shown, then add the new one
            //---------------------------------------------------------------------------
            v_cnt = v_drop ? 3'd0 : r_qcnt;
            for (int k = 0; k < 4; k++) v_q[k] = r_q[k];
            v_st = r_reg[R_STATUS];
            if (!v_int && v_cnt != 3'd0) begin
                v_st  = v_q[0];
                v_int = 1'b1;
                v_bsy = 1'b0;
                for (int k = 0; k < 3; k++) v_q[k] = v_q[k + 1];
                v_cnt = v_cnt - 3'd1;
            end
            if (v_push) begin
                if (v_cnt != 3'd0 && v_q[v_cnt[1:0] - 2'd1] == v_push_st) begin
                    // the same status as the last queued: dropped
                end else if (!v_int) begin
                    v_st  = v_push_st;
                    v_int = 1'b1;
                    v_bsy = 1'b0;
                end else if (v_cnt != 3'd4) begin
                    v_q[v_cnt[1:0]] = v_push_st;
                    v_cnt      = v_cnt + 3'd1;
                end
            end
            r_reg[R_STATUS] <= v_st;
            r_int  <= v_int;
            r_bsy  <= v_bsy;
            r_qcnt <= v_cnt;
            for (int k = 0; k < 4; k++) r_q[k] <= v_q[k];
        end
    end : p_ctl
    /* verilator lint_on BLKSEQ */

endmodule : ip4_wd33c93
`default_nettype wire
