//---------------------------------------------------------------------------------------
//  apb_sdram_cdc_tb.sv
//  Self-contained checker for apb_sdram with the board's engines (SD_512M16 by default,
//  SD_256M16 with SD_256M16 = 1) against sdram_model, in SD_ASYNC mode (APB at 20 MHz,
//  controller at 50 MHz across the toggle-handshake CDC, the SDRAM #2 configuration) or in
//  the single-clock mode, for one BURST_LEN.
//
//  Verifies the crossing both ways: init status (50 -> 20), a write command (20 -> 50,
//  completes), a read (20 -> 50, data returned 50 -> 20), and rsp_valid with the
//  completion. Then, through the register interface:
//    BURST_LEN > 1: push 8 (BURST_LEN) words -> one burst write -> one burst read -> pop
//      them in order, with STATUS WCOUNT / WBUF_FULL / RLEFT / RBUF_EMPTY along the way and
//      the last word repeating once all are read; a write of L words uses the last L pushed;
//      CTRL.LEN_LOG2 is stored clamped to log2(BURST_LEN); a 1-word write leaves the rest of
//      its block alone.
//    BURST_LEN = 1: the single-word register file exactly (the last WDATA write is the one
//      written, RDATA repeats, no LEN_LOG2 or burst STATUS bits).
//    Random commands of every length (aligned, and some starting mid-block, which wrap
//      within the BURST_LEN block) with random byte strobes, against a shadow memory.
//  sdram_model checks every SDRAM command's protocol and timing throughout.
//
//  Checker-module form: own clocks/reset/stimulus, sets o_done/o_fail, no $finish.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module apb_sdram_cdc_tb
#(  parameter bit  SD_ASYNC  = 1'b1,        // 1 = controller on its own 50 MHz clock
    parameter int  BURST_LEN = 8,           // apb_sdram BURST_LEN
    parameter bit  SD_256M16 = 1'b0,        // 1 = 256m16 engine, 0 = 512m16 engine
    parameter real PCLK_NS   = 50.0,        // APB clock period
    parameter real SDCLK_NS  = 20.0,        // controller clock period (SD_ASYNC = 1)
    parameter int  N_OPS     = 120,         // random commands
    parameter int  SEED      = 7
)  (output logic o_done = 1'b0, output logic o_fail = 1'b0);

    localparam real CTRL_NS = SD_ASYNC ? SDCLK_NS : PCLK_NS;
    localparam int  CLK_HZ  = int'(1.0e9 / CTRL_NS);
    localparam int  ADDR_W  = SD_256M16 ? 24 : 25;
    localparam int  LMAX    = $clog2(BURST_LEN);

    logic pclk  = 1'b0;  always #(PCLK_NS / 2.0)  pclk  = ~pclk;
    logic sdclk = 1'b0;  always #(SDCLK_NS / 2.0) sdclk = ~sdclk;
    logic presetn = 1'b0;

    logic [7:0]  paddr;  logic [2:0] pprot = 3'b0;  logic [7:0] pselx;
    logic        penable, pwrite;  logic [31:0] pwdata;  logic [3:0] pstrb = 4'hF;
    wire         pready;  wire [31:0] prdata;  wire pslverr;
    wire o_sd_clk,o_sd_cke,o_sd_cs_n,o_sd_ras_n,o_sd_cas_n,o_sd_we_n,o_sd_ldqm,o_sd_udqm;
    wire [1:0] o_sd_bs; wire [12:0] o_sd_a; wire [15:0] io_sd_dq;
    wire [15:0] m_dq; wire m_oe;

    assign io_sd_dq = m_oe ? m_dq : 16'bz;

    apb_sdram #(.CLK_HZ(CLK_HZ), .D(32), .A(8), .O(8), .I(7),
                .SD_512M16(!SD_256M16), .SD_256M16(SD_256M16), .SD_ASYNC(SD_ASYNC),
                .BURST_LEN(BURST_LEN)) dut (
        .i_pclk(pclk), .i_presetn(presetn), .i_sdclk(SD_ASYNC ? sdclk : pclk),
        .i_paddr(paddr), .i_pprot(pprot), .i_pselx(pselx), .i_penable(penable),
        .i_pwrite(pwrite), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr),
        .o_sd_clk(o_sd_clk),.o_sd_cke(o_sd_cke),.o_sd_cs_n(o_sd_cs_n),.o_sd_ras_n(o_sd_ras_n),
        .o_sd_cas_n(o_sd_cas_n),.o_sd_we_n(o_sd_we_n),.o_sd_ldqm(o_sd_ldqm),.o_sd_udqm(o_sd_udqm),
        .o_sd_bs(o_sd_bs),.o_sd_a(o_sd_a),.io_sd_dq(io_sd_dq));

    int n_viol, n_act, n_read, n_write, n_ref, n_wbeat;
    sdram_model #(.COL_BITS(SD_256M16 ? 9 : 10),
                  .NAME($sformatf("model apb_sdram %s BL%0d", SD_ASYNC ? "async" : "sync", BURST_LEN))) u_sdram (
        .clk(o_sd_clk), .cke(o_sd_cke), .cs_n(o_sd_cs_n), .ras_n(o_sd_ras_n), .cas_n(o_sd_cas_n),
        .we_n(o_sd_we_n), .ldqm(o_sd_ldqm), .udqm(o_sd_udqm), .ba(o_sd_bs), .a(o_sd_a),
        .dq_in(io_sd_dq), .ctl_oe(dut.g_ctrl.u_sdram_ctrl.r_dq_oe), .dq_out(m_dq), .dq_oe(m_oe),
        .n_viol(n_viol), .n_act(n_act), .n_read(n_read), .n_write(n_write), .n_ref(n_ref), .n_wbeat(n_wbeat));

    localparam [7:0] STATUS='h04, CTRL='h08, ADDR='h0C, WDATA='h10, WSTRB='h14, RDATA='h18;

    task automatic apb_wr(input [7:0] a, input [31:0] d);
        begin
            @(posedge pclk); paddr<=a; pwdata<=d; pwrite<=1'b1; pselx<=8'h80; penable<=1'b0;
            @(posedge pclk); penable<=1'b1;
            @(posedge pclk); penable<=1'b0; pselx<=8'h00; pwrite<=1'b0;
        end
    endtask
    task automatic apb_rd(input [7:0] a, output [31:0] d);
        begin
            @(posedge pclk); paddr<=a; pwrite<=1'b0; pselx<=8'h80; penable<=1'b0;
            @(posedge pclk); penable<=1'b1;
            @(posedge pclk); d = prdata; penable<=1'b0; pselx<=8'h00;
        end
    endtask

    string tag;
    int    n_pass = 0, n_fail = 0;
    task automatic chk(input string n, input logic c);
        if (c) begin n_pass++; $display("[PASS] %s: %s", tag, n); end
        else begin n_fail++; o_fail = 1'b1; $display("[FAIL] %s: %s", tag, n); end
    endtask

    // Same initial contents as sdram_model::init_word; shadow of what was written
    function automatic logic [15:0] init_word(input longint unsigned adr);
        return 16'((adr * 64'h9E37) ^ (adr >> 7) ^ 64'h5A3C);
    endfunction
    logic [15:0] shadow [longint unsigned];
    function automatic logic [15:0] exp_word(input longint unsigned adr);
        return shadow.exists(adr) ? shadow[adr] : init_word(adr);
    endfunction
    function automatic longint unsigned beat_adr(input longint unsigned adr, input int k);
        return (adr & ~longint'(BURST_LEN - 1)) | ((adr + longint'(k)) & longint'(BURST_LEN - 1));
    endfunction

    // Start a command and poll STATUS until it completes; returns the final STATUS
    task automatic run(input bit wr, input int lg, output logic [31:0] st);
        int t;
        apb_wr(CTRL, 32'(lg << 2) | (wr ? 32'h3 : 32'h1));
        t = 0; do begin apb_rd(STATUS, st); t++; end while (st[3] && t < 5000);
        if (st[3]) chk("command completes", 1'b0);
    endtask

    // Write L = 2^lg words at adr: push them, start, update the shadow
    task automatic burst_write(input longint unsigned adr, input int lg, input logic [1:0] strb,
                               input logic [15:0] w [8], output logic [31:0] st);
        int L;
        L = 1 << lg;
        apb_wr(ADDR, 32'(adr));
        apb_wr(WSTRB, 32'(strb));
        for (int k = 0; k < L; k++) apb_wr(WDATA, 32'(w[k]));
        run(1'b1, lg, st);
        for (int k = 0; k < L; k++) begin
            logic [15:0] e;
            e = exp_word(beat_adr(adr, k));
            if (strb[0]) e[7:0]  = w[k][7:0];
            if (strb[1]) e[15:8] = w[k][15:8];
            shadow[beat_adr(adr, k)] = e;
        end
    endtask

    // Read L words at adr; returns 1 if every RDATA word matched
    task automatic burst_read(input longint unsigned adr, input int lg, output bit ok);
        logic [31:0] st, v;
        int L;
        L = 1 << lg;
        apb_wr(ADDR, 32'(adr));
        run(1'b0, lg, st);
        ok = 1'b1;
        for (int k = 0; k < L; k++) begin
            apb_rd(RDATA, v);
            if (v[15:0] !== exp_word(beat_adr(adr, k))) begin
                if (ok) $display("[INFO] %s: read %h word %0d: %h, expected %h", tag, adr, k, v[15:0],
                                 exp_word(beat_adr(adr, k)));
                ok = 1'b0;
            end
        end
    endtask

    logic [31:0] v, st; int t;
    logic [15:0] w [8];
    bit ok, all_ok;
    initial begin
        longint unsigned a;
        int bad;
        tag = $sformatf("apb_sdram %s %0dm16 BL%0d", SD_ASYNC ? "async 20/50 MHz" : "sync", SD_256M16 ? 256 : 512, BURST_LEN);
        void'($urandom(SEED));
        paddr=0; pselx=0; penable=0; pwrite=0; pwdata=0;
        repeat(4) @(posedge pclk); presetn <= 1'b1;
        // init_done crosses 50 -> 20 (status sync)
        t=0; do begin apb_rd(STATUS,v); t++; end while(!v[0] && t<20000);
        chk("init_done via CDC status sync", v[0]);
        // WRITE crosses 20 -> 50 and completes (cmd_pending returns to 0)
        apb_wr(ADDR,32'h0001234); apb_wr(WDATA,32'h0000_BEEF); apb_wr(WSTRB,32'h3);
        run(1'b1, 0, st);
        chk("write completes across CDC (cmd_pending cleared, rsp_valid set)", !st[3] && st[2]);
        shadow[64'h0001234] = 16'hBEEF;
        // READ crosses 20 -> 50; captured data returns 50 -> 20
        apb_wr(ADDR,32'h0001234);
        run(1'b0, 0, st);
        chk("read completes across CDC (cmd_pending cleared, rsp_valid set)", !st[3] && st[2]);
        apb_rd(RDATA,v);
        chk("read data returned across CDC (=0xBEEF)", v[15:0]==16'hBEEF);
        apb_rd(RDATA,v);
        chk("RDATA repeats the last word", v[15:0]==16'hBEEF);

        if (BURST_LEN == 1) begin
            // Single-word register file exactly: the last WDATA write wins
            apb_wr(ADDR, 32'h0000_0040); apb_wr(WDATA, 32'h1111); apb_wr(WDATA, 32'h2222);
            apb_rd(WDATA, v);
            chk("WDATA reads back the last write", v[15:0] == 16'h2222);
            run(1'b1, 0, st);
            shadow[64'h40] = 16'h2222;
            burst_read(64'h40, 0, ok);
            chk("the last WDATA write is the one written", ok);
            apb_wr(CTRL, 32'h0000_000C);                // LEN_LOG2 = 3, no start
            apb_rd(CTRL, v);
            chk("no LEN_LOG2 field (CTRL[3:2] reads 0)", v[3:2] == 2'b00);
            apb_rd(STATUS, v);
            chk("no burst STATUS bits (STATUS[15:4] reads 0)", v[15:4] == '0);
        end
        else begin
            // push BURST_LEN words -> burst write -> burst read -> pop them
            a = 64'h0012_3400;
            for (int k = 0; k < 8; k++) w[k] = 16'hA000 + 16'(k * 16'h0111);
            apb_wr(ADDR, 32'(a)); apb_wr(WSTRB, 32'h3);
            for (int k = 0; k < BURST_LEN; k++) apb_wr(WDATA, 32'(w[k]));
            apb_rd(STATUS, v);
            chk($sformatf("STATUS after %0d pushes: WCOUNT = %0d, WBUF_FULL", BURST_LEN, BURST_LEN),
                v[11:8] == 4'(BURST_LEN) && v[4]);
            run(1'b1, LMAX, st);
            chk("STATUS after the start: WCOUNT = 0", st[11:8] == 4'd0 && !st[4]);
            for (int k = 0; k < BURST_LEN; k++) shadow[a + k] = w[k];
            apb_wr(ADDR, 32'(a));
            run(1'b0, LMAX, st);
            chk($sformatf("STATUS after the read: RLEFT = %0d, not RBUF_EMPTY", BURST_LEN),
                st[15:12] == 4'(BURST_LEN) && !st[5]);
            all_ok = 1'b1;
            for (int k = 0; k < BURST_LEN; k++) begin
                apb_rd(RDATA, v);
                if (v[15:0] !== w[k]) all_ok = 1'b0;
            end
            chk($sformatf("push %0d -> burst write -> burst read -> pop %0d in order", BURST_LEN, BURST_LEN), all_ok);
            apb_rd(STATUS, v);
            chk("STATUS after the pops: RLEFT = 0, RBUF_EMPTY", v[15:12] == 4'd0 && v[5]);
            apb_rd(RDATA, v);
            chk("RDATA repeats the last word once all are read", v[15:0] == w[BURST_LEN - 1]);
            // A write of L words uses the last L pushed
            apb_wr(ADDR, 32'(a + 64'h20));
            for (int k = 0; k < 5; k++) apb_wr(WDATA, 32'h0000_5500 + 32'(k));
            run(1'b1, 1, st);
            shadow[a + 64'h20] = 16'h5503;
            shadow[a + 64'h21] = 16'h5504;
            burst_read(a + 64'h20, 1, ok);
            chk("a 2-word write uses the last 2 words pushed", ok);
            // CTRL.LEN_LOG2 is clamped to log2(BURST_LEN)
            apb_wr(CTRL, 32'h0000_000C);
            apb_rd(CTRL, v);
            chk($sformatf("CTRL.LEN_LOG2 = 3 reads back as %0d", LMAX), v[3:2] == 2'(LMAX));
            // A 1-word write leaves the rest of its block alone
            for (int k = 0; k < 8; k++) w[k] = 16'h7700 + 16'(k);
            burst_write(a + 1, 0, 2'b11, w, st);
            burst_read(a, LMAX, ok);
            chk("a 1-word write leaves the rest of its block alone", ok);
        end

        // Random commands of every length
        bad = 0;
        for (int i = 0; i < N_OPS; i++) begin
            int lg;
            lg = $urandom_range(0, LMAX);
            a  = longint'({$urandom, $urandom}) & ((longint'(1) << ADDR_W) - 1);
            if ($urandom_range(0, 1) == 1) a = a & 64'hFFF;                       // revisit a small range
            if ($urandom_range(0, 4) != 0) a = a & ~longint'((1 << lg) - 1);       // mostly aligned
            if ($urandom_range(0, 1) == 1) begin
                for (int k = 0; k < 8; k++) w[k] = 16'($urandom);
                burst_write(a, lg, 2'($urandom_range(1, 3)), w, st);
            end
            else begin
                burst_read(a, lg, ok);
                if (!ok) bad++;
            end
        end
        chk($sformatf("%0d random commands of every length: read data", N_OPS), bad == 0);
        chk($sformatf("sdram_model: no protocol or timing violations (%0d ACT, %0d RD, %0d WR, %0d REF)",
                      n_act, n_read, n_write, n_ref), n_viol == 0);
        $display("[INFO] %s: %0d checks, %0d failed", tag, n_pass + n_fail, n_fail);
        o_done <= 1'b1;
    end
endmodule
`default_nettype wire
