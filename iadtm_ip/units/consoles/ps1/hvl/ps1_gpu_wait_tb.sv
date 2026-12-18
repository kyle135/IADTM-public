//---------------------------------------------------------------------------------------
// File Name: ps1_gpu_wait_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: The GPU waiting for VRAM (make gpu_wait_smoke, FEAT-091 step 1)
//      Two GPUs take the same GP0 and GP1 stream: u_ref with VRAM on chip (EXT_VRAM = 0),
//      u_dut with VRAM outside (EXT_VRAM = 1) on ps1_vram_wait_model, which turns
//      requests away and delays reads at random. Their VRAM must come out equal, and so
//      must every GPUREAD word (C0h and GP1 10h-1Fh) and every GPUSTAT read at an idle
//      point (bits 13 and 31 follow the video timing and are left out).
//      The stream starts by writing random texels and CLUTs to x 512-1023 of rows 0-63
//      and 256-319, then mixes random E1h-E6h, fills, A0h, C0h, 80h, flat, shaded and
//      textured rectangles, triangles and quads, lines and polylines, 01h, 1Fh, no-ops
//      and GP1 00h-10h, as the trace suites' GPU programs (rect, tri, shade, texrect,
//      texpoly, lines, vram and their random versions) do, but with many more of each.
//      Words go in through the DMA port as fast as the FIFO takes them, with random
//      gaps; a GP1 write waits until the GPU is idle, as the results would otherwise
//      depend on each GPU's speed. +SEED=n, +N=primitives, +P_REJ=percent, +P_DLY=percent.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

package ps1_gpu_wait_pkg;
    typedef enum logic [2:0] { OP_GP0, OP_GP1, OP_READ, OP_INFO, OP_STAT } op_kind_t;
    typedef struct packed {
        op_kind_t    kind;
        logic [31:0] w;                 // the word, or the number of GPUREAD words
    } op_t;
endpackage

// VRAM that turns a request away (i_vram_wait high in its cycle) or takes a read and
// holds the wait for 1-24 cycles before its data appear, as the GPU's header allows
module ps1_vram_wait_model
#(
    parameter int P_REJ = 25,           // percent of requests turned away
    parameter int P_DLY = 40            // percent of taken reads delayed
)
(
    input  wire         i_clk,
    input  wire         i_en,           // 0: no waits
    input  wire         i_we,
    input  wire  [18:0] i_waddr,
    input  wire  [15:0] i_wdat,
    input  wire         i_re,
    input  wire  [18:0] i_raddr,
    output wire  [15:0] o_rdat,
    output wire         o_wait,
    input  wire  [18:0] i_vaddr,
    output wire  [15:0] o_vdat
);
    int          p_rej = P_REJ, p_dly = P_DLY;
    logic [ 4:0] r_cnt = '0;            // cycles of wait left for a delayed read
    logic [18:0] r_paddr;
    logic        r_rej = 1'b0;          // this cycle's request is turned away
    wire         w_req  = i_we || i_re;
    assign o_wait = (r_cnt != 5'd0) || (w_req && r_rej);
    wire         w_take = w_req && !o_wait;
    logic        w_delay;               // this taken read is delayed
    logic [ 4:0] r_dly_len;
    always_comb w_delay = i_re && !i_we && (r_dly_len != 5'd0);

    // the memory: a write when taken; a read when taken undelayed, or in the last cycle
    // of a delay, so its data are there in the first cycle without the wait
    wire         m_we    = w_take && i_we;
    wire         m_re    = (w_take && i_re && !w_delay) || (r_cnt == 5'd1);
    wire  [18:0] m_raddr = (r_cnt == 5'd1) ? r_paddr : i_raddr;
    ps1_vram #( .ROWS ( 512 ) ) u_vram (
        .i_clk ( i_clk ), .i_we ( m_we ), .i_waddr ( i_waddr ), .i_wdat ( i_wdat ),
        .i_re ( m_re ), .i_raddr ( m_raddr ), .o_rdat ( o_rdat ),
        .i_vclk ( i_clk ), .i_vaddr ( i_vaddr ), .o_vdat ( o_vdat ));

    // counts, for the bench's report
    longint n_rej = 0, n_dly = 0, n_wait = 0, n_take = 0;
    always_ff @(posedge i_clk) begin
        r_rej     <= i_en && ($urandom_range(99) < p_rej);
        r_dly_len <= (i_en && $urandom_range(99) < p_dly)
                     ? (($urandom_range(7) == 0) ? 5'($urandom_range(24, 9)) : 5'($urandom_range(8, 1)))
                     : 5'd0;
        if (r_cnt != 5'd0) r_cnt <= r_cnt - 5'd1;
        else if (w_take && w_delay) begin
            r_cnt   <= r_dly_len;
            r_paddr <= i_raddr;
        end
        if (o_wait) n_wait++;
        if (w_req && r_rej && r_cnt == 5'd0) n_rej++;
        if (w_take) n_take++;
        if (w_take && w_delay) n_dly++;
    end
endmodule

// One GPU's driver: GP0 words through the DMA port, GP1 and GPUREAD through the bus,
// acting on the falling edge
module ps1_gpu_wait_drv (
    input  wire         i_clk,
    output logic        o_sel = 1'b0,
    output logic        o_gp1 = 1'b0,
    output logic [31:0] o_wdat = '0,
    output logic        o_we = 1'b0,
    output logic        o_re = 1'b0,
    input  wire  [31:0] i_rdat,
    input  wire         i_ack,
    output logic        o_dma_wr = 1'b0,
    output logic [31:0] o_dma_wdat = '0,
    input  wire         i_dma_wrdy
);
    import ps1_gpu_wait_pkg::*;
    logic [31:0] results [$];
    bit          done = 1'b0;

    task automatic bus(input bit gp1, input bit we, input logic [31:0] wdat, output logic [31:0] rdat);
        o_sel = 1'b1;  o_gp1 = gp1;  o_we = we;  o_re = !we;  o_wdat = wdat;
        do @(negedge i_clk); while (!i_ack);
        rdat = i_rdat;
        o_sel = 1'b0;  o_we = 1'b0;  o_re = 1'b0;
        @(negedge i_clk);
    endtask

    task automatic stat(output logic [31:0] s);
        bus(1'b1, 1'b0, '0, s);
    endtask

    task automatic wait_idle();
        logic [31:0] s;
        do stat(s); while (!s[26]);
    endtask

    task automatic run(input op_t ops [$]);
        logic [31:0] r;
        @(negedge i_clk);
        foreach (ops[i]) begin
            case (ops[i].kind)
                OP_GP0: begin
                    while (!i_dma_wrdy) @(negedge i_clk);
                    o_dma_wr = 1'b1;  o_dma_wdat = ops[i].w;
                    @(negedge i_clk);
                    o_dma_wr = 1'b0;
                    if ($urandom_range(7) == 0) repeat ($urandom_range(6)) @(negedge i_clk);
                end
                OP_GP1: begin
                    wait_idle();
                    bus(1'b1, 1'b1, ops[i].w, r);
                end
                OP_READ: for (int k = 0; k < int'(ops[i].w); k++) begin
                    do stat(r); while (!r[27]);
                    bus(1'b0, 1'b0, '0, r);
                    results.push_back(r);
                end
                OP_INFO: begin
                    wait_idle();
                    bus(1'b0, 1'b0, '0, r);
                    results.push_back(r);
                end
                OP_STAT: begin
                    wait_idle();
                    stat(r);
                    results.push_back(r & ~32'h8000_2000);
                end
                default: ;
            endcase
        end
        wait_idle();
        done = 1'b1;
    endtask
endmodule

module ps1_gpu_wait_tb;
    import ps1_gpu_wait_pkg::*;

    logic clk = 1'b0, rst_n = 1'b0;
    always #15 clk = ~clk;

    // the two GPUs and their drivers
    wire        r_sel, r_gp1, r_we, r_re, r_ack, r_dwr, r_wrdy;
    wire [31:0] r_wdat, r_rdat, r_dwdat;
    wire        d_sel, d_gp1, d_we, d_re, d_ack, d_dwr, d_wrdy;
    wire [31:0] d_wdat, d_rdat, d_dwdat;
    wire        v_we, v_re, v_wait;
    wire [18:0] v_waddr, v_raddr, v_scan;
    wire [15:0] v_wdat, v_rdat, v_sdat;
    logic       wait_en = 1'b1;

    ps1_gpu_wait_drv u_rdrv (.i_clk ( clk ), .o_sel ( r_sel ), .o_gp1 ( r_gp1 ), .o_wdat ( r_wdat ),
        .o_we ( r_we ), .o_re ( r_re ), .i_rdat ( r_rdat ), .i_ack ( r_ack ),
        .o_dma_wr ( r_dwr ), .o_dma_wdat ( r_dwdat ), .i_dma_wrdy ( r_wrdy ));
    ps1_gpu_wait_drv u_ddrv (.i_clk ( clk ), .o_sel ( d_sel ), .o_gp1 ( d_gp1 ), .o_wdat ( d_wdat ),
        .o_we ( d_we ), .o_re ( d_re ), .i_rdat ( d_rdat ), .i_ack ( d_ack ),
        .o_dma_wr ( d_dwr ), .o_dma_wdat ( d_dwdat ), .i_dma_wrdy ( d_wrdy ));

    ps1_gpu #( .VRAM_ROWS ( 512 ), .EXT_VRAM ( 1'b0 ) ) u_ref (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( r_sel ), .i_gp1 ( r_gp1 ), .i_wdat ( r_wdat ), .i_we ( r_we ), .i_re ( r_re ),
        .o_rdat ( r_rdat ), .o_ack ( r_ack ),
        .i_dma_wr ( r_dwr ), .i_dma_wdat ( r_dwdat ), .o_dma_wrdy ( r_wrdy ),
        .i_dma_rd ( 1'b0 ), .o_dma_rdat ( ), .o_dma_rrdy ( ), .o_dma_req ( ),
        .i_vclk ( clk ), .o_vga_hsync ( ), .o_vga_vsync ( ), .o_vga_r ( ), .o_vga_g ( ), .o_vga_b ( ),
        .o_hblank ( ), .o_vblank ( ), .o_dot ( ),
        .o_vram_we ( ), .o_vram_waddr ( ), .o_vram_wdat ( ), .o_vram_re ( ), .o_vram_raddr ( ),
        .i_vram_rdat ( 16'd0 ), .i_vram_wait ( 1'b0 ), .o_scan_vaddr ( ), .i_scan_vdat ( 16'd0 ),
        .o_irq ( ));

    ps1_gpu #( .VRAM_ROWS ( 512 ), .EXT_VRAM ( 1'b1 ) ) u_dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( d_sel ), .i_gp1 ( d_gp1 ), .i_wdat ( d_wdat ), .i_we ( d_we ), .i_re ( d_re ),
        .o_rdat ( d_rdat ), .o_ack ( d_ack ),
        .i_dma_wr ( d_dwr ), .i_dma_wdat ( d_dwdat ), .o_dma_wrdy ( d_wrdy ),
        .i_dma_rd ( 1'b0 ), .o_dma_rdat ( ), .o_dma_rrdy ( ), .o_dma_req ( ),
        .i_vclk ( clk ), .o_vga_hsync ( ), .o_vga_vsync ( ), .o_vga_r ( ), .o_vga_g ( ), .o_vga_b ( ),
        .o_hblank ( ), .o_vblank ( ), .o_dot ( ),
        .o_vram_we ( v_we ), .o_vram_waddr ( v_waddr ), .o_vram_wdat ( v_wdat ),
        .o_vram_re ( v_re ), .o_vram_raddr ( v_raddr ), .i_vram_rdat ( v_rdat ),
        .i_vram_wait ( v_wait ), .o_scan_vaddr ( v_scan ), .i_scan_vdat ( v_sdat ),
        .o_irq ( ));

    ps1_vram_wait_model u_mem (
        .i_clk ( clk ), .i_en ( wait_en ),
        .i_we ( v_we ), .i_waddr ( v_waddr ), .i_wdat ( v_wdat ),
        .i_re ( v_re ), .i_raddr ( v_raddr ), .o_rdat ( v_rdat ), .o_wait ( v_wait ),
        .i_vaddr ( v_scan ), .o_vdat ( v_sdat ));

    // how often each drawing state waited
    longint stall_in [0:31];
    initial foreach (stall_in[i]) stall_in[i] = 0;
    always @(posedge clk) if (rst_n && v_wait) stall_in[u_dut.r_state]++;

    //-----------------------------------------------------------------------------------
    // The stream
    //-----------------------------------------------------------------------------------
    op_t ops [$];
    int  n_kind [string];

    function automatic void gp0(input logic [31:0] w);
        ops.push_back('{OP_GP0, w});
    endfunction
    function automatic void gp1(input logic [31:0] w);
        ops.push_back('{OP_GP1, w});
    endfunction
    function automatic void count(input string k);
        if (n_kind.exists(k)) n_kind[k]++; else n_kind[k] = 1;
    endfunction
    function automatic logic [31:0] rnd32();
        return $urandom();
    endfunction
    function automatic logic [23:0] rnd24();
        return 24'($urandom());
    endfunction
    function automatic logic [31:0] xy(input int x, input int y);
        return {5'd0, 11'(y), 5'd0, 11'(x)};
    endfunction
    // a vertex near (bx, by), sometimes far
    int bx, by;
    function automatic logic [31:0] vtx();
        if ($urandom_range(19) == 0) return xy($urandom_range(700) - 100, $urandom_range(600) - 50);
        return xy(bx + $urandom_range(48), by + $urandom_range(48));
    endfunction
    function automatic logic [15:0] clut_word();
        // x / 16 in 32-63 (x 512-1023), y in 0-63 or 256-319; sometimes anywhere
        if ($urandom_range(9) == 0) return 16'($urandom());
        return {1'b0, 9'(($urandom_range(1) ? 256 : 0) + $urandom_range(63)), 6'($urandom_range(63, 32))};
    endfunction
    function automatic logic [15:0] tpage();
        // x base 8-15 (x 512-960), y base 0 or 256, semi mode, depth 0-2
        logic [15:0] t;
        t = 16'($urandom());
        t[3:0] = 4'($urandom_range(15, 8));
        if (t[8:7] == 2'd3) t[8:7] = 2'($urandom_range(2));
        return t & 16'h09FF;
    endfunction
    function automatic logic [31:0] uv(input logic [15:0] hi);
        return {hi, 8'($urandom_range(55)), 8'($urandom())};
    endfunction

    // a drawing area and offset that let most primitives draw (GP1 00h clears them)
    task automatic area();
        gp0(32'hE300_0000 | {12'd0, 10'($urandom_range(20)), 10'($urandom_range(20))});
        gp0(32'hE400_0000 | {12'd0, 10'($urandom_range(511, 400)), 10'($urandom_range(1023, 600))});
        gp0(32'hE500_0000 | {10'd0, 11'($urandom_range(20)), 11'($urandom_range(20))});
    endtask

    task automatic preload();
        // random texels and CLUTs: x 512-1023, rows 0-63 and 256-319
        for (int b = 0; b < 2; b++) begin
            gp0(32'hA000_0000);
            gp0(xy(512, b * 256));
            gp0({16'd64, 16'd512});
            for (int i = 0; i < 512 * 64 / 2; i++) gp0(rnd32());
        end
    endtask

    task automatic one_prim();
        int k;
        logic [7:0] cmd;
        k  = $urandom_range(99);
        bx = $urandom_range(470);
        by = $urandom_range(470);
        if (k < 6) begin                                        // E1h-E6h
            logic [7:0] e;
            logic [31:0] w;
            e = 8'($urandom_range(16'hE6, 16'hE1));
            w = rnd32() & 32'h00FF_FFFF;
            case (e)
                8'hE1: w[15:0] = tpage() | (16'($urandom_range(7)) << 9 & 16'h3E00);
                8'hE3: w = {12'd0, 10'($urandom_range(200)), 10'($urandom_range(300))};
                8'hE4: w = {12'd0, 10'($urandom_range(511, 150)), 10'($urandom_range(1023, 200))};
                8'hE5: w = {10'd0, 11'($urandom_range(200) - 30), 11'($urandom_range(300) - 30)};
                8'hE6: w = {30'd0, 2'($urandom_range(3))};
                default: ;
            endcase
            gp0({e, w[23:0]});
            count("E1h-E6h");
        end else if (k < 10) begin                              // fill
            gp0({8'h02, rnd24()});
            gp0(xy($urandom_range(1023), $urandom_range(511)) & 32'h01FF_03FF);
            gp0({16'($urandom_range(32)), 16'($urandom_range(70))});
            count("02h fill");
        end else if (k < 14) begin                              // A0h
            int w, h;
            w = $urandom_range(24, 1);  h = $urandom_range(12, 1);
            gp0(32'hA000_0000);
            gp0(xy($urandom_range(1023), $urandom_range(511)) & 32'h01FF_03FF);
            gp0({16'(h), 16'(w)});
            for (int i = 0; i < (w * h + 1) / 2; i++) gp0(rnd32());
            count("A0h");
        end else if (k < 18) begin                              // C0h
            int w, h;
            w = $urandom_range(20, 1);  h = $urandom_range(10, 1);
            gp0(32'hC000_0000);
            gp0(xy($urandom_range(1023), $urandom_range(511)) & 32'h01FF_03FF);
            gp0({16'(h), 16'(w)});
            ops.push_back('{OP_READ, 32'((w * h + 1) / 2)});
            count("C0h");
        end else if (k < 22) begin                              // 80h
            gp0(32'h8000_0000);
            gp0(xy($urandom_range(1023), $urandom_range(511)) & 32'h01FF_03FF);
            gp0(xy($urandom_range(1023), $urandom_range(511)) & 32'h01FF_03FF);
            gp0({16'($urandom_range(16, 1)), 16'($urandom_range(32, 1))});
            count("80h");
        end else if (k < 40) begin                              // rectangles
            logic [1:0] sz;
            cmd = 8'h60 | 8'($urandom_range(31));
            sz  = cmd[4:3];
            gp0({cmd, rnd24()});
            gp0(vtx());
            if (cmd[2]) gp0(uv(clut_word()));
            if (sz == 2'd0) gp0({16'($urandom_range(40)), 16'($urandom_range(48))});
            count(cmd[2] ? "textured rectangle" : "flat rectangle");
        end else if (k < 80) begin                              // polygons
            int n;
            cmd = 8'h20 | 8'($urandom_range(31));
            n   = cmd[3] ? 4 : 3;
            gp0({cmd, rnd24()});
            for (int c = 0; c < n; c++) begin
                if (cmd[4] && c != 0) gp0({8'd0, rnd24()});
                gp0(vtx());
                if (cmd[2]) gp0(uv(c == 0 ? clut_word() : c == 1 ? tpage() : 16'd0));
            end
            count({cmd[4] ? "shaded " : "flat ", cmd[2] ? "textured " : "", cmd[3] ? "quad" : "triangle"});
        end else if (k < 92) begin                              // lines
            int n;
            cmd = 8'h40 | 8'($urandom_range(31));
            n   = cmd[3] ? $urandom_range(5, 2) : 2;
            gp0({cmd, rnd24()});
            for (int c = 0; c < n; c++) begin
                if (cmd[4] && c != 0) gp0({8'd0, rnd24()});
                gp0(vtx());
            end
            if (cmd[3]) gp0(32'h5555_5555);
            count(cmd[3] ? "polyline" : "line");
        end else if (k < 94) begin                              // 01h, 1Fh, no-ops
            gp0({8'($urandom_range(2) == 0 ? 8'h01 : $urandom_range(1) ? 8'h1F : 8'h00), rnd24()});
            count("01h, 1Fh, 00h");
        end else if (k < 97) begin                              // GP1 info
            gp1({8'h10, 20'd0, 4'($urandom_range(15))});
            ops.push_back('{OP_INFO, 32'd0});
            count("GP1 10h");
        end else begin                                          // GP1 control, GPUSTAT
            logic [7:0] c;
            c = 8'($urandom_range(8));
            if (c == 8'h00 && $urandom_range(3) != 0) c = 8'h02;
            gp1({c, rnd24()});
            ops.push_back('{OP_STAT, 32'd0});
            if (c == 8'h00) area();
            count("GP1 00h-08h");
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Run and compare
    //-----------------------------------------------------------------------------------
    int  errors = 0;
    task automatic check(input bit ok, input string what);
        if (!ok) begin
            errors++;
            if (errors <= 10) $display("FAIL %s", what);
        end
    endtask

    initial begin
        int seed, n, prej, pdly;
        longint cyc0;
        seed = 1;  n = 2000;  prej = 25;  pdly = 40;
        void'($value$plusargs("SEED=%d", seed));
        void'($value$plusargs("N=%d", n));
        void'($value$plusargs("P_REJ=%d", prej));
        void'($value$plusargs("P_DLY=%d", pdly));
        u_mem.p_rej = prej;
        u_mem.p_dly = pdly;
        void'($urandom(seed));
        preload();
        area();
        for (int i = 0; i < n; i++) one_prim();
        $display("gpu_wait: seed %0d, %0d primitives, %0d stream entries, waits: %0d%% turned away, %0d%% of reads delayed",
                 seed, n, ops.size(), prej, pdly);

        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (5) @(posedge clk);
        fork
            u_rdrv.run(ops);
            u_ddrv.run(ops);
            begin
                // about ten times what a stream needs
                repeat (2_000_000 + n * 30_000) @(posedge clk);
                $display("FAIL gpu_wait seed %0d: timeout (a GPU lost its place in the stream)", seed);
                $finish;
            end
        join_any
        wait (u_rdrv.done && u_ddrv.done);
        repeat (10) @(posedge clk);

        // GPUREAD and GPUSTAT words
        check(u_rdrv.results.size() == u_ddrv.results.size(),
              $sformatf("result count %0d, %0d", u_rdrv.results.size(), u_ddrv.results.size()));
        for (int i = 0; i < u_rdrv.results.size() && i < u_ddrv.results.size(); i++)
            check(u_rdrv.results[i] == u_ddrv.results[i],
                  $sformatf("result %0d: %h, reference %h", i, u_ddrv.results[i], u_rdrv.results[i]));
        // VRAM
        begin
            int bad, drawn;
            bad = 0;  drawn = 0;
            for (int i = 0; i < 1024 * 512; i++) begin
                if (u_ref.g_vram.u_vram.r_mem[i] != 16'd0) drawn++;
                if (u_ref.g_vram.u_vram.r_mem[i] != u_mem.u_vram.r_mem[i]) begin
                    bad++;
                    check(1'b0, $sformatf("VRAM (%0d, %0d): %h, reference %h", i % 1024, i / 1024,
                                          u_mem.u_vram.r_mem[i], u_ref.g_vram.u_vram.r_mem[i]));
                end
            end
            $display("gpu_wait: %0d of 524288 pixels non-zero, %0d differ; %0d GPUREAD/GPUSTAT words",
                     drawn, bad, u_rdrv.results.size());
        end
        $display("gpu_wait: %0d requests taken, %0d turned away, %0d reads delayed, %0d cycles of wait",
                 u_mem.n_take, u_mem.n_rej, u_mem.n_dly, u_mem.n_wait);
        $write("gpu_wait: waits in states");
        foreach (stall_in[i]) if (stall_in[i] != 0) $write(" %0d:%0d", i, stall_in[i]);
        $write("\n");
        foreach (n_kind[k]) $display("gpu_wait:   %-26s %0d", k, n_kind[k]);
        // every state that touches VRAM must have waited
        foreach (stall_in[i])
            if (i inside {3, 4, 5, 6, 7, 8, 10, 11, 13, 14, 22, 23, 24, 25})
                check(stall_in[i] != 0, $sformatf("state %0d never waited", i));
        if (errors == 0) $display("PASS gpu_wait seed %0d", seed);
        else             $display("FAIL gpu_wait seed %0d: %0d errors", seed, errors);
        $finish;
    end
endmodule
`default_nettype wire
