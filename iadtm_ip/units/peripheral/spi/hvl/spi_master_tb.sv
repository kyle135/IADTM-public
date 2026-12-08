//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        spi_master_tb.sv
// Module:      spi_master_tb
// Description: Directed, self-checking testbench for the spi_master core.
//
//              Part 1 (spi_master_tb): a lightweight mode-0 slave samples MOSI on the
//              leading (rising) SCLK edge while the master is driving (o_spi_dir=1) and
//              launches a read pattern on MISO MSB-first on the trailing edge during the
//              read phase (o_spi_dir=0). Covers reset/idle, a full write
//              (command+address+data), a read, and a command-only transaction.
//
//              Part 2 (spi_mode_harness): a strict-timing slave for each of the four SPI
//              modes (CPOL x CPHA) at two clock ratios. The slave samples MOSI on its
//              sample edge, launches MISO on the other edge, drives MISO valid only in a
//              window around its sample edge (inverted outside it), and checks MOSI and CS
//              setup/hold, so a master that samples or shifts on the wrong edge fails.
//
//              Part 3 (spi_quad_harness): the quad I/O, dummy-clock and CS-hold options
//              against spi_nor_model (hvl/spi_nor_model.sv), a pin-level flash, in SPI
//              modes 0 and 3 at both clock ratios: 1-1-1, fast 1-1-1, 1-1-4 and 1-4-4 reads
//              (1, 3, 8 and 10 dummy clocks), held bursts in each lane mode, a quad read
//              without an address, single-lane commands after quad reads, and writes with
//              a burst, with dummy clocks and with the quad data option set (writes stay
//              single-lane). Each checks the data, the command, address
//              and clock counts the flash saw, one CS assertion per burst, and the model's
//              contention, undriven-lane, W#/HOLD#, mode-bit and setup/hold checks.
//
//              Runs under Verilator (`make verilator_all`).
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

//---------------------------------------------------------------------------------------
// Strict-timing SPI mode harness: one spi_master + one slave model.
//   SAMPLE edge: leading edge for CPHA=0, trailing edge for CPHA=1 (the slave samples MOSI
//   there and expects the master to sample MISO there). The slave launches MISO on the other
//   edge, TV after it, holds it valid until MARGIN after the sample edge, then drives the
//   inverse bit until the next launch.
//---------------------------------------------------------------------------------------
module spi_mode_harness
#(  parameter int  CPOL   = 0,
    parameter int  CPHA   = 0,
    parameter int  CD     = 15,       // AXI clocks per SCLK half period
    parameter real CLK_NS = 3.333     // AXI clock period in ns
)  (
    output logic        o_done,
    output logic [15:0] o_checks,
    output logic [15:0] o_fails
);
    localparam int  SC = 8, SA = 8, SD = 32;
    localparam real HALF   = CD * CLK_NS;     // SCLK half period
    localparam real MARGIN = HALF / 4.0;      // minimum data-transition distance from the sample edge
    localparam real TV     = HALF / 10.0;     // slave MISO output delay after its launch edge
    localparam logic SAMPLE_LVL = (CPOL == CPHA);   // SCLK level just after the sample edge

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic          clk = 1'b0;
    logic          rst_n = 1'b0;
    logic          start = 1'b0;
    wire           done;
    logic [SD-1:0] dato = '0;
    wire  [SD-1:0] dati;
    logic [SC-1:0] cmd = '0;
    logic [SA-1:0] adr = '0;
    logic          adr_en = 1'b1, dat_en = 1'b1;
    wire  [0:0]    cs;
    wire           sclk, mosi, dir;
    logic          miso = 1'b0;

    always #(CLK_NS / 2.0) clk = ~clk;

    spi_master #(
        .AXI_CLK_IN_MHZ(2 * CD), .SPI_CLK_IN_MHZ(1),
        .SC(SC), .SA(SA), .SD(SD), .CPOL(CPOL), .CPHA(CPHA), .NUM_CS(1)
    ) u_master (
        .o_spi_cs   (cs),     .o_spi_sclk (sclk),  .o_spi_mosi (mosi),
        .i_spi_miso (miso),   .o_spi_dir  (dir),
        .i_clk      (clk),    .i_rst_n     (rst_n), .i_spi_start(start),
        .o_spi_done (done),   .i_spi_dato (dato),  .o_spi_dati (dati),
        .i_spi_cmd  (cmd),    .i_spi_adr  (adr),   .i_spi_cs_sel(1'b0),
        .i_spi_adr_en(adr_en), .i_spi_dat_en(dat_en),
        .o_spi_io   (),       .o_spi_io_oe(),      .i_spi_io   (4'b0000),
        .i_spi_adr_quad(1'b0), .i_spi_dat_quad(1'b0), .i_spi_dummy(5'd0),
        .i_spi_cs_hold(1'b0), .o_spi_held()
    );

    //-----------------------------------------------------------------------------------
    // Scoring
    //-----------------------------------------------------------------------------------
    int checks = 0;
    int fails  = 0;
    int timing_violations = 0;

    task automatic check(input string name, input logic cond);
        checks++;
        if (cond) $display("[PASS] mode%0d CD=%0d %s", CPOL * 2 + CPHA, CD, name);
        else begin
            fails++;
            $display("[FAIL] mode%0d CD=%0d %s", CPOL * 2 + CPHA, CD, name);
        end
    endtask

    task automatic violation(input string what);
        timing_violations++;
        if (timing_violations <= 3)
            $display("[VIOL] mode%0d CD=%0d %s @%0t", CPOL * 2 + CPHA, CD, what, $realtime);
    endtask

    //-----------------------------------------------------------------------------------
    // Slave model. The master's combinational outputs (o_spi_cs, o_spi_mosi) can glitch for
    // zero time when their inputs change, so every observation is taken SETTLE after the
    // triggering event and transitions are recorded only when the settled value changed.
    //-----------------------------------------------------------------------------------
    localparam realtime SETTLE = 0.001;         // 1 ps
    logic [SC+SA+SD-1:0] rx = '0;
    int                  rx_count = 0;
    int                  rx_limit = 0;      // master-driven bits to capture
    int                  data_start = 0;    // sample count at which MISO data starts
    logic                slave_read = 1'b0;
    logic [SD-1:0]       slave_word = '0;
    logic                miso_bit = 1'b0;
    logic                sampled = 1'b0;
    logic                cs_settled = 1'b1, mosi_settled = 1'b0;
    realtime             t_mosi_chg = 0, t_sample = 0, t_cs_fall = 0, t_edge = 0;

    always @(mosi) begin
        #(SETTLE);
        if (mosi !== mosi_settled) begin
            mosi_settled = mosi;
            t_mosi_chg   = $realtime - SETTLE;
            if (cs_settled === 1'b0 && sampled && (t_mosi_chg - t_sample) < MARGIN)
                violation("MOSI hold");
        end
    end

    always @(cs) begin
        #(SETTLE);
        if (cs[0] !== cs_settled) begin
            cs_settled = cs[0];
            if (cs_settled === 1'b0) begin                       // CS asserted
                t_cs_fall = $realtime - SETTLE;
                sampled   = 1'b0;
                rx_count  = 0;
                rx        = '0;
                if (sclk !== 1'(CPOL)) violation("SCLK not idle at CS assert");
            end
            else begin                                           // CS released
                if (sampled && ($realtime - SETTLE - t_sample) < MARGIN) violation("CS hold");
                if (sclk !== 1'(CPOL)) violation("SCLK not idle at CS release");
                miso <= 1'b0;
            end
        end
    end

    always @(sclk) begin
        t_edge = $realtime;
        #(SETTLE);
        if (cs_settled === 1'b0) begin
            if (sclk === SAMPLE_LVL) begin                       // sample edge
                if (!sampled && (t_edge - t_cs_fall) < MARGIN) violation("CS setup");
                if ((t_edge - t_mosi_chg) < MARGIN)            violation("MOSI setup");
                if (rx_count < rx_limit) rx = {rx[SC+SA+SD-2:0], mosi};
                rx_count++;
                sampled  = 1'b1;
                t_sample = t_edge;
                if (slave_read && rx_count > data_start && rx_count <= data_start + SD)
                    miso <= #(MARGIN) ~miso_bit;                 // data valid only around the edge
            end
            else begin                                           // launch edge
                if (slave_read && rx_count >= data_start && rx_count < data_start + SD) begin
                    miso_bit = slave_word[SD - 1 - (rx_count - data_start)];
                    miso <= #(TV) miso_bit;
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Transaction runner
    //-----------------------------------------------------------------------------------
    task automatic run(input string name,
                       input [SC-1:0] c, input [SA-1:0] a, input [SD-1:0] d,
                       input logic aen, input logic den,
                       input int exp_bits, input int exp_master_bits,
                       input [SC+SA+SD-1:0] exp_rx,
                       input logic is_rd, input [SD-1:0] rd_word);
        logic [SC+SA+SD-1:0] mask;
        begin
            @(negedge clk);
            cmd = c; adr = a; dato = d; adr_en = aen; dat_en = den;
            slave_read = is_rd; slave_word = rd_word;
            data_start = SC + (aen ? SA : 0);
            rx_limit   = exp_master_bits;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;
            wait (done === 1'b0);
            wait (done === 1'b1);
            repeat (3) @(negedge clk);
            mask = ({{(SC+SA+SD-1){1'b0}}, 1'b1} << exp_master_bits) - 1'b1;
            check({name, ": SCLK edge count"}, rx_count == exp_bits);
            check({name, ": MOSI stream"},     (rx & mask) === (exp_rx & mask));
            if (is_rd) check({name, ": MISO capture"}, dati === rd_word);
            check({name, ": SCLK idle level"}, sclk === 1'(CPOL));
            check({name, ": CS released"},     cs === 1'b1);
        end
    endtask

    initial begin
        o_done = 1'b0; o_checks = '0; o_fails = '0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);

        // Full write: command + address + data
        run("write",      8'h01, 8'hA7, 32'h1234_ABCD, 1'b1, 1'b1, 48, 48, {8'h01, 8'hA7, 32'h1234_ABCD}, 1'b0, '0);
        // Full read: command + address, then 32 bits from MISO
        run("read",       8'h05, 8'h3C, 32'h0,         1'b1, 1'b1, 48, 16, {8'h05, 8'h3C},                 1'b1, 32'hC3A5_96E1);
        // Command only
        run("cmd-only",   8'h01, 8'h00, 32'h0,         1'b0, 1'b0,  8,  8, {8'h01},                        1'b0, '0);
        // Command + address only
        run("cmd+adr",    8'h01, 8'h5A, 32'h0,         1'b1, 1'b0, 16, 16, {8'h01, 8'h5A},                 1'b0, '0);
        // Command + data (address skipped)
        run("cmd+data",   8'h01, 8'h00, 32'h0F0F_A5A5, 1'b0, 1'b1, 40, 40, {8'h01, 32'h0F0F_A5A5},        1'b0, '0);
        // Read with the address skipped
        run("read-noadr", 8'h05, 8'h00, 32'h0,         1'b0, 1'b1, 40,  8, {8'h05},                        1'b1, 32'h5A5A_0FF0);

        check("no strict-timing violations", timing_violations == 0);
        o_checks = 16'(checks);
        o_fails  = 16'(fails);
        o_done   = 1'b1;
    end
endmodule : spi_mode_harness

//---------------------------------------------------------------------------------------
// Quad I/O harness: one spi_master (SC=8, SA=32, SD=32) + spi_nor_model. SPI mode 0 or 3,
// the two modes a flash supports. A lane neither side drives reads as a pattern that
// changes every clock, so sampling an undriven lane gives wrong data.
//---------------------------------------------------------------------------------------
module spi_quad_harness
#(  parameter int  CPOL   = 0,
    parameter int  CPHA   = 0,
    parameter int  CD     = 15,       // AXI clocks per SCLK half period
    parameter real CLK_NS = 3.333     // AXI clock period in ns
)  (
    output logic        o_done,
    output logic [15:0] o_checks,
    output logic [15:0] o_fails
);
    localparam int SC = 8, SA = 32, SD = 32;

    logic          clk = 1'b0;
    logic          rst_n = 1'b0;
    logic          start = 1'b0;
    wire           done, held;
    logic [SD-1:0] dato = '0;
    wire  [SD-1:0] dati;
    logic [SC-1:0] cmd = '0;
    logic [SA-1:0] adr = '0;
    logic          adr_en = 1'b1, dat_en = 1'b1, adr_quad = 1'b0, dat_quad = 1'b0;
    logic          cs_hold = 1'b0;
    logic [4:0]    dummy = '0;
    wire  [0:0]    cs;
    wire           sclk, mosi, dir;
    wire  [3:0]    m_io, m_oe, f_io, f_oe, lane_in;
    logic [3:0]    float_pat = 4'b1010;

    always #(CLK_NS / 2.0) clk = ~clk;
    always @(posedge clk) float_pat <= ~float_pat;

    // What the master reads: the flash where it drives, else the master's own value,
    // else the floating pattern
    assign lane_in = (f_oe & f_io) | (~f_oe & m_oe & m_io) | (~f_oe & ~m_oe & float_pat);

    spi_master #(
        .AXI_CLK_IN_MHZ(2 * CD), .SPI_CLK_IN_MHZ(1),
        .SC(SC), .SA(SA), .SD(SD), .CPOL(CPOL), .CPHA(CPHA), .NUM_CS(1)
    ) u_master (
        .o_spi_cs   (cs),     .o_spi_sclk (sclk),  .o_spi_mosi (mosi),
        .i_spi_miso (lane_in[1]), .o_spi_dir (dir),
        .o_spi_io   (m_io),   .o_spi_io_oe(m_oe),  .i_spi_io   (lane_in),
        .i_clk      (clk),    .i_rst_n    (rst_n), .i_spi_start(start),
        .o_spi_done (done),   .i_spi_dato (dato),  .o_spi_dati (dati),
        .i_spi_cmd  (cmd),    .i_spi_adr  (adr),   .i_spi_cs_sel(1'b0),
        .i_spi_adr_en(adr_en), .i_spi_dat_en(dat_en),
        .i_spi_adr_quad(adr_quad), .i_spi_dat_quad(dat_quad), .i_spi_dummy(dummy),
        .i_spi_cs_hold(cs_hold), .o_spi_held(held)
    );

    logic [7:0]   cfg_cmd = '0;
    logic [2:0]   cfg_adr_lanes = '0, cfg_dat_lanes = '0;
    logic [4:0]   cfg_dummy = '0;
    logic         cfg_write = 1'b0;
    int           n_cs, n_rise, n_viol;
    wire  [7:0]   rx_cmd;
    wire  [31:0]  rx_adr;
    wire  [127:0] rx_wdata;

    spi_nor_model #(.HALF(CD * CLK_NS), .TDIS(CLK_NS / 3.0)) u_flash (
        .sclk(sclk), .cs_n(cs[0]), .m_io(m_io), .m_oe(m_oe), .f_io(f_io), .f_oe(f_oe),
        .cfg_cmd(cfg_cmd), .cfg_adr_lanes(cfg_adr_lanes), .cfg_dat_lanes(cfg_dat_lanes),
        .cfg_dummy(cfg_dummy), .cfg_write(cfg_write),
        .n_cs(n_cs), .n_rise(n_rise), .rx_cmd(rx_cmd), .rx_adr(rx_adr), .rx_wdata(rx_wdata),
        .n_viol(n_viol)
    );

    // Same byte stream as spi_nor_model::mem_byte
    function automatic logic [7:0] mem_byte(input logic [31:0] a);
        return (a[7:0] * 8'd37) ^ a[15:8] ^ {a[18:16], 5'b10101} ^ 8'h3C;
    endfunction

    function automatic logic [31:0] mem_word(input logic [31:0] a);
        return {mem_byte(a), mem_byte(a + 1), mem_byte(a + 2), mem_byte(a + 3)};
    endfunction

    //-----------------------------------------------------------------------------------
    // Scoring
    //-----------------------------------------------------------------------------------
    int checks = 0;
    int fails  = 0;
    int mosi_mismatch = 0;

    task automatic check(input string name, input logic cond);
        checks++;
        if (cond) $display("[PASS] quad mode%0d CD=%0d %s", CPOL * 2 + CPHA, CD, name);
        else begin
            fails++;
            $display("[FAIL] quad mode%0d CD=%0d %s", CPOL * 2 + CPHA, CD, name);
        end
    endtask

    // IO0 is always o_spi_mosi
    always @(mosi or m_io) begin
        #0.001;
        if (mosi !== m_io[0]) mosi_mismatch++;
    end

    //-----------------------------------------------------------------------------------
    // One transaction, or a held burst of nwords words. adr_lanes / dat_lanes: 0 = phase
    // skipped, 1 or 4 lanes. Command 0x01 is a write (spi_master's direction rule).
    //-----------------------------------------------------------------------------------
    task automatic word(input logic [SD-1:0] wd);
        @(negedge clk);
        dato  = wd;
        start = 1'b1;
        @(negedge clk);
        start = 1'b0;
        wait (done === 1'b0);
        wait (done === 1'b1);
        repeat (2) @(negedge clk);
    endtask

    task automatic burst(input string name, input logic [7:0] c, input logic [31:0] a,
                         input int adr_lanes, input int dat_lanes, input int dmy,
                         input int nwords, input bit force_dat_quad = 1'b0);
        int            n_cs0  = n_cs;
        bit            wr     = (c == 8'h01);
        int            words  = (dat_lanes != 0) ? nwords : 1;
        int            clks;
        logic [127:0]  wexp   = '0;
        logic [127:0]  wmask;
        logic [SD-1:0] wd;
        bit            ok     = 1'b1;
        bit            held_ok = 1'b1;
        @(negedge clk);
        cmd      = c;              adr      = a;
        adr_en   = (adr_lanes != 0); dat_en = (dat_lanes != 0);
        adr_quad = (adr_lanes == 4); dat_quad = (dat_lanes == 4) || force_dat_quad;
        dummy    = 5'(dmy);
        cs_hold  = (words > 1);
        cfg_cmd  = c;              cfg_adr_lanes = 3'(adr_lanes); cfg_dat_lanes = 3'(dat_lanes);
        cfg_dummy = 5'(dmy);       cfg_write = wr;
        for (int w = 0; w < words; w++) begin
            if (w > 0 && !(held === 1'b1 && cs[0] === 1'b0)) held_ok = 1'b0;
            wd = $urandom;
            word(wd);
            wexp = {wexp[95:0], wd};
            if (dat_lanes != 0 && !wr && dati !== mem_word(a + 32'(4 * w))) begin
                if (ok) $display("[INFO] %s word %0d: got %h, expected %h", name, w, dati, mem_word(a + 32'(4 * w)));
                ok = 1'b0;
            end
        end
        if (words > 1) begin
            if (!(held === 1'b1 && cs[0] === 1'b0)) held_ok = 1'b0;
            @(negedge clk);
            cs_hold = 1'b0;
            repeat (3) @(negedge clk);
        end
        clks = 8 + ((adr_lanes != 0) ? 32 / adr_lanes : 0)
                 + ((dat_lanes != 0) ? dmy + words * (wr ? 32 : 32 / dat_lanes) : 0);
        if (dat_lanes != 0 && !wr) check({name, ": read data"}, ok);
        if (words > 1)             check({name, ": CS held between words"}, held_ok);
        check({name, ": one CS assertion"}, n_cs == n_cs0 + 1);
        check({name, ": SCLK clocks"},      n_rise == clks);
        check({name, ": command"},          rx_cmd === c);
        if (adr_lanes != 0) check({name, ": address"}, rx_adr === a);
        if (wr) begin
            wmask = (words >= 4) ? '1 : ((128'd1 << (32 * words)) - 128'd1);
            check({name, ": write data"}, (rx_wdata & wmask) === (wexp & wmask));
        end
        check({name, ": CS released, SCLK idle"}, cs === 1'b1 && sclk === 1'(CPOL) && held === 1'b0);
    endtask

    initial begin
        o_done = 1'b0; o_checks = '0; o_fails = '0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);

        burst("1-1-1 read",              8'h13, 32'h0012_3456, 1, 1,  0,  1);
        burst("1-1-1 fast read",         8'h0C, 32'h0123_4567, 1, 1,  8,  1);
        burst("1-1-4 read",              8'h6C, 32'h0040_0001, 1, 4,  8,  1);
        burst("1-4-4 read",              8'hEC, 32'h01AB_CDEF, 4, 4, 10,  1);
        burst("1-4-4 read, 1 dummy",     8'hEC, 32'h0000_0003, 4, 4,  1,  1);
        burst("1-4-4 read, 3 dummies",   8'hEC, 32'h00FF_FFFE, 4, 4,  3,  1);
        burst("1-4-4 burst",             8'hEC, 32'h0123_4567, 4, 4, 10, 12);
        burst("1-1-4 burst",             8'h6C, 32'h0000_1001, 1, 4,  8,  5);
        burst("1-1-1 burst",             8'h13, 32'h0000_0100, 1, 1,  0,  4);
        burst("quad read, no address",   8'h5B, 32'h0,         0, 4,  4,  2);
        burst("1-0-1 read after quad",   8'h05, 32'h0,         0, 1,  0,  1);
        burst("command only",            8'h06, 32'h0,         0, 0,  0,  1);
        burst("1-4-4 read again",        8'hEC, 32'h0001_0000, 4, 4, 10,  3);
        burst("write burst",             8'h01, 32'h0000_2000, 1, 1,  0,  3);
        burst("write after dummies",     8'h01, 32'h0000_3000, 1, 1,  2,  1);
        burst("write ignores DAT_QUAD",  8'h01, 32'h0000_4000, 1, 1,  2,  2, 1'b1);

        check("flash model: no violations", n_viol == 0);
        check("IO0 follows o_spi_mosi",     mosi_mismatch == 0);
        o_checks = 16'(checks);
        o_fails  = 16'(fails);
        o_done   = 1'b1;
    end
endmodule : spi_quad_harness

//---------------------------------------------------------------------------------------
// Part 1: mode-0 directed bench
//---------------------------------------------------------------------------------------
module spi_master_tb;

    // Small clock ratio for fast simulation: CP = 4/1 = 4, CD = 2.
    localparam int AXI_CLK_IN_MHZ = 4;
    localparam int SPI_CLK_IN_MHZ = 1;
    localparam int SC = 8, SA = 8, SD = 8;
    localparam int CPOL = 0, CPHA = 0, NUM_CS = 1;
    localparam logic [SC-1:0] WRITE_CMD = 8'h01;
    localparam logic [SC-1:0] READ_CMD  = 8'h05;

    // DUT controller-side signals
    logic          clk = 1'b0;
    logic          rst_n;
    logic          spi_start;
    logic          spi_done;
    logic [SD-1:0] spi_dato, spi_dati;
    logic [SC-1:0] spi_cmd;
    logic [SA-1:0] spi_adr;
    logic          spi_adr_en, spi_dat_en;
    logic          spi_cs_sel = 1'b0;

    // DUT SPI-bus signals
    wire [NUM_CS-1:0] spi_cs;
    wire              spi_sclk;
    wire              spi_mosi;
    wire              spi_dir;
    logic             spi_miso = 1'b0;

    int pass_count = 0;
    int fail_count = 0;

    // 100 MHz sim clock (only the AXI/SPI ratio matters, not the absolute rate)
    always #5 clk = ~clk;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    spi_master #(
        .AXI_CLK_IN_MHZ(AXI_CLK_IN_MHZ), .SPI_CLK_IN_MHZ(SPI_CLK_IN_MHZ),
        .SC(SC), .SA(SA), .SD(SD), .CPOL(CPOL), .CPHA(CPHA), .NUM_CS(NUM_CS)
    ) dut (
        .o_spi_cs   (spi_cs),   .o_spi_sclk (spi_sclk), .o_spi_mosi (spi_mosi),
        .i_spi_miso (spi_miso), .o_spi_dir  (spi_dir),
        .i_clk      (clk),      .i_rst_n     (rst_n),     .i_spi_start(spi_start),
        .o_spi_done (spi_done), .i_spi_dato (spi_dato), .o_spi_dati (spi_dati),
        .i_spi_cmd  (spi_cmd),  .i_spi_adr  (spi_adr),  .i_spi_cs_sel(spi_cs_sel),
        .i_spi_adr_en(spi_adr_en), .i_spi_dat_en(spi_dat_en),
        .o_spi_io   (),         .o_spi_io_oe(),         .i_spi_io   (4'b0000),
        .i_spi_adr_quad(1'b0),  .i_spi_dat_quad(1'b0),  .i_spi_dummy(5'd0),
        .i_spi_cs_hold(1'b0),   .o_spi_held()
    );

    //-----------------------------------------------------------------------------------
    // Mode-0 SPI-slave model
    //   - Sample MOSI on the leading (rising) SCLK edge while the master drives (dir=1).
    //   - Launch rd_pattern MSB-first on MISO on the trailing (falling) edge, starting at
    //     the edge that ends the address phase; the master samples it on the next leading edge.
    //-----------------------------------------------------------------------------------
    logic [SC+SA+SD-1:0] mosi_cap;
    int                  mosi_bits;
    int                  rises;
    logic [SD-1:0]       rd_pattern;
    always @(posedge spi_sclk) begin
        rises = rises + 1;
        if (spi_dir) begin
            mosi_cap  <= {mosi_cap[SC+SA+SD-2:0], spi_mosi};
            mosi_bits <= mosi_bits + 1;
        end
    end

    always @(negedge spi_sclk) begin
        if (rises >= SC + SA && rises < SC + SA + SD)
            spi_miso <= rd_pattern[SD-1 - (rises - (SC + SA))];
    end

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    task automatic check(input string name, input logic cond);
        if (cond) begin pass_count++; $display("[PASS] %s", name); end
        else      begin fail_count++; $display("[FAIL] %s", name); end
    endtask

    task automatic run_txn(input [SC-1:0] cmd, input [SA-1:0] adr, input [SD-1:0] dato,
                           input logic adr_en, input logic dat_en);
        @(negedge clk);
        spi_cmd = cmd; spi_adr = adr; spi_dato = dato;
        spi_adr_en = adr_en; spi_dat_en = dat_en;
        mosi_cap = '0; mosi_bits = 0; rises = 0;
        spi_start = 1'b1;
        @(negedge clk); spi_start = 1'b0;
        wait (spi_done == 1'b0);   // transaction started
        wait (spi_done == 1'b1);   // transaction finished
        @(negedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // Strict-timing mode harnesses: all four modes at CD = 15 (300 MHz / 10 MHz) and CD = 2
    //-----------------------------------------------------------------------------------
    localparam int NH = 12;
    wire        h_done   [0:NH-1];
    wire [15:0] h_checks [0:NH-1];
    wire [15:0] h_fails  [0:NH-1];

    genvar gm;
    generate
        for (gm = 0; gm < 4; gm = gm + 1) begin : G_MODE
            spi_mode_harness #(.CPOL(gm / 2), .CPHA(gm % 2), .CD(15), .CLK_NS(3.333)) u_cd15 (
                .o_done(h_done[gm]),     .o_checks(h_checks[gm]),     .o_fails(h_fails[gm]));
            spi_mode_harness #(.CPOL(gm / 2), .CPHA(gm % 2), .CD(2),  .CLK_NS(10.0)) u_cd2 (
                .o_done(h_done[4 + gm]), .o_checks(h_checks[4 + gm]), .o_fails(h_fails[4 + gm]));
        end
    endgenerate

    // Quad I/O harnesses: SPI modes 0 and 3 at CD = 15 and CD = 2
    spi_quad_harness #(.CPOL(0), .CPHA(0), .CD(15), .CLK_NS(3.333)) u_quad_m0_cd15 (
        .o_done(h_done[8]),  .o_checks(h_checks[8]),  .o_fails(h_fails[8]));
    spi_quad_harness #(.CPOL(1), .CPHA(1), .CD(15), .CLK_NS(3.333)) u_quad_m3_cd15 (
        .o_done(h_done[9]),  .o_checks(h_checks[9]),  .o_fails(h_fails[9]));
    spi_quad_harness #(.CPOL(0), .CPHA(0), .CD(2),  .CLK_NS(10.0))  u_quad_m0_cd2 (
        .o_done(h_done[10]), .o_checks(h_checks[10]), .o_fails(h_fails[10]));
    spi_quad_harness #(.CPOL(1), .CPHA(1), .CD(2),  .CLK_NS(10.0))  u_quad_m3_cd2 (
        .o_done(h_done[11]), .o_checks(h_checks[11]), .o_fails(h_fails[11]));

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    initial begin
        rst_n = 1'b0; spi_start = 1'b0; spi_dato = '0; spi_cmd = '0; spi_adr = '0;
        spi_adr_en = 1'b0; spi_dat_en = 1'b0; rd_pattern = 8'hA5;
        mosi_cap = '0; mosi_bits = 0; rises = 0;
        repeat (4) @(negedge clk);

        // T1 - reset / idle
        check("T1 idle: o_spi_done high after reset", spi_done === 1'b1);
        check("T1 idle: o_spi_cs deasserted (high)",  spi_cs   === 1'b1);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);

        // T2 - full write: command + address + data
        run_txn(WRITE_CMD, 8'h3C, 8'h5A, 1'b1, 1'b1);
        check("T2 write: MOSI bit count == SC+SA+SD", mosi_bits == (SC+SA+SD));
        check("T2 write: MOSI stream == {cmd,adr,data}",
              mosi_cap[SC+SA+SD-1:0] === {WRITE_CMD, 8'h3C, 8'h5A});
        check("T2 write: o_spi_done high after txn", spi_done === 1'b1);
        check("T2 write: o_spi_cs high after txn",   spi_cs   === 1'b1);

        // T3 - read: command + address, then SD bits shifted in from MISO
        rd_pattern = 8'hA5;
        run_txn(READ_CMD, 8'h11, 8'h00, 1'b1, 1'b1);
        check("T3 read: captured data == rd_pattern (0xA5)", spi_dati === 8'hA5);

        // T4 - command-only: address + data phases skipped
        run_txn(WRITE_CMD, 8'h00, 8'h00, 1'b0, 1'b0);
        check("T4 cmd-only: MOSI bit count == SC", mosi_bits == SC);
        check("T4 cmd-only: MOSI stream == cmd",   mosi_cap[SC-1:0] === WRITE_CMD);

        // T5 - strict-timing slaves in all four SPI modes
        $display("--- T5: strict-timing SPI modes 0-3 at CD=15 and CD=2 ---");
        wait (&{h_done[0], h_done[1], h_done[2], h_done[3],
                h_done[4], h_done[5], h_done[6], h_done[7]});
        $display("--- T6: quad I/O, dummy clocks and CS hold against spi_nor_model ---");
        wait (&{h_done[8], h_done[9], h_done[10], h_done[11]});
        for (int h = 0; h < NH; h++) begin
            pass_count += int'(h_checks[h]) - int'(h_fails[h]);
            fail_count += int'(h_fails[h]);
        end

        // Summary
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[spi_master_tb] SIMULATION PASS");
        else                 $display("[spi_master_tb] SIMULATION FAIL");
        if (fail_count != 0) $fatal(1, "spi_master_tb: %0d checks failed", fail_count);
        $finish;
    end

    // Watchdog
    initial begin
        #5000000;
        $fatal(1, "spi_master_tb: timeout (no completion)");
    end

endmodule : spi_master_tb
`default_nettype wire
