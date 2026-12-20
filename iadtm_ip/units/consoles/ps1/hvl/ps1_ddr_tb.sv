//---------------------------------------------------------------------------------------
// File Name: ps1_ddr_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: ps1_ddr against a reference memory (make ddr_smoke, FEAT-087 steps 2-3)
//      ps1_ddr on ps1_axi_mem_model (random handshake delays, +SEED=n). The main RAM
//      port is driven as the PS1's bus drives it (an access held until its
//      acknowledgement and through it, then at least one idle cycle), in turns of two
//      kinds, as the CPU and the DMA take the bus:
//        * DMA-like streams: 8-64 consecutive words, up or down, all writes or all reads;
//        * CPU-like accesses: words, halfwords and bytes (any byte strobes), reads and
//          writes, mostly in a few hot lines (merges, a read of a buffered line, a
//          write to the line being sent), some anywhere in main RAM, some BIOS reads;
//        * read cache (step 3): the hot lines' rivals for the same cache line (8 KB and
//          more away, and the BIOS at the same offset), a hot BIOS region, and streams
//          that read back a stream just written or read.
//      Meanwhile an SPU agent reads and writes sound RAM halfwords at random, so the
//      SPU's priority and its cache meet the write buffer. Every read, main RAM, BIOS or
//      sound RAM, must give what the reference holds when it is acknowledged; a main
//      RAM write updates the reference when it is acknowledged. At the end, after the
//      buffer's idle time, the whole of main RAM in the model must equal the reference
//      byte for byte (only the strobed bytes written), and o_err must be clear.
//      Every read cache fill must be one four-beat burst at a line's start, and only
//      fills may read main RAM or the BIOS. It reports the mean clocks of each access
//      kind, the cache's hit rate, and the AXI writes (bursts) the main RAM writes took.
//      Every 500 turns the module is reset in the middle of an AXI transaction (each
//      kind, in each state in turn), for 1 to 20 clocks, while the memory model, like the
//      board's DDR port, is not: it must finish the transaction, with no VALID dropped,
//      and work on as before. (Main RAM writes still buffered are lost: the reference
//      takes main RAM as the model then has it. A taken sound RAM write must survive.)
//      +define+MC_LINES=n builds a cache of 2^n lines (8 KB, n = 8, by default).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_ddr_tb;
`ifndef MAX_WAIT
`define MAX_WAIT 12
`endif
`ifndef MC_LINES
`define MC_LINES 8
`endif
    localparam logic [31:0] RAM_BASE  = 32'h0100_0000;
    localparam logic [31:0] BIOS_BASE = 32'h0120_0000;
    localparam logic [31:0] SRAM_BASE = 32'h0140_0000;
    localparam int          OPS       = 20000;          // main port turns

    logic        clk = 1'b0, rst_n = 1'b0, port_rst_n = 1'b0;
    always #15 clk = ~clk;

    logic        mem_sel = 1'b0, mem_bios = 1'b0, mem_we = 1'b0, mem_re = 1'b0;
    logic [20:0] mem_adr = '0;
    logic [31:0] mem_wdat = '0;
    logic [ 3:0] mem_be = '0;
    wire  [31:0] mem_rdat, mem_rdat_hi;
    wire         mem_ack, busy, err, spu_axi, mc_hit, mc_fill;
    wire  [ 7:0] dbg;
    logic        sram_we = 1'b0, sram_re = 1'b0;
    logic [17:0] sram_addr = '0;
    logic [15:0] sram_wdat = '0;
    wire  [15:0] sram_rdat;
    wire         sram_rdy;

    wire  [31:0] araddr, awaddr;
    wire  [ 5:0] arid, rid, awid, wid, bid;
    wire  [ 3:0] arlen, awlen;
    wire  [ 1:0] arsize, arburst, rresp, awsize, awburst, bresp;
    wire         arvalid, arready, rlast, rvalid, rready;
    wire         awvalid, awready, wlast, wvalid, wready, bvalid, bready;
    wire  [63:0] rdata, wdata;
    wire  [ 7:0] wstrb;

    ps1_ddr #(.MC_LINES(`MC_LINES)) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .o_busy ( busy ), .o_err ( err ),
        .o_spu_axi ( spu_axi ), .o_mc_hit ( mc_hit ), .o_mc_fill ( mc_fill ), .o_dbg ( dbg ),
        .i_mem_sel ( mem_sel ), .i_mem_bios ( mem_bios ), .i_mem_adr ( mem_adr ),
        .i_mem_wdat ( mem_wdat ), .i_mem_byte_en ( mem_be ), .i_mem_we ( mem_we ),
        .i_mem_re ( mem_re ), .o_mem_rdat ( mem_rdat ), .o_mem_rdat_hi ( mem_rdat_hi ), .o_mem_ack ( mem_ack ),
        .i_sram_we ( sram_we ), .i_sram_re ( sram_re ), .i_sram_addr ( sram_addr ),
        .i_sram_wdat ( sram_wdat ), .o_sram_rdat ( sram_rdat ), .o_sram_rdy ( sram_rdy ),
        .o_araddr ( araddr ), .o_arid ( arid ), .o_arlen ( arlen ), .o_arsize ( arsize ),
        .o_arburst ( arburst ), .o_arvalid ( arvalid ), .i_arready ( arready ),
        .i_rdata ( rdata ), .i_rid ( rid ), .i_rresp ( rresp ), .i_rlast ( rlast ),
        .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awid ( awid ), .o_awlen ( awlen ), .o_awsize ( awsize ),
        .o_awburst ( awburst ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wid ( wid ), .o_wstrb ( wstrb ), .o_wlast ( wlast ),
        .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bid ( bid ), .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ));

    ps1_axi_mem_model #(.BASE(RAM_BASE), .WORDS(1 << 20), .MAX_WAIT(`MAX_WAIT)) u_mem (
        .i_clk ( clk ), .i_rst_n ( port_rst_n ),
        .i_araddr ( araddr ), .i_arid ( arid ), .i_arlen ( arlen ), .i_arsize ( arsize ),
        .i_arburst ( arburst ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( rid ), .o_rresp ( rresp ), .o_rlast ( rlast ),
        .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awid ( awid ), .i_awlen ( awlen ), .i_awsize ( awsize ),
        .i_awburst ( awburst ), .i_awvalid ( awvalid ), .o_awready ( awready ),
        .i_wdata ( wdata ), .i_wid ( wid ), .i_wstrb ( wstrb ), .i_wlast ( wlast ),
        .i_wvalid ( wvalid ), .o_wready ( wready ),
        .o_bid ( bid ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ));

    // The reference: main RAM bytes, the BIOS's words (a pattern), sound RAM halfwords
    logic [ 7:0] ref_ram  [0:(1 << 21) - 1];
    logic [15:0] ref_sram [0:(1 << 18) - 1];
    function automatic logic [31:0] bios_word(input logic [18:0] a);
        return {a[18:2], 2'b00} * 32'h9E37_79B1 ^ 32'h5A5A_0F0F;
    endfunction

    int errors = 0;

    // AXI: a VALID once up stays up until its READY, through a reset too
    logic [2:0] p_held = '0;
    always @(posedge clk) begin
        if ((p_held & ~{arvalid, awvalid, wvalid}) != 3'd0) begin
            errors++;
            if (errors < 20) $display("FAIL: AR/AW/W valid %b dropped before ready at %0t",
                                      p_held & ~{arvalid, awvalid, wvalid}, $time);
        end
        p_held <= {arvalid && !arready, awvalid && !awready, wvalid && !wready} & {3{port_rst_n}};
    end
`ifdef DDR_DEBUG
    always @(negedge clk) begin
        if ($time < 64'd200000)
            $display("DEBUG %0t st %0d kind %0d awv %b awr %b wv %b wr %b wl %b bv %b br %b | model a %b d %b resp %b wait %0d | sw %b sr %b rdy %b busy %b",
                     $time, dut.r_st, dut.r_kind, awvalid, awready, wvalid, wready, wlast, bvalid, bready,
                     u_mem.w_have_a, u_mem.w_have_d, u_mem.w_resp, u_mem.w_wait, sram_we, sram_re, sram_rdy, busy);
    end
`endif

    //-----------------------------------------------------------------------------------
    // The main RAM port, as the PS1's bus drives it
    //-----------------------------------------------------------------------------------
    longint n_rd = 0, c_rd = 0, n_wr = 0, c_wr = 0, n_aw = 0, n_beats = 0;
    longint n_hit = 0, n_fill = 0, n_ar = 0;
    always @(negedge clk) begin                 // mid-cycle: a handshake at the coming edge
        #1;                                     // after the drivers
        if (awvalid && awready && awaddr < BIOS_BASE) begin n_aw++; n_beats += longint'(awlen) + 1; end
        if (rst_n && mc_hit)  n_hit++;
        if (rst_n && mc_fill) n_fill++;
        if (arvalid && arready && araddr < SRAM_BASE) begin
            n_ar++;
            if (arlen != 4'd3 || araddr[4:0] != 5'd0) begin
                errors++;
                if (errors < 20) $display("FAIL: main RAM or BIOS read %h of %0d beats: not a line fill",
                                          araddr, arlen + 1);
            end
        end
    end

    task automatic access(input logic we, input logic bios, input logic [20:0] adr,
                          input logic [3:0] be, input logic [31:0] wd);
        int clocks = 0;
        logic [31:0] want;
        @(negedge clk);
        mem_sel  = 1'b1;  mem_bios = bios;  mem_we = we;  mem_re = !we;
        mem_adr  = {adr[20:2], 2'b00};      mem_be = we ? be : 4'hF;
        mem_wdat = wd;
        do begin
            @(posedge clk); #1; clocks++;
            if (clocks == 100000)
                $fatal(1, "FAIL: %s %h not acknowledged in 100,000 clocks: state %0d kind %0d, buffer valid %b lines %h %h open %0d draining %0d, sram we %b re %b",
                       we ? "write" : "read", adr, dut.r_st, dut.r_kind, dut.r_wb_v,
                       dut.r_wb_line[0], dut.r_wb_line[1], dut.r_wb_open, dut.r_drn, sram_we, sram_re);
        end while (!mem_ack);
        if (we) begin
            for (int j = 0; j < 4; j++) if (be[j]) ref_ram[{adr[20:2], 2'(j)}] = wd[8*j +: 8];
            n_wr++; c_wr += clocks + 1;
        end else begin
            want = bios ? bios_word(adr[18:0])
                        : {ref_ram[{adr[20:2], 2'd3}], ref_ram[{adr[20:2], 2'd2}],
                           ref_ram[{adr[20:2], 2'd1}], ref_ram[{adr[20:2], 2'd0}]};
            if (mem_rdat !== want) begin
                errors++;
                if (errors < 20) $display("FAIL: %s read %h gave %h, expected %h at %0t",
                                          bios ? "BIOS" : "RAM", adr, mem_rdat, want, $time);
            end
            want = bios ? bios_word({adr[18:3], 3'b100})
                        : {ref_ram[{adr[20:3], 3'd7}], ref_ram[{adr[20:3], 3'd6}],
                           ref_ram[{adr[20:3], 3'd5}], ref_ram[{adr[20:3], 3'd4}]};
            if (mem_rdat_hi !== want) begin
                errors++;
                if (errors < 20) $display("FAIL: %s read %h gave upper word %h, expected %h at %0t",
                                          bios ? "BIOS" : "RAM", adr, mem_rdat_hi, want, $time);
            end
            n_rd++; c_rd += clocks + 1;
        end
        @(posedge clk); #1;                     // held through the acknowledgement
        mem_sel = 1'b0; mem_we = 1'b0; mem_re = 1'b0;
        repeat ($urandom_range(2)) @(posedge clk);
    endtask

    function automatic logic [3:0] rand_be();
        case ($urandom_range(7))
            0, 1, 2: return 4'hF;
            3:       return 4'h3;
            4:       return 4'hC;
            default: return 4'(1 << $urandom_range(3));
        endcase
    endfunction

    // The hot lines: a few lines anywhere in main RAM, changed now and then
    logic [20:0] hot = '0;

    // The last stream, for a read back (as the DMA writes what the CPU then reads)
    logic [20:0] last_a = '0;
    int          last_n = 0;

    task automatic stream();
        logic        we, down;
        int          n;
        logic [20:0] a;
        we   = $urandom_range(1);               // set on every call (a static block)
        down = $urandom_range(3) == 0;
        n    = $urandom_range(64, 8);
        a    = 21'($urandom_range((1 << 19) - 1)) << 2;
        if (last_n != 0 && $urandom_range(2) == 0) begin   // read back the last stream
            we = 1'b0; down = 1'b0; a = last_a; n = last_n;
        end
        last_a = down ? a - 21'(4 * (n - 1)) : a;
        last_n = n;
        for (int i = 0; i < n; i++) begin
            access(we, 1'b0, a, 4'hF, $urandom());
            a = down ? a - 21'd4 : a + 21'd4;
        end
    endtask

    // A hot line's rivals: the same cache line 2^(MC_LINES+5) bytes and more away
    function automatic logic [20:0] rival(input logic [20:0] a);
        return a ^ (21'($urandom_range(3, 1)) << (`MC_LINES + 5));
    endfunction

    task automatic cpu_op();
        int          k;
        logic [20:0] a;
        k = $urandom_range(23);
        if (k < 14)      a = hot + 21'($urandom_range(127));
        else if (k < 16) a = rival(hot + 21'($urandom_range(127)));
        else if (k < 19) a = 21'($urandom());
        else begin                              // the BIOS: anywhere, hot, or the hot
            case (k)                            // lines' offset (the same cache line)
                19:      a = 21'($urandom_range((1 << 19) - 1));
                20, 21:  a = {2'b00, hot[18:0] ^ 19'h1_0000} + 21'($urandom_range(255));
                default: a = {2'b00, hot[18:0]} + 21'($urandom_range(127));
            endcase
            access(1'b0, 1'b1, a, 4'hF, 32'd0);
            return;
        end
        access($urandom_range(1), 1'b0, a, rand_be(), $urandom());
    endtask

    //-----------------------------------------------------------------------------------
    // A reset in the middle of a transaction: {kind, state} as ps1_ddr numbers them
    //-----------------------------------------------------------------------------------
    int n_resets = 0;
    localparam logic [4:0] RST_AT [0:7] = '{{2'd0, 3'd2}, {2'd0, 3'd3}, {2'd1, 3'd2}, {2'd1, 3'd3},
                                            {2'd2, 3'd4}, {2'd2, 3'd5}, {2'd3, 3'd4}, {2'd3, 3'd5}};
    task automatic reset_at(input logic [4:0] at);
        int  t = 0, skip = $urandom_range(3);
        logic got = 1'b0;
        if (err) begin errors++; $display("FAIL: o_err set before a reset (dbg %h)", dbg); end
        while (!got) begin
            if (at[4:3] == 2'd3 && t % 400 == 0)            // lines in the buffer
                repeat (4) access(1'b1, 1'b0, 21'($urandom()), 4'hF, $urandom());
            @(negedge clk);
            t++;
            if (t > 100000) $fatal(1, "FAIL: kind %0d state %0d not seen", at[4:3], at[2:0]);
            if ({2'(dut.r_kind), 3'(dut.r_st)} == at) begin
                if (skip == 0) got = 1'b1; else skip--;
            end
            if (got) begin
                // its fill (or hit) was counted, unless the fill is an earlier read's
                if (mem_sel && (!dut.r_macked || mem_ack)) n_rd++;
            end else if (at[4:3] == 2'd0) begin             // reads that miss
                if (mem_sel && mem_ack) begin
                    n_rd++;
                    @(negedge clk);
                    mem_sel = 1'b0; mem_re = 1'b0;
                end else if (!mem_sel) begin
                    mem_sel = 1'b1; mem_re = 1'b1; mem_we = 1'b0; mem_bios = 1'b0;
                    mem_adr = {19'($urandom()), 2'b00}; mem_be = 4'hF;
                end
            end
        end
        rst_n = 1'b0;
        mem_sel = 1'b0; mem_re = 1'b0; mem_we = 1'b0;
        repeat ($urandom_range(20, 1)) @(negedge clk);
        rst_n = 1'b1;
        t = 0;
        do begin
            @(negedge clk); t++;
            if (t > 100000) $fatal(1, "FAIL: busy 100,000 clocks after a reset in kind %0d state %0d", at[4:3], at[2:0]);
        end while (busy);
        for (int w = 0; w < (1 << 18); w++)
            for (int b = 0; b < 8; b++) ref_ram[8 * w + b] = u_mem.mem[w][8*b +: 8];
        n_resets++;
    endtask

    //-----------------------------------------------------------------------------------
    // The SPU: sound RAM halfwords, reads and writes, a request held until taken
    //-----------------------------------------------------------------------------------
    logic spu_on = 1'b0;
    longint n_spu = 0;
    initial begin
        wait (spu_on);
        while (spu_on) begin
            logic        we;
            logic [17:0] a;
            logic [15:0] d, want;
            we = $urandom_range(3) == 0;            // set on every pass (a static block)
            a  = $urandom_range(7) == 0 ? 18'($urandom()) : 18'($urandom_range(2047));
            d  = 16'($urandom());
            @(negedge clk);
            sram_we = we; sram_re = !we; sram_addr = a; sram_wdat = d;
            #1;
            while (!sram_rdy) begin @(negedge clk); #1; end
            want = ref_sram[a];
            if (we) ref_sram[a] = d;
            @(posedge clk); #1;
            sram_we = 1'b0; sram_re = 1'b0;
            if (!we && sram_rdat !== want) begin
                errors++;
                if (errors < 20) $display("FAIL: sound RAM read %h gave %h, expected %h", a, sram_rdat, want);
            end
            n_spu++;
            repeat ($urandom_range(40, 2)) @(posedge clk);
        end
    end

    //-----------------------------------------------------------------------------------
    // The run
    //-----------------------------------------------------------------------------------
    initial begin
        begin                                   // the bench's own choices follow +SEED too
            int unsigned sd = 1;
            void'($value$plusargs("SEED=%d", sd));
            void'($urandom(sd));
        end
        for (int i = 0; i < (1 << 21); i++) ref_ram[i] = 8'd0;
        for (int i = 0; i < (1 << 18); i++) ref_sram[i] = 16'd0;
        repeat (4) @(posedge clk);
        for (int i = 0; i < (1 << 16); i++)     // after the model's own clearing
            u_mem.mem[((BIOS_BASE - RAM_BASE) >> 3) + i] =
                {bios_word(19'(8 * i + 4)), bios_word(19'(8 * i))};
        port_rst_n = 1'b1;
        rst_n = 1'b1;
        @(negedge clk);
        wait (!busy);
        @(posedge clk);
        spu_on = 1'b1;
        hot = 21'($urandom()) & ~21'd127;
        for (int t = 0; t < OPS; t++) begin
            if ($urandom_range(99) == 0) hot = 21'($urandom()) & ~21'd127;
            if (t % 500 == 499) reset_at(RST_AT[(t / 500) % 8]);
            if ($urandom_range(9) == 0) stream();
            else repeat ($urandom_range(8, 1)) cpu_op();
        end
        spu_on = 1'b0;
        repeat (200) @(posedge clk);            // the buffer's idle time, the last SPU op
        if (err) begin errors++; $display("FAIL: o_err set (dbg %h)", dbg); end
        if (dut.r_wb_v != 2'b00) begin errors++; $display("FAIL: the buffer still holds lines"); end
        if (n_fill != n_ar) begin
            errors++; $display("FAIL: %0d line fills started but %0d main RAM or BIOS reads", n_fill, n_ar);
        end
        if (n_hit == 0 || n_hit + n_fill != n_rd) begin
            errors++; $display("FAIL: %0d hits and %0d fills for %0d reads", n_hit, n_fill, n_rd);
        end
        for (int w = 0; w < (1 << 18); w++)
            for (int b = 0; b < 8; b++)
                if (u_mem.mem[w][8*b +: 8] !== ref_ram[8 * w + b]) begin
                    errors++;
                    if (errors < 20) $display("FAIL: DDR main RAM byte %h is %h, expected %h",
                                              8 * w + b, u_mem.mem[w][8*b +: 8], ref_ram[8 * w + b]);
                end
        $display("ps1_ddr_tb: %0d resets in the middle of a transaction", n_resets);
        $display("ps1_ddr_tb: %0d reads, %.2f clocks each, %.1f%% cache hits (%0d lines); %0d writes, %.2f clocks each, in %0d AXI writes (%0d beats); %0d SPU accesses",
                 n_rd, real'(c_rd) / n_rd, 100.0 * n_hit / n_rd, 1 << `MC_LINES,
                 n_wr, real'(c_wr) / n_wr, n_aw, n_beats, n_spu);
        if (errors != 0) $fatal(1, "FAIL: ps1_ddr_tb: %0d errors", errors);
        $display("PASS: ps1_ddr_tb: every read and the whole of main RAM match the reference");
        $finish;
    end
endmodule : ps1_ddr_tb
`default_nettype wire
