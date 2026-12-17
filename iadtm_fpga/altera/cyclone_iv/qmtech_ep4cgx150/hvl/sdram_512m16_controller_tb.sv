// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  sdram_512m16_controller_tb.sv
//  Self-contained checker for the board's SDR controllers (ENGINE 1 = sdram_512m16_controller,
//  TANG SDRAM V1.1, 64 MB dual-die; ENGINE 0 = sdram_256m16_controller, core-board 32 MB)
//  against sdram_model, at the controller's own clock rate, for one BURST_LEN / CAS_LAT.
//
//  Verifies:
//    - JEDEC init completes, and every command meets sdram_model's protocol and timing
//      checks (tRCD, tRP, tRAS, tRC, tRFC, tMRD, tWR, burst order, DQ contention);
//    - addressing: column A9 = die-select (512m16), A10 = auto-precharge, bank from the top
//      address bits, column = the command's start column;
//    - a full BURST_LEN burst of an incrementing DQ pattern written and read back in order,
//      the wrap order of a burst that starts mid-block, a short burst that must leave the
//      rest of its block alone, byte strobes, and random commands of every length 1 to
//      BURST_LEN against a shadow memory;
//    - the beat streams: write beat k is taken from i_cmd_wdata when o_wr_beat = k, read
//      beats arrive in order with exactly i_cmd_len + 1 of them, and o_rsp_rdata is beat 0;
//    - AUTO REFRESH runs during the traffic;
//    - with READ_BURSTS > 1 (FEAT-043): chained reads of up to BURST_LEN x READ_BURSTS
//      beats from one ACTIVE, in order, wrapping within their aligned block, including
//      random ones among the other commands.
//
//  Checker-module form: drives its own clock/reset/stimulus, sets o_done/o_fail at the end,
//  and does NOT call $finish (the fpga_top_tb harness owns run termination). Inputs are
//  driven and outputs sampled on the falling clock edge.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module sdram_512m16_controller_tb
#(  parameter int ENGINE    = 1,            // 1 = sdram_512m16_controller, 0 = sdram_256m16_controller
    parameter int BURST_LEN = 8,            // controller burst length: 1, 2, 4 or 8
    parameter int READ_BURSTS = 1,          // bursts one read may chain (controller READ_BURSTS)
    parameter int CLK_HZ    = 50_000_000,   // controller clock; the bench runs it at this rate
    parameter int CAS_LAT   = 2,            // CAS latency, 2 or 3
    parameter int N_OPS     = 300,          // random commands
    parameter int SEED      = 1
)  (output logic o_done = 1'b0, output logic o_fail = 1'b0);

    localparam int  ADDR_W   = (ENGINE == 1) ? 25 : 24;
    localparam int  COL_BITS = (ENGINE == 1) ? 10 : 9;
    localparam int  RD_MAX   = BURST_LEN * READ_BURSTS;   // longest read
    localparam int  LEN_W    = (RD_MAX > 1) ? $clog2(RD_MAX) : 1;
    localparam real PERIOD   = 1.0e9 / CLK_HZ;

    logic clk = 1'b0;  always #(PERIOD / 2.0) clk = ~clk;
    logic rst_n = 1'b0;

    logic              i_cmd_valid = 1'b0, i_cmd_write = 1'b0;
    logic [ADDR_W-1:0] i_cmd_addr  = '0;
    logic [1:0]        i_cmd_wstrb = 2'b11;
    logic [LEN_W-1:0]  i_cmd_len   = '0;
    logic [15:0]       wbeat [BURST_LEN];               // write data of the command, by beat
    wire  [15:0]       i_cmd_wdata;
    wire               o_cmd_ready, o_rsp_valid, o_init_done, o_busy, o_rd_valid;
    wire  [LEN_W-1:0]  o_wr_beat, o_rd_beat;
    wire  [15:0]       o_rsp_rdata, o_rd_data;
    wire               o_sd_clk, o_sd_cke, o_sd_cs_n, o_sd_ras_n, o_sd_cas_n, o_sd_we_n, o_sd_ldqm, o_sd_udqm;
    wire  [1:0]        o_sd_bs;
    wire  [12:0]       o_sd_a;
    wire  [15:0]       t_sd_dq;
    wire  [15:0]       m_dq;
    wire               m_oe;

    assign i_cmd_wdata = wbeat[o_wr_beat % BURST_LEN];
    assign t_sd_dq     = m_oe ? m_dq : 16'bz;

    generate
        if (ENGINE == 1) begin : g_dut
            sdram_512m16_controller #(.CLK_HZ(CLK_HZ), .CAS_LAT(CAS_LAT), .BURST_LEN(BURST_LEN), .READ_BURSTS(READ_BURSTS)) u_dut (
                .i_clk(clk), .i_rst_n(rst_n), .i_cmd_valid(i_cmd_valid), .i_cmd_write(i_cmd_write),
                .i_cmd_addr(i_cmd_addr), .i_cmd_wdata(i_cmd_wdata), .i_cmd_wstrb(i_cmd_wstrb),
                .i_cmd_len(i_cmd_len), .o_cmd_ready(o_cmd_ready), .o_wr_beat(o_wr_beat),
                .o_rsp_valid(o_rsp_valid), .o_rsp_rdata(o_rsp_rdata),
                .o_rd_valid(o_rd_valid), .o_rd_beat(o_rd_beat), .o_rd_data(o_rd_data),
                .o_init_done(o_init_done), .o_busy(o_busy),
                .o_sd_clk(o_sd_clk), .o_sd_cke(o_sd_cke), .o_sd_cs_n(o_sd_cs_n), .o_sd_ras_n(o_sd_ras_n),
                .o_sd_cas_n(o_sd_cas_n), .o_sd_we_n(o_sd_we_n), .o_sd_ldqm(o_sd_ldqm), .o_sd_udqm(o_sd_udqm),
                .o_sd_bs(o_sd_bs), .o_sd_a(o_sd_a), .t_sd_dq(t_sd_dq));
        end else begin : g_dut
            sdram_256m16_controller #(.CLK_HZ(CLK_HZ), .CAS_LAT(CAS_LAT), .BURST_LEN(BURST_LEN), .READ_BURSTS(READ_BURSTS)) u_dut (
                .i_clk(clk), .i_rst_n(rst_n), .i_cmd_valid(i_cmd_valid), .i_cmd_write(i_cmd_write),
                .i_cmd_addr(i_cmd_addr), .i_cmd_wdata(i_cmd_wdata), .i_cmd_wstrb(i_cmd_wstrb),
                .i_cmd_len(i_cmd_len), .o_cmd_ready(o_cmd_ready), .o_wr_beat(o_wr_beat),
                .o_rsp_valid(o_rsp_valid), .o_rsp_rdata(o_rsp_rdata),
                .o_rd_valid(o_rd_valid), .o_rd_beat(o_rd_beat), .o_rd_data(o_rd_data),
                .o_init_done(o_init_done), .o_busy(o_busy),
                .o_sd_clk(o_sd_clk), .o_sd_cke(o_sd_cke), .o_sd_cs_n(o_sd_cs_n), .o_sd_ras_n(o_sd_ras_n),
                .o_sd_cas_n(o_sd_cas_n), .o_sd_we_n(o_sd_we_n), .o_sd_ldqm(o_sd_ldqm), .o_sd_udqm(o_sd_udqm),
                .o_sd_bs(o_sd_bs), .o_sd_a(o_sd_a), .t_sd_dq(t_sd_dq));
        end
    endgenerate

    int n_viol, n_act, n_read, n_write, n_ref, n_wbeat;
    sdram_model #(.COL_BITS(COL_BITS), .T_AC_NS((CAS_LAT == 3) ? 5.4 : 6.0),
                  .NAME($sformatf("model %0dm16 BL%0d x%0d CL%0d", (ENGINE == 1) ? 512 : 256, BURST_LEN, READ_BURSTS, CAS_LAT))) u_sdram (
        .clk(o_sd_clk), .cke(o_sd_cke), .cs_n(o_sd_cs_n), .ras_n(o_sd_ras_n), .cas_n(o_sd_cas_n),
        .we_n(o_sd_we_n), .ldqm(o_sd_ldqm), .udqm(o_sd_udqm), .ba(o_sd_bs), .a(o_sd_a),
        .dq_in(t_sd_dq), .ctl_oe(g_dut.u_dut.r_dq_oe), .dq_out(m_dq), .dq_oe(m_oe),
        .n_viol(n_viol), .n_act(n_act), .n_read(n_read), .n_write(n_write), .n_ref(n_ref), .n_wbeat(n_wbeat));

    //-----------------------------------------------------------------------------------
    // Scoreboard
    //-----------------------------------------------------------------------------------
    string tag;
    int    n_pass = 0, n_fail = 0;

    task automatic chk(input string n, input logic c);
        if (c) begin n_pass++; $display("[PASS] %s: %s", tag, n); end
        else begin n_fail++; o_fail = 1'b1; $display("[FAIL] %s: %s", tag, n); end
    endtask

    // Same initial contents as sdram_model::init_word
    function automatic logic [15:0] init_word(input longint unsigned adr);
        return 16'((adr * 64'h9E37) ^ (adr >> 7) ^ 64'h5A3C);
    endfunction

    logic [15:0] shadow [longint unsigned];
    function automatic logic [15:0] exp_word(input longint unsigned adr);
        return shadow.exists(adr) ? shadow[adr] : init_word(adr);
    endfunction

    // Word k of an access of len words at adr: the aligned block holding adr, wrapping. The
    // block is one burst, or BURST_LEN x READ_BURSTS for a chained read (len > BURST_LEN).
    function automatic longint unsigned beat_adr(input longint unsigned adr, input int k, input int len);
        longint unsigned blk;
        blk = (len > BURST_LEN) ? longint'(RD_MAX) : longint'(BURST_LEN);
        return (adr & ~(blk - 1)) | ((adr + longint'(k)) & (blk - 1));
    endfunction

    // Read beats, sampled on the falling edge
    logic [15:0] rd_got [RD_MAX];
    int          rd_count = 0;
    bit          rd_order_ok = 1'b1;
    always @(negedge clk) begin
        if (o_rd_valid) begin
            if (int'(o_rd_beat) != rd_count) rd_order_ok = 1'b0;
            if (rd_count < RD_MAX) rd_got[rd_count] = o_rd_data;
            rd_count++;
        end
    end

    // Address of each column command (READ/WRITE: CS# low, RAS# high, CAS# low)
    logic [12:0] col_a;
    logic [1:0]  col_bs;
    always @(negedge clk)
        if (!o_sd_cs_n && o_sd_ras_n && !o_sd_cas_n) begin col_a = o_sd_a; col_bs = o_sd_bs; end

    int n_ops = 0, n_rd_ok = 0, n_rd_bad = 0, n_beats_bad = 0, n_order_bad = 0, n_rsp_bad = 0;

    // One command of len words; returns 1 if it completed
    task automatic op(input bit wr, input longint unsigned adr, input int len, input logic [1:0] strb,
                      input bit incr, input logic [15:0] base);
        int g;
        bit bad;
        for (int k = 0; k < BURST_LEN; k++) wbeat[k] = incr ? base + 16'(k) : 16'($urandom);
        @(negedge clk);
        g = 0;
        while (!o_cmd_ready && g < 10_000) begin @(negedge clk); g++; end
        i_cmd_valid = 1'b1;
        i_cmd_write = wr;
        i_cmd_addr  = ADDR_W'(adr);
        i_cmd_len   = LEN_W'(len - 1);
        i_cmd_wstrb = strb;
        rd_count    = 0;
        rd_order_ok = 1'b1;
        @(negedge clk);
        i_cmd_valid = 1'b0;
        g = 0;
        while (!o_rsp_valid && g < 10_000) begin @(negedge clk); g++; end
        n_ops++;
        if (wr) begin
            for (int k = 0; k < len; k++) begin
                longint unsigned a;
                logic [15:0] w;
                a = beat_adr(adr, k, len);
                w = exp_word(a);
                if (strb[0]) w[7:0]  = wbeat[k][7:0];
                if (strb[1]) w[15:8] = wbeat[k][15:8];
                shadow[a] = w;
            end
            if (rd_count != 0) n_beats_bad++;
        end
        else begin
            bad = 1'b0;
            if (rd_count != len) begin n_beats_bad++; bad = 1'b1; end
            if (!rd_order_ok)    begin n_order_bad++; bad = 1'b1; end
            for (int k = 0; k < len && k < rd_count; k++) begin
                if (rd_got[k] !== exp_word(beat_adr(adr, k, len))) begin
                    if (!bad && n_rd_bad < 4)
                        $display("[INFO] %s: read %h beat %0d: %h, expected %h", tag, adr, k, rd_got[k],
                                 exp_word(beat_adr(adr, k, len)));
                    bad = 1'b1;
                end
            end
            if (rd_count > 0 && o_rsp_rdata !== rd_got[0]) n_rsp_bad++;
            if (bad) n_rd_bad++; else n_rd_ok++;
        end
    endtask

    longint unsigned hot [8];               // recently written addresses
    int t;
    initial begin
        longint unsigned a, top;
        int n_rd_bad0;
        tag = $sformatf("ctrl %0dm16 BL%0d%s CL%0d %0d MHz", (ENGINE == 1) ? 512 : 256, BURST_LEN,
                        READ_BURSTS > 1 ? $sformatf(" x%0d", READ_BURSTS) : "", CAS_LAT, CLK_HZ / 1_000_000);
        void'($urandom(SEED));
        for (int k = 0; k < BURST_LEN; k++) wbeat[k] = '0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        t = 0; while (!o_init_done && t < 50_000) begin @(negedge clk); t++; end
        chk("JEDEC init completes", o_init_done);

        // Addressing: top address -> bank 3, all-ones column (A9 = die-select for 512m16)
        top = (longint'(1) << ADDR_W) - 1;
        op(1'b1, top, 1, 2'b11, 1'b0, 16'h0);
        op(1'b0, top, 1, 2'b11, 1'b0, 16'h0);
        chk("column command carries the start column",  col_a[COL_BITS-1:0] == {COL_BITS{1'b1}});
        if (ENGINE == 1) chk("column A9 = die-select (=1)", col_a[9] == 1'b1);
        chk("column A10 = auto-precharge",              col_a[10] == 1'b1);
        chk("bank from the top address bits (=3)",      col_bs == 2'b11);
        chk("single-word write then read",              n_rd_bad == 0 && n_rd_ok == 1);

        // Full burst of an incrementing DQ pattern, read back in order
        a = longint'(32'h0012_3450) & top & ~longint'(BURST_LEN - 1);
        op(1'b1, a, BURST_LEN, 2'b11, 1'b1, 16'h1000);
        n_rd_bad0 = n_rd_bad;
        op(1'b0, a, BURST_LEN, 2'b11, 1'b0, 16'h0);
        chk($sformatf("%0d-word incrementing burst written and read back", BURST_LEN), n_rd_bad == n_rd_bad0);
        if (BURST_LEN > 1) begin
            // A burst that starts mid-block wraps within the block
            n_rd_bad0 = n_rd_bad;
            op(1'b0, a + 3 % BURST_LEN, BURST_LEN, 2'b11, 1'b0, 16'h0);
            chk("burst starting mid-block reads in wrap order", n_rd_bad == n_rd_bad0);
            // A 1-word write must leave the rest of its block alone (beats past len masked)
            op(1'b1, a + 1, 1, 2'b11, 1'b1, 16'h7777);
            n_rd_bad0 = n_rd_bad;
            op(1'b0, a, BURST_LEN, 2'b11, 1'b0, 16'h0);
            chk("short burst leaves the rest of the block alone", n_rd_bad == n_rd_bad0);
        end
        if (READ_BURSTS > 1) begin
            // Chained read: the whole block written burst by burst, read with one ACTIVE,
            // from its first burst and from a later one (wrapping within the block)
            int act0;
            a = longint'(32'h0045_6780) & top & ~longint'(RD_MAX - 1);
            for (int j = 0; j < READ_BURSTS; j++)
                op(1'b1, a + longint'(j * BURST_LEN), BURST_LEN, 2'b11, 1'b1, 16'h2000 + 16'(j * BURST_LEN));
            n_rd_bad0 = n_rd_bad;
            act0 = n_act;
            op(1'b0, a, RD_MAX, 2'b11, 1'b0, 16'h0);
            chk($sformatf("%0d-word chained read (%0d bursts) reads the block in order", RD_MAX, READ_BURSTS),
                n_rd_bad == n_rd_bad0);
            chk("chained read opens its row once", n_act == act0 + 1);
            n_rd_bad0 = n_rd_bad;
            op(1'b0, a + longint'(BURST_LEN), RD_MAX, 2'b11, 1'b0, 16'h0);
            chk("chained read from a later burst wraps within the block", n_rd_bad == n_rd_bad0);
            n_rd_bad0 = n_rd_bad;
            op(1'b0, a + longint'(BURST_LEN), BURST_LEN + 1, 2'b11, 1'b0, 16'h0);
            chk("chained read returns exactly len beats", n_rd_bad == n_rd_bad0);
            a = longint'(32'h0012_3450) & top & ~longint'(BURST_LEN - 1);
        end
        // Byte strobes
        op(1'b1, a, 1, 2'b01, 1'b1, 16'hAB01);
        op(1'b1, a, 1, 2'b10, 1'b1, 16'hCD02);
        n_rd_bad0 = n_rd_bad;
        op(1'b0, a, 1, 2'b11, 1'b0, 16'h0);
        chk("byte strobes", n_rd_bad == n_rd_bad0);

        // Random commands of every length, half of them on recently written blocks
        for (int k = 0; k < 8; k++) hot[k] = longint'($urandom) & top;
        n_rd_bad0 = n_rd_bad;
        for (int i = 0; i < N_OPS; i++) begin
            bit wr;
            int len;
            wr  = $urandom_range(0, 1);
            len = $urandom_range(1, wr ? BURST_LEN : RD_MAX);
            a   = ($urandom_range(0, 1) == 1) ? hot[$urandom_range(0, 7)] : (longint'({$urandom, $urandom}) & top);
            if ($urandom_range(0, 3) != 0) a = a & ~longint'(BURST_LEN - 1);
            if (len > BURST_LEN) a = a & ~longint'(BURST_LEN - 1);   // chained reads start burst-aligned
            if (wr) hot[$urandom_range(0, 7)] = a;
            op(wr, a, len, wr ? 2'($urandom_range(0, 3)) : 2'b11, $urandom_range(0, 1), 16'($urandom));
        end
        chk($sformatf("%0d random commands: read data", N_OPS), n_rd_bad == n_rd_bad0);
        chk("read beats: exactly len per read, none for writes", n_beats_bad == 0);
        chk("read beats in order",                       n_order_bad == 0);
        chk("o_rsp_rdata is read beat 0",                n_rsp_bad == 0);
        chk("AUTO REFRESH during the traffic",           n_ref > 0);
        chk($sformatf("sdram_model: no protocol or timing violations (%0d ACT, %0d RD, %0d WR, %0d REF)",
                      n_act, n_read, n_write, n_ref), n_viol == 0);
        $display("[INFO] %s: %0d checks, %0d failed", tag, n_pass + n_fail, n_fail);
        o_done <= 1'b1;
    end
endmodule
`default_nettype wire
