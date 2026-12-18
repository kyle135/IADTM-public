//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ddr2_sodimm_model.sv
//  Module:      ddr2_sodimm_model (simulation only)
//
//  Description:
//      A 64-bit DDR2 SODIMM for the board benches (VER-068): the ML505's
//      MT4HTF3264HY (one rank, 4 banks, 13 row bits) and the A-E4GX's 1 GiB module
//      (two ranks, 4 banks, 14 row bits; BA2 ignored, as on the board). One model
//      stands for the whole module; the parts are not modelled one by one.
//
//      Behaviour (JEDEC JESD79-2):
//        - Commands are taken at CK rising edges, per rank (CS#, CKE). Mode
//          registers set the burst length (4 or 8, sequential), CAS latency and the
//          additive latency; read latency RL = CL + AL, write latency WL = RL - 1.
//        - Writes: beat k is taken at CK edge WL + k/2 after the WRITE, with DM high
//          masking a byte. The DQS level of every lane is checked a quarter cycle
//          after each beat, and DQ must be stable T_DS before and T_DH after it.
//        - Reads: DQS preamble from edge RL - 1, then beat k driven T_AC after CK
//          edge RL + k/2, DQS toggling with the beats, postamble, then both released.
//          The model gets CK with no delay, so T_AC is the whole round trip: the CK
//          trace, the DRAM's access time and the DQ trace back. The default, 4.6 ns,
//          puts the ML505 controller's read capture where the board's was at 150 MHz:
//          slot 4 for IODELAY taps up to 26, slot 5 above (the board: slot 4 for taps
//          0-23, slot 5 from about 29, 2026-11-26).
//        - Storage is sparse; a beat never written reads as a hash of its address.
//
//      Checks (each failure prints "[FAIL] <NAME>: ..." and counts in `errors`):
//        - initialization before the first ACTIVATE: CKE high, EMR(1) written, MR
//          written with DLL reset, two REFRESHes after it, MR written again without
//          DLL reset; 200 clocks from DLL reset to the first READ;
//        - command/address setup and hold (T_IS, T_IH) at CK;
//        - bank state: ACTIVATE to an open bank, READ/WRITE to a closed one,
//          REFRESH or MRS with a bank open (commands while CKE is low are ignored,
//          as the part ignores its inputs then);
//        - tRCD, tRP, tRAS, tRC, tRRD, tRFC, tWR, tRTP, tMRD, and the refresh
//          interval (no gap over T_REFI_MAX once initialized);
//        - burst type interleaved, CL or BL that the model does not implement;
//        - a READ or WRITE whose data would overlap the previous burst's (the model
//          drives one burst at a time; no other turnaround is checked).
//
//      peek()/poke() reach a beat by rank, bank, row and column, for benches that
//      check where data landed.
//
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ddr2_sodimm_model
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter string NAME       = "ddr2",   // Prefix of the model's messages
    parameter int    RANKS      = 1,        // CS#, CKE and ODT per rank
    parameter int    A_BITS     = 13,       // Address pins
    parameter int    BA_BITS    = 2,        // Bank-address pins
    parameter int    BANKS      = 4,        // Banks per rank (BA pins above log2 ignored)
    parameter int    ROW_BITS   = 13,       // Row address bits
    parameter int    COL_BITS   = 10,       // Column address bits
    parameter real   T_AC       = 4.6,      // ns: FPGA CK edge to read data back at the FPGA
    parameter real   T_IS       = 0.4,      // ns: command/address setup to CK
    parameter real   T_IH       = 0.4,      // ns: command/address hold after CK
    parameter real   T_DS       = 0.3,      // ns: write DQ setup to the DQS edge
    parameter real   T_DH       = 0.3,      // ns: write DQ hold after the DQS edge
    parameter real   T_RCD      = 15.0,     // ns: ACTIVATE to READ/WRITE
    parameter real   T_RP       = 15.0,     // ns: PRECHARGE to ACTIVATE
    parameter real   T_RAS      = 40.0,     // ns: ACTIVATE to PRECHARGE
    parameter real   T_RC       = 55.0,     // ns: ACTIVATE to ACTIVATE, one bank
    parameter real   T_RRD      = 7.5,      // ns: ACTIVATE to ACTIVATE, two banks
    parameter real   T_RFC      = 105.0,    // ns: REFRESH to the next command
    parameter real   T_WR       = 15.0,     // ns: end of write data to PRECHARGE
    parameter real   T_RTP      = 7.5,      // ns: READ to PRECHARGE
    parameter real   T_REFI_MAX = 70200.0   // ns: longest gap between REFRESHes (9 x tREFI)
)  (//--------------------------------------//-------------------------------------------
    // Ports                                // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire               ck,           // CK (one of the module's clock pairs)
    input  wire [RANKS-1:0]   cke,          // Clock enable
    input  wire [RANKS-1:0]   cs_n,         // Chip select
    input  wire [RANKS-1:0]   odt,          // On-die termination (not checked)
    input  wire               ras_n,
    input  wire               cas_n,
    input  wire               we_n,
    input  wire [BA_BITS-1:0] ba,
    input  wire [A_BITS-1:0]  a,
    input  wire [7:0]         dm,           // 1 = do not write the byte
    inout  wire [63:0]        dq,
    inout  wire [7:0]         dqs,
    inout  wire [7:0]         dqs_n         // Left open on single-ended boards
);
    localparam int BBITS = $clog2(BANKS);

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    int          errors   = 0;
    int          n_act    = 0, n_rd = 0, n_wr = 0, n_ref = 0, n_mrs = 0;
    logic [63:0] mem [longint];                 // Beats, by key()
    // Per rank and bank
    bit          open    [RANKS][BANKS];
    int          row_of  [RANKS][BANKS];
    realtime     t_act   [RANKS][BANKS];
    realtime     t_pre   [RANKS][BANKS];
    realtime     t_rd    [RANKS][BANKS];
    realtime     t_wrend [RANKS][BANKS];        // End of the last write burst's data
    // Per rank
    logic [A_BITS-1:0] mr [RANKS][4];           // MR, EMR(1), EMR(2), EMR(3)
    bit          emr1_set [RANKS], dll_reset [RANKS], init_done [RANKS];
    int          refs_since_dll [RANKS];
    realtime     t_last_act [RANKS], t_ref [RANKS], t_mrs [RANKS];
    realtime     t_ref_iv [RANKS];              // Last REFRESH, or the end of initialization
    longint      ck_dll [RANKS];                // CK count at the DLL reset
    // Clock
    longint      ck_count = 0;
    realtime     t_ck = 0.0, tck = 0.0;
    realtime     t_cmd_change = 0.0, t_dq_change = 0.0;
    realtime     t_burst_end = 0.0;             // Data of the last burst is out by then
    // Read drivers
    logic [63:0] r_dq   = '0;
    logic        r_dq_oe  = 1'b0;
    logic [7:0]  r_dqs  = '0;
    logic        r_dqs_oe = 1'b0;

    assign dq    = r_dq_oe  ? r_dq   : {64{1'bz}};
    assign dqs   = r_dqs_oe ? r_dqs  : {8{1'bz}};
    assign dqs_n = r_dqs_oe ? ~r_dqs : {8{1'bz}};

    function automatic void fail(input string msg);
        errors++;
        $display("[FAIL] %s: %s (t=%0t)", NAME, msg, $time);
    endfunction

    function automatic longint key(input int rank, input int bank, input int row, input int col);
        return (longint'(rank) << 40) | (longint'(bank) << 32) | (longint'(row) << 12) | longint'(col);
    endfunction

    function automatic logic [63:0] peek(input int rank, input int bank, input int row, input int col);
        longint k = key(rank, bank, row, col);
        if (mem.exists(k)) return mem[k];
        return {32'(k * 64'h9E37_79B9), 32'(~k * 64'h85EB_CA6B)};
    endfunction

    function automatic void poke(input int rank, input int bank, input int row, input int col,
                                 input logic [63:0] v);
        mem[key(rank, bank, row, col)] = v;
    endfunction

    function automatic int cl(input int r);  return int'(mr[r][0][6:4]);              endfunction
    function automatic int al(input int r);  return int'(mr[r][1][5:3]);              endfunction
    function automatic int bl(input int r);  return (mr[r][0][2:0] == 3'd3) ? 8 : 4;  endfunction

    //-----------------------------------------------------------------------------------
    // Setup and hold
    //-----------------------------------------------------------------------------------
    always @(ras_n or cas_n or we_n or ba or a or cs_n or cke) begin
        if (ck_count > 0 && $realtime - t_ck < T_IH && $realtime != t_ck)
            fail($sformatf("command/address hold: changed %0.3f ns after CK", $realtime - t_ck));
        t_cmd_change = $realtime;
    end
    always @(dq) t_dq_change = $realtime;

    //-----------------------------------------------------------------------------------
    // Commands
    //-----------------------------------------------------------------------------------
    always @(posedge ck) begin
        if (ck_count > 0) tck = $realtime - t_ck;
        t_ck = $realtime;
        ck_count++;
        if (ck_count > 4 && $realtime - t_cmd_change < T_IS && t_cmd_change != $realtime)
            fail($sformatf("command/address setup: %0.3f ns before CK", $realtime - t_cmd_change));
        for (int r = 0; r < RANKS; r++)
            if (!cs_n[r]) command(r, {ras_n, cas_n, we_n});
    end

    // REFRESH interval once initialized
    always @(posedge ck)
        for (int r = 0; r < RANKS; r++)
            if (init_done[r] && $realtime - t_ref_iv[r] > T_REFI_MAX) begin
                fail($sformatf("rank %0d: no REFRESH for %0.1f us", r, ($realtime - t_ref_iv[r]) / 1000.0));
                t_ref_iv[r] = $realtime;
            end

    task automatic command(input int r, input logic [2:0] c);
        int b   = int'(ba) % BANKS;
        int row = int'(a) & ((1 << ROW_BITS) - 1);
        int col = int'({a[11], a[9:0]}) & ((1 << COL_BITS) - 1);
        realtime now = $realtime;
        if (!cke[r]) return;                    // CKE low: inputs are don't-care
        if (c != 3'b111 && now - t_ref[r] < T_RFC)
            fail($sformatf("rank %0d: tRFC, command %0.1f ns after REFRESH", r, now - t_ref[r]));
        if (c != 3'b111 && now - t_mrs[r] < 2.0 * tck - 0.01 && n_mrs > 0)
            fail($sformatf("rank %0d: tMRD", r));
        case (c)
            3'b111: ;                                           // NOP
            3'b011: begin                                       // ACTIVATE
                n_act++;
                if (!init_done[r]) fail($sformatf("rank %0d: ACTIVATE before initialization", r));
                if (open[r][b]) fail($sformatf("rank %0d bank %0d: ACTIVATE to an open bank", r, b));
                if (now - t_pre[r][b] < T_RP) fail($sformatf("rank %0d bank %0d: tRP %0.1f", r, b, now - t_pre[r][b]));
                if (now - t_act[r][b] < T_RC) fail($sformatf("rank %0d bank %0d: tRC %0.1f", r, b, now - t_act[r][b]));
                if (now - t_last_act[r] < T_RRD) fail($sformatf("rank %0d: tRRD", r));
                open[r][b] = 1'b1; row_of[r][b] = row; t_act[r][b] = now; t_last_act[r] = now;
            end
            3'b101, 3'b100: begin                               // READ, WRITE
                bit wr = (c == 3'b100);
                if (!open[r][b]) fail($sformatf("rank %0d bank %0d: %s to a closed bank", r, b, wr ? "WRITE" : "READ"));
                else if (now - t_act[r][b] < T_RCD - real'(al(r)) * tck)
                    fail($sformatf("rank %0d bank %0d: tRCD %0.1f", r, b, now - t_act[r][b]));
                if (now + real'(cl(r) + al(r) - (wr ? 1 : 0)) * tck < t_burst_end - 0.01)
                    fail("READ/WRITE data would overlap the previous burst's");
                if (wr) begin
                    n_wr++;
                    t_burst_end = now + real'(cl(r) + al(r) - 1) * tck + real'(bl(r)) * tck / 2.0;
                    t_wrend[r][b] = t_burst_end;
                    fork write_burst(r, b, row_of[r][b], col); join_none
                end
                else begin
                    n_rd++;
                    if (ck_count - ck_dll[r] < 200) fail($sformatf("rank %0d: READ %0d clocks after DLL reset", r, ck_count - ck_dll[r]));
                    t_rd[r][b] = now;
                    t_burst_end = now + real'(cl(r) + al(r)) * tck + real'(bl(r)) * tck / 2.0;
                    fork read_burst(r, b, row_of[r][b], col); join_none
                end
                if (a[10]) begin                                // auto-precharge
                    open[r][b] = 1'b0;
                    t_pre[r][b] = t_burst_end + T_WR;
                end
            end
            3'b010: begin                                       // PRECHARGE (A10: all)
                for (int k = 0; k < BANKS; k++) begin
                    if (!a[10] && k != b) continue;
                    if (open[r][k]) begin
                        if (now - t_act[r][k] < T_RAS) fail($sformatf("rank %0d bank %0d: tRAS %0.1f", r, k, now - t_act[r][k]));
                        if (now - t_wrend[r][k] < T_WR) fail($sformatf("rank %0d bank %0d: tWR %0.1f", r, k, now - t_wrend[r][k]));
                        if (now - t_rd[r][k] < T_RTP) fail($sformatf("rank %0d bank %0d: tRTP", r, k));
                    end
                    open[r][k] = 1'b0;
                    t_pre[r][k] = now;
                end
            end
            3'b001: begin                                       // REFRESH
                n_ref++;
                for (int k = 0; k < BANKS; k++)
                    if (open[r][k]) fail($sformatf("rank %0d: REFRESH with bank %0d open", r, k));
                t_ref[r] = now; t_ref_iv[r] = now;
                if (dll_reset[r]) refs_since_dll[r]++;
            end
            3'b000: begin                                       // MRS / EMRS
                int m = int'(ba) & 3;
                n_mrs++;
                for (int k = 0; k < BANKS; k++)
                    if (open[r][k]) fail($sformatf("rank %0d: mode register write with bank %0d open", r, k));
                mr[r][m] = a;
                t_mrs[r] = now;
                if (m == 1) emr1_set[r] = 1'b1;
                if (m == 0) begin
                    if (a[3]) fail("interleaved bursts are not modelled");
                    if (a[2:0] != 3'd2 && a[2:0] != 3'd3) fail($sformatf("burst length code %0d", a[2:0]));
                    if (a[6:4] < 3'd3 || a[6:4] > 3'd5) fail($sformatf("CAS latency %0d", a[6:4]));
                    if (a[8]) begin                             // DLL reset
                        if (!emr1_set[r]) fail($sformatf("rank %0d: DLL reset before EMR(1)", r));
                        dll_reset[r] = 1'b1; refs_since_dll[r] = 0; ck_dll[r] = ck_count;
                        init_done[r] = 1'b0;
                    end
                    else if (dll_reset[r]) begin
                        if (refs_since_dll[r] < 2)
                            fail($sformatf("rank %0d: MR written %0d REFRESHes after DLL reset (2 needed)", r, refs_since_dll[r]));
                        init_done[r] = 1'b1;
                        t_ref_iv[r] = now;
                    end
                end
            end
            default: fail($sformatf("rank %0d: reserved command %b", r, c));
        endcase
    endtask

    //-----------------------------------------------------------------------------------
    // Data bursts
    //-----------------------------------------------------------------------------------
    function automatic int beat_col(input int col, input int k);
        return (col & ~3) | ((col + k) & 3);                    // sequential, BL4 order
    endfunction
    function automatic int beat_col8(input int col, input int k);
        return (col & ~7) | (((col & 4) + ((col + k) & 3) + (k & 4)) & 7);
    endfunction

    task automatic write_burst(input int r, input int b, input int row, input int col);
        int n = bl(r);
        repeat (cl(r) + al(r) - 1) @(posedge ck);
        for (int k = 0; k < n; k++) begin
            realtime ts = $realtime;
            logic [63:0] v = dq;
            logic [7:0]  m = dm;
            int c = (n == 4) ? beat_col(col, k) : beat_col8(col, k);
            longint kk = key(r, b, row, c);
            logic [63:0] old = peek(r, b, row, c);
            if (ts - t_dq_change < T_DS && t_dq_change != ts)
                fail($sformatf("write DQ setup %0.3f ns before beat %0d", ts - t_dq_change, k));
            for (int l = 0; l < 8; l++) if (!m[l]) old[8*l +: 8] = v[8*l +: 8];
            mem[kk] = old;
            fork begin
                realtime t0 = ts;
                int      kb = k;
                #(T_DH);
                if (t_dq_change > t0 && t_dq_change < t0 + T_DH)
                    fail($sformatf("write DQ hold after beat %0d", kb));
                #(tck / 4.0 - T_DH);
                if (dqs !== ((kb % 2 == 0) ? 8'hFF : 8'h00))
                    fail($sformatf("DQS %h a quarter cycle after write beat %0d", dqs, kb));
            end join_none
            if (k % 2 == 0) @(negedge ck); else @(posedge ck);
        end
    endtask

    // Every read event is placed T_AC after the CK edge it belongs to, so T_AC may be
    // longer than half a clock (it lumps the CK and DQ trace delays with the access time).
    task automatic drive_at(input realtime t, input int what, input logic [63:0] v, input logic [7:0] s);
        fork begin
            automatic int          w  = what;
            automatic logic [63:0] vv = v;
            automatic logic [7:0]  ss = s;
            #(t);
            case (w)
                0: begin r_dqs = 8'h00; r_dqs_oe = 1'b1; end            // preamble
                1: begin r_dq = vv; r_dq_oe = 1'b1; r_dqs = ss; end     // a beat
                2: begin r_dq_oe = 1'b0; r_dqs = 8'h00; end             // postamble
                default: r_dqs_oe = 1'b0;                               // release DQS
            endcase
        end join_none
    endtask

    task automatic read_burst(input int r, input int b, input int row, input int col);
        int n = bl(r);
        repeat (cl(r) + al(r) - 1) @(posedge ck);
        drive_at(T_AC, 0, '0, '0);
        @(posedge ck);
        for (int k = 0; k < n; k++) begin
            int c = (n == 4) ? beat_col(col, k) : beat_col8(col, k);
            drive_at(T_AC, 1, peek(r, b, row, c), (k % 2 == 0) ? 8'hFF : 8'h00);
            if (k % 2 == 0) @(negedge ck); else @(posedge ck);
        end
        drive_at(T_AC, 2, '0, '0);
        @(negedge ck);
        drive_at(T_AC, 3, '0, '0);
    endtask

    initial begin
        for (int r = 0; r < RANKS; r++) begin
            emr1_set[r] = 0; dll_reset[r] = 0; init_done[r] = 0; refs_since_dll[r] = 0;
            t_last_act[r] = -1.0e6; t_ref[r] = -1.0e6; t_ref_iv[r] = 0.0; t_mrs[r] = -1.0e6; ck_dll[r] = 0;
            for (int m = 0; m < 4; m++) mr[r][m] = '0;
            for (int k = 0; k < BANKS; k++) begin
                open[r][k] = 0; row_of[r][k] = 0;
                t_act[r][k] = -1.0e6; t_pre[r][k] = -1.0e6; t_rd[r][k] = -1.0e6; t_wrend[r][k] = -1.0e6;
            end
        end
    end

    wire unused = &{1'b0, odt};
endmodule : ddr2_sodimm_model
`default_nettype wire
