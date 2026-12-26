//-----------------------------------------------------------------------------
// Author:       Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Module Name:  dds_packet_tb
// Description:  Symbol mode and the start-of-packet marker (BUG-106). Symbols
//               go in on the AXI-Stream pins, some with a marker. Checks that
//               the mapper plays every accepted symbol once and in order, that
//               axis_fc_sop is high for one accepted frame per marker, and that
//               this frame is the one with the marked symbol's first sample.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module dds_packet_tb;
    logic sym_clk = 1'b0, fc_clk = 1'b0;
    logic sym_rst = 1'b1, fc_rst = 1'b1, arm = 1'b0;
    logic i_ena = 1'b0, q_ena = 1'b0;
    logic i_valid = 1'b0, i_sop = 1'b0, i_data = 1'b0;
    logic q_valid = 1'b0, q_sop = 1'b0, q_strobe = 1'b0, q_data = 1'b0;
    logic fc_ready = 1'b1;
    wire  i_ready, q_ready, fc_valid, fc_sop;
    wire  [255:0] fc_data;

    always #2.5   sym_clk = ~sym_clk;
    always #1.333 fc_clk  = ~fc_clk;

    non_commensurate_sample_mapper dut
    (   .axis_sym_clk(sym_clk), .axis_sym_rst(sym_rst), .arm(arm),
        .tone_enable(1'b0), .tone_select(2'b00), .tone_load(1'b0),
        .axis_sym_i_ena(i_ena), .axis_sym_i_ready(i_ready), .axis_sym_i_valid(i_valid),
        .axis_sym_i_sop(i_sop), .axis_sym_i_data(i_data),
        .axis_sym_q_ena(q_ena), .axis_sym_q_ready(q_ready), .axis_sym_q_valid(q_valid),
        .axis_sym_q_sop(q_sop), .axis_sym_q_strobe(q_strobe), .axis_sym_q_data(q_data),
        .axis_fc_clk(fc_clk), .axis_fc_rst(fc_rst), .axis_fc_ready(fc_ready),
        .axis_fc_valid(fc_valid), .axis_fc_sop(fc_sop), .axis_fc_data(fc_data));

    //-------------------------------------------------------------------------
    // Expected symbols, {marker, waveform code}, in the order accepted
    //-------------------------------------------------------------------------
    logic [3:0] expected [$];
    logic       held_q = 1'b0;      // last Q symbol taken, used for the I symbols without one
    logic       lone = 1'b0;        // marker seen without a symbol: belongs to the next one
    int         passes = 0, fails = 0, markers = 0, sops = 0, played = 0;
    int         phase_start = 0;    // symbols played before this phase
    bit         stall = 1'b0;       // random axis_fc_ready

    task automatic check(input bit ok, input string what);
        if (ok) passes++;
        else begin
            fails++;
            if (fails < 20) $display("[FAIL] %s @%0t", what, $time);
        end
    endtask

    function automatic logic [2:0] code(input bit i, input bit q);
        if      (i_ena && !q_ena) return {2'b10, ~i};
        else if (q_ena && !i_ena) return {2'b11, ~q};
        else                      return {1'b0, i, q};
    endfunction

    always @(posedge sym_clk) if (!sym_rst && arm && i_valid && i_ready) begin
        bit q;
        q = (q_valid && q_strobe) ? q_data : held_q;
        held_q = q;
        expected.push_back({i_sop | q_sop | lone, code(i_data, q)});
        if (i_sop | q_sop | lone) markers++;
        lone = 1'b0;
    end
    else if (!sym_rst && arm && i_ready && (i_sop | q_sop)) lone = 1'b1;

    //-------------------------------------------------------------------------
    // Reference frames. At a chip boundary the mapper moves to its next symbol;
    // the reference takes that symbol from the expected queue and builds all 16
    // samples of every frame, which are compared at the pins four clocks later.
    // Before the first symbol the mapper plays an idle code of the
    // first symbol's mode: 000, 100 (I only) or 110 (Q only).
    //-------------------------------------------------------------------------
    logic [256:0] frame [5];        // {first frame of a packet, samples}
    logic [4:0]   known = '0;       // frame[] entries that hold a reference
    logic [3:0]   playing = '0, symbol;
    int           dry = 0;          // boundaries that repeat a symbol while others wait
    logic         held_valid = 1'b0;// frame stalled in the previous clock
    logic [256:0] held_frame;
    wire          boundary = dut.u_WaveMux.arm_w && dut.u_WaveMux.wave_next[15];

    function automatic logic [15:0] sample(input logic [2:0] which, input int m);
        case (which)
            3'b100: return dut.u_WaveMux.psin_r[3][m];
            3'b101: return dut.u_WaveMux.nsin_r[3][m];
            3'b110: return dut.u_WaveMux.pcos_r[3][m];
            3'b111: return dut.u_WaveMux.ncos_r[3][m];
            3'b011: return dut.u_WaveMux.psin_pcos_r[3][m];
            3'b001: return dut.u_WaveMux.nsin_pcos_r[3][m];
            3'b010: return dut.u_WaveMux.psin_ncos_r[3][m];
            default: return dut.u_WaveMux.nsin_ncos_r[3][m];
        endcase
    endfunction

    always @(negedge fc_clk) begin
        for (int k = 4; k > 0; k--) frame[k] = frame[k-1];
        known  = {known[3:0], dut.u_WaveMux.arm_w};
        if (played == phase_start) playing = {1'b0, dut.axis_fc_s_next[2], &dut.axis_fc_s_next[2:1], 1'b0};
        symbol = {1'b0, playing[2:0]};
        if (boundary) begin
            if (dut.axis_fc_s_valid && expected.size() != 0) begin
                symbol = expected.pop_front();
                played++;
            end
            else if (expected.size() != 0 && played != phase_start) dry++;
        end
        frame[0][256] = symbol[3];
        for (int m = 0; m < 16; m++)
            frame[0][16*m +: 16] = sample(dut.u_WaveMux.wave_next[m] ? symbol[2:0] : playing[2:0], m);
        playing = dut.u_WaveMux.arm_w ? symbol : '0;

        if (!stall && known == 5'b11111) begin
            check(fc_valid === 1'b1, "no frame");
            check(fc_sop  === frame[4][256], $sformatf("axis_fc_sop is %b, expected %b (symbol %0d)", fc_sop, frame[4][256], played));
            check(fc_data === frame[4][255:0], $sformatf("wrong samples (symbol %0d)", played));
        end
        if (held_valid) check(fc_valid && {fc_sop, fc_data} === held_frame, "a stalled frame changed");
        held_valid = fc_valid && !fc_ready;
        held_frame = {fc_sop, fc_data};
        if (fc_valid && fc_ready && fc_sop) sops++;
    end

    always @(posedge fc_clk) fc_ready <= !stall || ($urandom_range(3) != 0);

    //-------------------------------------------------------------------------
    // Stimulus
    //-------------------------------------------------------------------------
    // Sends count symbols; a marker on the first and on every packet-th one.
    task automatic send(input int count, input int packet, input int gap, input bit mark = 1'b1);
        for (int n = 0; n < count; n++) begin
            i_valid  = 1'b1;
            i_data   = 1'($urandom);
            i_sop    = mark && (n % packet) == 0;
            q_valid  = (n % 10) == 0 || ($urandom_range(7) == 0);
            q_strobe = (n % 10) == 0;               // Q valid without its strobe is not a new Q symbol
            q_data   = 1'($urandom);
            q_sop    = i_sop && q_valid && 1'($urandom);
            do @(posedge sym_clk); while (!i_ready);
            #0.1 {i_valid, i_sop, q_valid, q_sop, q_strobe} = '0;
            repeat (gap) @(posedge sym_clk);
            if (gap != 0) #0.1;
        end
    endtask

    task automatic phase(input string name, input bit [1:0] ena, input int count, input int packet, input int gap, input bit stalls, input bit early = 1'b0);
        int m, s, p, d;
        m = markers; s = sops; p = played; d = dry; phase_start = played;
        {i_ena, q_ena} = ena;
        stall = stalls;
        // The first symbol is already waiting when arm rises
        fork
            begin
                if (early) begin                    // marker alone, one clock before the first symbol
                    q_sop = 1'b1;
                    do @(posedge sym_clk); while (!i_ready);
                    #0.1 q_sop = 1'b0;
                end
                send(count, early ? count + 1 : packet, gap, !early);
            end
            begin @(negedge sym_clk) arm = 1'b1; end
        join
        for (int k = 0; k < 200 * count && expected.size() != 0; k++) @(posedge fc_clk);
        repeat (120) @(posedge fc_clk);             // three more chips: the last symbol is held
        check(played - p == count, $sformatf("%s: %0d of %0d symbols played", name, played - p, count));
        check(markers - m == sops - s, $sformatf("%s: %0d frames with axis_fc_sop for %0d markers", name, sops - s, markers - m));
        $display("[info] %s: %0d symbols, %0d markers, %0d marked frames", name, played - p, markers - m, sops - s);
        if (gap == 0) check(dry == d, $sformatf("%s: %0d chips repeated a symbol with others waiting", name, dry - d));
        @(negedge sym_clk) arm = 1'b0;
        expected.delete();
        repeat (40) @(posedge sym_clk);
    endtask

    initial begin
        repeat (4) @(posedge sym_clk);
        @(negedge sym_clk) {sym_rst, fc_rst} = 2'b00;
        repeat (4) @(posedge sym_clk);
        phase("I and Q",            2'b11, 200, 40,  0, 1'b0);  // faster than the chips: fills the FIFO
        phase("I only",             2'b10,  30,  7,  0, 1'b0);  // armed again
        phase("Q only",             2'b01,  30, 11,  0, 1'b0);
        phase("one-symbol packets", 2'b11,  12,  1,  0, 1'b0);
        phase("slow source",        2'b11,  12,  4, 50, 1'b0);  // runs dry between symbols
        phase("sink stalls",        2'b11,  40,  3,  0, 1'b1);
        phase("marker before symbol", 2'b11, 12,  1,  0, 1'b0, 1'b1);
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", passes, fails);
        if (fails != 0) $fatal(1, "DDS packet test failed");
        $display("[TEST] PASSED");
        $finish;
    end

    initial begin
        #400000;
        $fatal(1, "DDS packet test timed out");
    end
endmodule

`default_nettype wire
