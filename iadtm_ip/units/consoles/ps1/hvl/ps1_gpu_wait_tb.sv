//---------------------------------------------------------------------------------------
// File Name: ps1_gpu_wait_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: The GPU waiting for VRAM (make gpu_wait_smoke, FEAT-091 steps 1 and 2)
//      Three GPUs take the same GP0 and GP1 stream: u_ref with VRAM on chip (EXT_VRAM = 0),
//      u_dut with VRAM outside (EXT_VRAM = 1) on ps1_vram_wait_model, which turns
//      requests away and delays reads at random, and u_ddr with VRAM outside on
//      ps1_vram_ddr and ps1_axi_mem_model (its cache, write buffer and line fills, with
//      random AXI delays, and its scan-out reading ahead whenever GP1 turns the display
//      on); with +FIELDS, in 480-line interlace (see there). Their VRAM must come out equal (u_ddr's in the AXI model's memory, once its
//      write buffer has sent everything), and so must every GPUREAD word (C0h and GP1
//      10h-1Fh) and every GPUSTAT read at an idle point (bits 13 and 31 follow the video
//      timing and are left out).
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
    input  wire         i_w4,           // the write is of pixels x to x + 3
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

    always_ff @(posedge i_clk)
        if (m_we && i_w4) for (int i = 1; i < 4; i++) u_vram.r_mem[i_waddr + 19'(i)] <= i_wdat;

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
    wire        x_sel, x_gp1, x_we, x_re, x_ack, x_dwr, x_wrdy;
    wire [31:0] x_wdat, x_rdat, x_dwdat;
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

    ps1_gpu_wait_drv u_xdrv (.i_clk ( clk ), .o_sel ( x_sel ), .o_gp1 ( x_gp1 ), .o_wdat ( x_wdat ),
        .o_we ( x_we ), .o_re ( x_re ), .i_rdat ( x_rdat ), .i_ack ( x_ack ),
        .o_dma_wr ( x_dwr ), .o_dma_wdat ( x_dwdat ), .i_dma_wrdy ( x_wrdy ));

    wire        v_w4, e_w4;
    wire  [1:0] e_pf;
    ps1_gpu #( .VRAM_ROWS ( 512 ), .EXT_VRAM ( 1'b0 ) ) u_ref (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( r_sel ), .i_gp1 ( r_gp1 ), .i_wdat ( r_wdat ), .i_we ( r_we ), .i_re ( r_re ),
        .o_rdat ( r_rdat ), .o_ack ( r_ack ),
        .i_dma_wr ( r_dwr ), .i_dma_wdat ( r_dwdat ), .o_dma_wrdy ( r_wrdy ),
        .i_dma_rd ( 1'b0 ), .o_dma_rdat ( ), .o_dma_rrdy ( ), .o_dma_req ( ),
        .i_vclk ( clk ), .o_vga_hsync ( ), .o_vga_vsync ( ), .o_vga_r ( ), .o_vga_g ( ), .o_vga_b ( ), .o_vga_de ( ),
        .o_hblank ( ), .o_vblank ( ), .o_dot ( ),
        .o_vram_we ( ), .o_vram_waddr ( ), .o_vram_wdat ( ), .o_vram_re ( ), .o_vram_raddr ( ), .o_vram_w4 ( ), .o_vram_pf ( ),
        .i_vram_rdat ( 16'd0 ), .i_vram_wait ( 1'b0 ), .o_scan_vaddr ( ), .i_scan_vdat ( 16'd0 ),
        .i_scan_vdat2 ( 16'd0 ), .o_scan_lreq_stb ( ), .o_scan_lreq_y ( ), .o_scan_lreq_x ( ),
        .o_scan_lreq_n ( ), .o_irq ( ));

    ps1_gpu #( .VRAM_ROWS ( 512 ), .EXT_VRAM ( 1'b1 ) ) u_dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( d_sel ), .i_gp1 ( d_gp1 ), .i_wdat ( d_wdat ), .i_we ( d_we ), .i_re ( d_re ),
        .o_rdat ( d_rdat ), .o_ack ( d_ack ),
        .i_dma_wr ( d_dwr ), .i_dma_wdat ( d_dwdat ), .o_dma_wrdy ( d_wrdy ),
        .i_dma_rd ( 1'b0 ), .o_dma_rdat ( ), .o_dma_rrdy ( ), .o_dma_req ( ),
        .i_vclk ( clk ), .o_vga_hsync ( ), .o_vga_vsync ( ), .o_vga_r ( ), .o_vga_g ( ), .o_vga_b ( ), .o_vga_de ( ),
        .o_hblank ( ), .o_vblank ( ), .o_dot ( ),
        .o_vram_we ( v_we ), .o_vram_waddr ( v_waddr ), .o_vram_wdat ( v_wdat ),
        .o_vram_re ( v_re ), .o_vram_raddr ( v_raddr ), .o_vram_w4 ( v_w4 ), .o_vram_pf ( ), .i_vram_rdat ( v_rdat ),
        .i_vram_wait ( v_wait ), .o_scan_vaddr ( v_scan ), .i_scan_vdat ( v_sdat ),
        .i_scan_vdat2 ( 16'd0 ), .o_scan_lreq_stb ( ), .o_scan_lreq_y ( ), .o_scan_lreq_x ( ),
        .o_scan_lreq_n ( ), .o_irq ( ));

    // the third GPU: VRAM in the AXI model's DDR, through ps1_vram_ddr
    wire        e_we, e_re, e_wait, e_busy, e_err, e_stb;
    wire [18:0] e_waddr, e_raddr, e_scan;
    wire [15:0] e_wdat, e_rdat, e_sdat, e_sdat2;
    wire [ 8:0] e_ly;
    wire [ 9:0] e_lx;
    wire [10:0] e_ln;
    logic       mem_rst_n = 1'b0;
    wire [31:0] araddr, awaddr;
    wire [ 5:0] arid, rid, awid, wid, bid;
    wire [ 3:0] arlen, awlen;
    wire [ 1:0] arsize, arburst, rresp, awsize, awburst, bresp;
    wire        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    wire [63:0] rdata, wdata;
    wire [ 7:0] wstrb;
    wire        wlast, wvalid, wready, bvalid, bready;

    ps1_gpu #( .VRAM_ROWS ( 512 ), .EXT_VRAM ( 1'b1 ) ) u_ddr (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( x_sel ), .i_gp1 ( x_gp1 ), .i_wdat ( x_wdat ), .i_we ( x_we ), .i_re ( x_re ),
        .o_rdat ( x_rdat ), .o_ack ( x_ack ),
        .i_dma_wr ( x_dwr ), .i_dma_wdat ( x_dwdat ), .o_dma_wrdy ( x_wrdy ),
        .i_dma_rd ( 1'b0 ), .o_dma_rdat ( ), .o_dma_rrdy ( ), .o_dma_req ( ),
        .i_vclk ( clk ), .o_vga_hsync ( ), .o_vga_vsync ( ), .o_vga_r ( ), .o_vga_g ( ), .o_vga_b ( ), .o_vga_de ( ),
        .o_hblank ( ), .o_vblank ( ), .o_dot ( ),
        .o_vram_we ( e_we ), .o_vram_waddr ( e_waddr ), .o_vram_wdat ( e_wdat ),
        .o_vram_re ( e_re ), .o_vram_raddr ( e_raddr ), .o_vram_w4 ( e_w4 ), .o_vram_pf ( e_pf ), .i_vram_rdat ( e_rdat ),
        .i_vram_wait ( e_wait ), .o_scan_vaddr ( e_scan ), .i_scan_vdat ( e_sdat ),
        .i_scan_vdat2 ( e_sdat2 ), .o_scan_lreq_stb ( e_stb ), .o_scan_lreq_y ( e_ly ),
        .o_scan_lreq_x ( e_lx ), .o_scan_lreq_n ( e_ln ), .o_irq ( ));

    ps1_vram_ddr u_vd (
        .i_clk ( clk ), .i_rst_n ( mem_rst_n ), .o_busy ( e_busy ), .o_err ( e_err ),
        .o_hit ( ), .o_fill ( ),
        .i_we ( e_we ), .i_waddr ( e_waddr ), .i_wdat ( e_wdat ), .i_re ( e_re ), .i_raddr ( e_raddr ), .i_w4 ( e_w4 ), .i_pf ( e_pf ),
        .o_rdat ( e_rdat ), .o_wait ( e_wait ),
        .i_vclk ( clk ), .i_vrst_n ( mem_rst_n ), .i_lreq_stb ( e_stb ), .i_lreq_y ( e_ly ),
        .i_lreq_x ( e_lx ), .i_lreq_n ( e_ln ), .i_vaddr ( e_scan ), .o_vdat ( e_sdat ),
        .o_vdat2 ( e_sdat2 ), .o_underrun ( ), .o_underruns ( ),
        .o_araddr ( araddr ), .o_arid ( arid ), .o_arlen ( arlen ), .o_arsize ( arsize ),
        .o_arburst ( arburst ), .o_arvalid ( arvalid ), .i_arready ( arready ),
        .i_rdata ( rdata ), .i_rid ( rid ), .i_rresp ( rresp ), .i_rlast ( rlast ),
        .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awid ( awid ), .o_awlen ( awlen ), .o_awsize ( awsize ),
        .o_awburst ( awburst ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wid ( wid ), .o_wstrb ( wstrb ), .o_wlast ( wlast ),
        .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bid ( bid ), .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ));

    ps1_axi_mem_model #( .BASE ( 32'h0180_0000 ), .WORDS ( 1 << 17 ), .MAX_WAIT ( 12 ) ) u_axi (
        .i_clk ( clk ), .i_rst_n ( mem_rst_n ),
        .i_araddr ( araddr ), .i_arid ( arid ), .i_arlen ( arlen ), .i_arsize ( arsize ),
        .i_arburst ( arburst ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( rid ), .o_rresp ( rresp ), .o_rlast ( rlast ),
        .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awid ( awid ), .i_awlen ( awlen ), .i_awsize ( awsize ),
        .i_awburst ( awburst ), .i_awvalid ( awvalid ), .o_awready ( awready ),
        .i_wdata ( wdata ), .i_wid ( wid ), .i_wstrb ( wstrb ), .i_wlast ( wlast ),
        .i_wvalid ( wvalid ), .o_wready ( wready ),
        .o_bid ( bid ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ));

    longint e_nwait = 0, e_nfill = 0, e_nscan = 0;
    always @(posedge clk) if (rst_n) begin
        if (e_wait) e_nwait++;
        if (u_vd.o_fill) e_nfill++;
        if (u_vd.w_rd_end && int'(u_vd.r_kind) == 3) e_nscan++;
    end

    ps1_vram_wait_model u_mem (
        .i_clk ( clk ), .i_en ( wait_en ),
        .i_we ( v_we ), .i_waddr ( v_waddr ), .i_wdat ( v_wdat ),
        .i_w4 ( v_w4 ), .i_re ( v_re ), .i_raddr ( v_raddr ), .o_rdat ( v_rdat ), .o_wait ( v_wait ),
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
    // +FIELDS: 480-line interlace, the field held at random. The reference may draw every
    // row (E1h bit 10), the others not: rows of the field on display must keep what they
    // held, the rest be the reference's. Drawing stays at x 0-511, textures at 512-1023.
    bit  fields = 1'b0, f_lsb;
    op_t ops_ref [$];
    logic [15:0] back [0:262143];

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
        if (!fields && $urandom_range(9) == 0) return 16'($urandom());
        return {1'b0, 9'(($urandom_range(1) ? 256 : 0) + $urandom_range(63)), 6'($urandom_range(fields ? 48 : 63, 32))};
    endfunction
    function automatic logic [15:0] tpage();
        // x base 8-15 (x 512-960), y base 0 or 256, semi mode, depth 0-2
        logic [15:0] t;
        t = 16'($urandom());
        t[3:0] = 4'($urandom_range(fields ? 12 : 15, 8));        // not wrapping to x 0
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
        k  = fields ? $urandom_range(91, 18) : $urandom_range(99);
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
        end else if (fields && k < 22) begin                    // fill, at x 0-511
            gp0({8'h02, rnd24()});
            gp0(xy($urandom_range(400), $urandom_range(511)) & 32'h01FF_03FF);
            gp0({16'($urandom_range(32)), 16'($urandom_range(70))});
            count("02h fill");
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
            // not 480-line interlace: the field, so the rows drawn, would depend on the time
            gp1({c, rnd24()} & ((c == 8'h08) ? 32'hFFFF_FFDF : 32'hFFFF_FFFF));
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
        fields = $test$plusargs("FIELDS");
        preload();
        area();
        if (fields) begin
            gp0(32'hA000_0000);  gp0(xy(0, 0));  gp0({16'd512, 16'd512});
            for (int y = 0; y < 512; y++)
                for (int x = 0; x < 512; x += 2) begin
                    logic [31:0] w;
                    w = rnd32();
                    {back[512 * y + x + 1], back[512 * y + x]} = w;
                    gp0(w);
                end
            gp0(32'hE400_0000 | {12'd0, 10'd511, 10'd511});
            gp1(32'h0800_0027);                                 // 640 x 480, interlaced
            gp1(32'h0500_0000 | (32'($urandom_range(1)) << 10));
            f_lsb = 1'($urandom_range(1)) ^ ops[ops.size() - 1].w[10];
            gp0(32'hE100_0000);
        end
        for (int i = 0; i < n; i++) one_prim();
        $display("gpu_wait: seed %0d, %0d primitives, %0d stream entries, waits: %0d%% turned away, %0d%% of reads delayed",
                 seed, n, ops.size(), prej, pdly);

        // the third GPU's VRAM: whatever the DDR held, cleared after reset
        for (int i = 0; i < (1 << 17); i++) u_axi.mem[i] = {$urandom(), $urandom()};
        repeat (5) @(posedge clk);
        mem_rst_n = 1'b1;
        @(posedge clk);
        while (e_busy) @(posedge clk);
        rst_n = 1'b1;
        repeat (5) @(posedge clk);
        ops_ref = ops;
        if (fields) begin
            foreach (ops_ref[i]) if (ops_ref[i].kind == OP_GP0 && ops_ref[i].w == 32'hE100_0000)
                ops_ref[i].w = 32'hE100_0400;
            force u_dut.r_fs_lsb = f_lsb;
            force u_ddr.r_fs_lsb = f_lsb;
        end
        fork
            u_rdrv.run(ops_ref);
            u_ddrv.run(ops);
            u_xdrv.run(ops);
            begin
                // about ten times what a stream needs
                repeat (2_000_000 + n * 30_000) @(posedge clk);
                $display("FAIL gpu_wait seed %0d: timeout (a GPU lost its place in the stream)", seed);
                $finish;
            end
        join_any
        wait (u_rdrv.done && u_ddrv.done && u_xdrv.done);
        repeat (10) @(posedge clk);
        // the third GPU's writes still in its buffer go to the DDR
        do repeat (64) @(posedge clk); while (u_vd.r_wb_v != '0 || !u_vd.w_quiet);

        // GPUREAD and GPUSTAT words
        check(u_rdrv.results.size() == u_ddrv.results.size(),
              $sformatf("result count %0d, %0d", u_rdrv.results.size(), u_ddrv.results.size()));
        for (int i = 0; i < u_rdrv.results.size() && i < u_ddrv.results.size(); i++)
            check(u_rdrv.results[i] == u_ddrv.results[i],
                  $sformatf("result %0d: %h, reference %h", i, u_ddrv.results[i], u_rdrv.results[i]));
        check(u_rdrv.results.size() == u_xdrv.results.size(),
              $sformatf("DDR GPU result count %0d, %0d", u_rdrv.results.size(), u_xdrv.results.size()));
        for (int i = 0; i < u_rdrv.results.size() && i < u_xdrv.results.size(); i++)
            check(u_rdrv.results[i] == u_xdrv.results[i],
                  $sformatf("DDR GPU result %0d: %h, reference %h", i, u_xdrv.results[i], u_rdrv.results[i]));
        check(!e_err, "ps1_vram_ddr o_err");
        // VRAM
        begin
            int bad, drawn;
            bad = 0;  drawn = 0;
            if (fields) begin                   // what the others should hold
                for (int i = 0; i < 1024 * 512; i++)
                    if (i % 1024 < 512 && (i / 1024) % 2 == int'(f_lsb)) begin
                        if (u_ref.g_vram.u_vram.r_mem[i] != back[512 * (i / 1024) + i % 1024]) drawn++;
                        u_ref.g_vram.u_vram.r_mem[i] = back[512 * (i / 1024) + i % 1024];
                    end
                $display("gpu_wait: fields: rows of parity %0d on display, %0d of their pixels left alone", f_lsb, drawn);
                check(drawn > 1000, "the reference drew too little in the field on display");
                drawn = 0;
            end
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
            bad = 0;
            for (int i = 0; i < 1024 * 512; i++) begin
                logic [15:0] d;
                d = u_axi.mem[i >> 2][16 * (i % 4) +: 16];
                if (u_ref.g_vram.u_vram.r_mem[i] != d) begin
                    bad++;
                    check(1'b0, $sformatf("DDR VRAM (%0d, %0d): %h, reference %h", i % 1024, i / 1024,
                                          d, u_ref.g_vram.u_vram.r_mem[i]));
                end
            end
            $display("gpu_wait: DDR GPU: %0d pixels differ, %0d fills, %0d scan-out bursts, %0d cycles of wait",
                     bad, e_nfill, e_nscan, e_nwait);
        end
        $display("gpu_wait: %0d requests taken, %0d turned away, %0d reads delayed, %0d cycles of wait",
                 u_mem.n_take, u_mem.n_rej, u_mem.n_dly, u_mem.n_wait);
        $write("gpu_wait: waits in states");
        foreach (stall_in[i]) if (stall_in[i] != 0) $write(" %0d:%0d", i, stall_in[i]);
        $write("\n");
        foreach (n_kind[k]) $display("gpu_wait:   %-26s %0d", k, n_kind[k]);
        // every state that touches VRAM must have waited
        if (!fields) foreach (stall_in[i])
            if (i inside {3, 4, 5, 6, 7, 8, 10, 11, 13, 14, 22, 23, 24, 25})
                check(stall_in[i] != 0, $sformatf("state %0d never waited", i));
        if (errors == 0) $display("PASS gpu_wait seed %0d", seed);
        else             $display("FAIL gpu_wait seed %0d: %0d errors", seed, errors);
        $finish;
    end
endmodule
`default_nettype wire
