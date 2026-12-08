//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sdram_model.sv
//  Module:      sdram_model
//  Target:      QMTECH Cyclone IV GX EP4CGX150 board SDRAM controller benches
//
//  Description:
//      Behavioral x16 SDR SDRAM with protocol and timing checks, for the board's
//      controller benches. It latches commands on the rising edge of clk (the
//      controller's o_sd_clk) and keeps a word memory, keyed by the controller's
//      halfword address {bank, row, column}; a word never written reads as
//      init_word(address).
//
//      Mode register: CAS latency 2 or 3 (A[6:4]), burst length 1, 2, 4 or 8 (A[2:0]),
//      sequential bursts (A3 = 0) and burst writes (A9 = 0). A burst covers the
//      burst-length-aligned block of columns that holds the column address, starting at
//      that column and wrapping within the block. Write beat k is latched with DQM on the
//      k-th edge from the WRITE; read beat k is driven from T_AC_NS after edge
//      CL - 1 + k (counted from the READ) until T_OH_NS after the next edge, and the
//      bus carries the inverted word outside those windows, so a controller that
//      captures in the wrong cycle reads wrong data.
//
//      Each of these counts as a violation (n_viol):
//        - a command before T_PU_NS of stable clock with CKE high, an ACTIVE, READ or
//          WRITE before LOAD MODE, LOAD MODE before two AUTO REFRESHes, or an
//          unsupported mode (interleaved, single-write, CL other than 2/3, BL > 8);
//        - ACTIVE to an open bank, or before tRP (after a precharge, including an auto
//          precharge) or tRC (after the bank's last ACTIVE);
//        - READ/WRITE to a closed bank, before tRCD, or while a burst is in progress,
//          except a READ exactly BL clocks after the READ before it (a seamless read:
//          its beats follow the earlier ones with no gap, as on a real SDRAM; FEAT-043);
//        - PRECHARGE before tRAS or before tWR after the last write beat;
//        - REFRESH or LOAD MODE with a bank open or precharging;
//        - any command during tRFC or tMRD, and BURST TERMINATE;
//        - a write beat with an unmasked byte that the controller does not drive (ctl_oe),
//          and the controller driving DQ while the model does.
//      Auto precharge starts after the burst (reads: BL clocks after the READ; writes:
//      tWR after the last beat), and not before tRAS.
//
//  Date:        2026-10-27
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sdram_model
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int  BANK_BITS = 2,           // bank address width
    parameter int  ROW_BITS  = 13,          // row address width
    parameter int  COL_BITS  = 10,          // column address width
    parameter real T_RCD_NS  = 20.0,        // ACTIVE to READ/WRITE
    parameter real T_RP_NS   = 20.0,        // PRECHARGE to ACTIVE
    parameter real T_RAS_NS  = 42.0,        // ACTIVE to PRECHARGE
    parameter real T_RC_NS   = 60.0,        // ACTIVE to ACTIVE, same bank
    parameter real T_RFC_NS  = 66.0,        // AUTO REFRESH to the next command
    parameter real T_WR_NS   = 14.0,        // last write beat to PRECHARGE
    parameter int  T_MRD_CK  = 2,           // LOAD MODE to the next command [clocks]
    parameter real T_PU_NS   = 100_000.0,   // stable clock with CKE high before the first command
    parameter real T_AC_NS   = 6.0,         // read data valid after the clock edge
    parameter real T_OH_NS   = 2.7,         // read data held after the next clock edge
    parameter string NAME    = "sdram"      // message prefix
)  (//--------------------------------------//-------------------------------------------
    // Ports                                // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire                 clk,        // SDRAM clock (controller o_sd_clk)
    input  wire                 cke,        // clock enable
    input  wire                 cs_n,       // chip select
    input  wire                 ras_n,      // row address strobe
    input  wire                 cas_n,      // column address strobe
    input  wire                 we_n,       // write enable
    input  wire                 ldqm,       // DQ[7:0] mask
    input  wire                 udqm,       // DQ[15:8] mask
    input  wire [BANK_BITS-1:0] ba,         // bank address
    input  wire [12:0]          a,          // address
    input  wire [15:0]          dq_in,      // DQ bus
    input  wire                 ctl_oe,     // the controller drives DQ
    output logic [15:0]         dq_out,     // read data
    output logic                dq_oe,      // the model drives DQ
    output int                  n_viol,     // violations
    output int                  n_act,      // ACTIVE commands
    output int                  n_read,     // READ commands
    output int                  n_write,    // WRITE commands
    output int                  n_ref,      // AUTO REFRESH commands after LOAD MODE
    output int                  n_wbeat     // write beats with a byte written
);
    localparam int  NB  = 1 << BANK_BITS;
    localparam real EPS = 0.001;

    // Initial memory contents (the benches use the same function)
    function automatic logic [15:0] init_word(input longint unsigned adr);
        return 16'((adr * 64'h9E37) ^ (adr >> 7) ^ 64'h5A3C);
    endfunction

    logic [15:0] mem [longint unsigned];

    function automatic logic [15:0] rd_word(input longint unsigned adr);
        return mem.exists(adr) ? mem[adr] : init_word(adr);
    endfunction

    function automatic longint unsigned key(input int b, input int r, input int c);
        return (longint'(b) << (ROW_BITS + COL_BITS)) | (longint'(r) << COL_BITS) | longint'(c);
    endfunction

    task automatic violation(input string what);
        n_viol++;
        if (n_viol <= 10) $display("[VIOL] %s: %s @%0t", NAME, what, $realtime);
    endtask

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    int      bl = 0, cl = 0;                // mode register (0 = not loaded)
    int      n_init_ref = 0;                // AUTO REFRESHes before LOAD MODE
    bit      started = 1'b0;                // a command has been issued
    realtime t_cke = -1.0;                  // CKE high since
    realtime t_ok = 0.0;                    // no command before this (tRFC, tMRD)
    realtime t_prev = -1.0, tck = 0.0;      // previous edge, clock period
    longint  n_edge = 0;                    // rising edges since time 0

    bit      b_open [NB];                   // bank open
    int      b_row  [NB];
    realtime b_t_act  [NB];                 // last ACTIVE
    realtime b_t_idle [NB];                 // precharged (ACTIVE allowed) from this time
    realtime b_t_wr   [NB];                 // last write beat
    bit      b_acted  [NB];

    // Burst in progress
    longint  burst_end = -1;                // last edge of the data phase in progress
    // Write burst
    int      wr_left = 0, wr_k = 0, wr_bank = 0, wr_row = 0, wr_col = 0;
    // Read burst: beats launched at edges rd_launch .. rd_launch + bl - 1
    logic [15:0] rd_data [32];              // the beats of the read in progress, seamless READs appended
    longint  rd_launch = -1;
    int      rd_n = 0;
    longint  rd_seam = -1;                  // edge a seamless READ may be issued (last READ + BL)

    initial begin
        dq_out = '0; dq_oe = 1'b0;
        n_viol = 0; n_act = 0; n_read = 0; n_write = 0; n_ref = 0; n_wbeat = 0;
        for (int b = 0; b < NB; b++) begin
            b_open[b] = 1'b0; b_row[b] = 0; b_t_act[b] = -1.0e9; b_t_idle[b] = 0.0;
            b_t_wr[b] = -1.0e9; b_acted[b] = 1'b0;
        end
    end

    // Contention: checked 1 ps after either side changes
    always @(ctl_oe or dq_oe) begin
        #0.001;
        if (ctl_oe && dq_oe) violation("controller drives DQ while the SDRAM drives read data");
    end

    always @(posedge cke) t_cke = $realtime;

    function automatic bit all_idle(input realtime t);
        for (int b = 0; b < NB; b++) if (b_open[b] || t < b_t_idle[b] - EPS) return 1'b0;
        return 1'b1;
    endfunction

    //-----------------------------------------------------------------------------------
    // Rising edge: data phase, then the command
    //-----------------------------------------------------------------------------------
    always @(posedge clk) begin : EDGE
        realtime t;
        logic [2:0] c;
        int b, col;
        t = $realtime;
        if (t_prev >= 0.0) tck = t - t_prev;
        t_prev = t;

        // Write beat on this edge
        if (wr_left > 0) begin
            longint unsigned k;
            int cb;
            cb = (wr_col & ~(bl - 1)) | ((wr_col + wr_k) & (bl - 1));
            k  = key(wr_bank, wr_row, cb);
            if (!ldqm || !udqm) begin
                logic [15:0] w;
                if (!ctl_oe) violation("write beat with an unmasked byte, DQ not driven");
                w = rd_word(k);
                if (!ldqm) w[7:0]  = dq_in[7:0];
                if (!udqm) w[15:8] = dq_in[15:8];
                mem[k] = w;
                n_wbeat++;
            end
            b_t_wr[wr_bank] = t;
            wr_k++;
            wr_left--;
        end

        // Read beats: beat k launched at edge rd_launch + k, valid from T_AC_NS after it
        // until T_OH_NS after the next edge
        if (rd_launch >= 0) begin
            int kk;
            kk = int'(n_edge - rd_launch);
            if (kk >= 1 && kk <= rd_n)                  // previous beat ends
                dq_out <= #(T_OH_NS) ~rd_data[kk - 1];
            if (kk >= 0 && kk < rd_n) begin             // this beat starts
                dq_oe  <= #(T_AC_NS) 1'b1;
                dq_out <= #(T_AC_NS) rd_data[kk];
            end
            if (kk == rd_n) begin
                dq_oe     <= #(T_OH_NS) 1'b0;
                rd_launch = -1;
            end
        end

        // Command
        if (cke && !cs_n) begin
            c = {ras_n, cas_n, we_n};
            if (c != 3'b111) begin
                if (!started) begin
                    started = 1'b1;
                    if (t_cke < 0.0 || t - t_cke < T_PU_NS - EPS) violation("command before the power-up wait");
                end
                if (t < t_ok - EPS) violation($sformatf("command %b during tRFC/tMRD", c));
            end
            b = int'(ba);
            unique case (c)
                3'b111: ;                                               // NOP
                3'b011: begin                                           // ACTIVE
                    n_act++;
                    if (bl == 0)                            violation("ACTIVE before LOAD MODE");
                    if (b_open[b])                          violation($sformatf("ACTIVE to open bank %0d", b));
                    if (t < b_t_idle[b] - EPS)              violation($sformatf("ACTIVE to bank %0d before tRP", b));
                    if (b_acted[b] && t - b_t_act[b] < T_RC_NS - EPS) violation($sformatf("ACTIVE to bank %0d before tRC", b));
                    b_open[b]  = 1'b1;
                    b_row[b]   = int'(a[ROW_BITS-1:0]);
                    b_t_act[b] = t;
                    b_acted[b] = 1'b1;
                end
                3'b101, 3'b100: begin                                   // READ, WRITE
                    bit wr;
                    realtime t_pre;
                    wr  = (c == 3'b100);
                    col = int'(a[COL_BITS-1:0]);
                    if (wr) n_write++; else n_read++;
                    if (bl == 0)                            violation("READ/WRITE before LOAD MODE");
                    if (!b_open[b])                         violation($sformatf("READ/WRITE to closed bank %0d", b));
                    else if (t - b_t_act[b] < T_RCD_NS - EPS) violation($sformatf("READ/WRITE to bank %0d before tRCD", b));
                    if (burst_end >= n_edge && !(!wr && rd_launch >= 0 && n_edge == rd_seam && rd_n + bl <= 32))
                                                              violation("READ/WRITE during a burst");
                    if (wr) begin
                        wr_left = bl; wr_k = 0; wr_bank = b; wr_row = b_row[b]; wr_col = col;
                        burst_end = n_edge + bl - 1;
                        // beat 0 is on this edge
                        begin
                            longint unsigned k;
                            k = key(b, b_row[b], col);
                            if (!ldqm || !udqm) begin
                                logic [15:0] w;
                                if (!ctl_oe) violation("write beat with an unmasked byte, DQ not driven");
                                w = rd_word(k);
                                if (!ldqm) w[7:0]  = dq_in[7:0];
                                if (!udqm) w[15:8] = dq_in[15:8];
                                mem[k] = w;
                                n_wbeat++;
                            end
                            b_t_wr[b] = t;
                            wr_k = 1; wr_left = bl - 1;
                        end
                        t_pre = t + (bl - 1) * tck + T_WR_NS;
                    end
                    else begin
                        if (rd_launch >= 0 && n_edge == rd_seam) begin
                            // Seamless READ: its beats follow the read in progress
                            for (int k2 = 0; k2 < bl; k2++)
                                rd_data[rd_n + k2] = rd_word(key(b, b_row[b], (col & ~(bl - 1)) | ((col + k2) & (bl - 1))));
                            rd_n = rd_n + bl;
                        end
                        else begin
                            for (int k2 = 0; k2 < bl; k2++)
                                rd_data[k2] = rd_word(key(b, b_row[b], (col & ~(bl - 1)) | ((col + k2) & (bl - 1))));
                            rd_n      = bl;
                            rd_launch = n_edge + cl - 1;
                        end
                        rd_seam   = n_edge + bl;
                        burst_end = n_edge + cl + bl - 1;
                        t_pre = t + bl * tck;
                    end
                    if (a[10]) begin                                    // auto precharge
                        if (t_pre < b_t_act[b] + T_RAS_NS) t_pre = b_t_act[b] + T_RAS_NS;
                        b_open[b]   = 1'b0;
                        b_t_idle[b] = t_pre + T_RP_NS;
                    end
                end
                3'b010: begin                                           // PRECHARGE
                    for (int pb = 0; pb < NB; pb++) begin
                        if (a[10] || pb == b) begin
                            if (b_open[pb]) begin
                                if (t - b_t_act[pb] < T_RAS_NS - EPS) violation($sformatf("PRECHARGE bank %0d before tRAS", pb));
                                if (t - b_t_wr[pb]  < T_WR_NS - EPS)  violation($sformatf("PRECHARGE bank %0d before tWR", pb));
                            end
                            b_open[pb] = 1'b0;
                            if (b_t_idle[pb] < t + T_RP_NS) b_t_idle[pb] = t + T_RP_NS;
                        end
                    end
                end
                3'b001: begin                                           // AUTO REFRESH
                    if (!all_idle(t))      violation("AUTO REFRESH with a bank open or precharging");
                    if (burst_end >= n_edge) violation("AUTO REFRESH during a burst");
                    t_ok = t + T_RFC_NS;
                    if (bl == 0) n_init_ref++; else n_ref++;
                end
                3'b000: begin                                           // LOAD MODE
                    if (!all_idle(t))      violation("LOAD MODE with a bank open or precharging");
                    if (n_init_ref < 2)    violation("LOAD MODE before two AUTO REFRESHes");
                    if (a[3])              violation("interleaved bursts (A3 = 1)");
                    if (a[9])              violation("single-location writes (A9 = 1)");
                    if (a[8:7] != 2'b00)   violation("reserved operating mode (A8:A7)");
                    if (a[6:4] != 3'd2 && a[6:4] != 3'd3) violation($sformatf("CAS latency %0d", a[6:4]));
                    if (a[2:0] > 3'd3)     violation($sformatf("burst length code %0d", a[2:0]));
                    cl   = int'(a[6:4]);
                    bl   = 1 << a[2:0];
                    t_ok = t + T_MRD_CK * tck;
                end
                default: violation("BURST TERMINATE");                  // 3'b110
            endcase
        end
        n_edge++;
    end : EDGE

endmodule : sdram_model
`default_nettype wire
