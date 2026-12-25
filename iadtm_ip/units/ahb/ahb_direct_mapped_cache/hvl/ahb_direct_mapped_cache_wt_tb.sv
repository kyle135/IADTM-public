// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
//---------------------------------------------------------------------------------------
// ahb_direct_mapped_cache_wt_tb: WRITE_THROUGH, NUM_LINES and i_invalidate
//
// A pipelined AHB master issues random word, halfword and byte reads and writes over three
// times the cache's size, so lines conflict. A second agent (the "host") writes memory
// behind the cache and then pulses i_invalidate. A memory model with random wait states
// answers the cache. Checks:
//   - every read returns the last value written, by the master or the host;
//   - with write-through, memory holds each write by the time the master sees it complete,
//     and there is exactly one memory write per master write (nothing is written back);
//   - every NUM_LINES and seed given.
// Plusargs: +SEED=n, +OPS=n (default 20000).
//---------------------------------------------------------------------------------------
module ahb_direct_mapped_cache_wt_tb;
    localparam int A = 32;
    localparam int D = 32;
`ifdef WT_LINES
    localparam int LINES = `WT_LINES;
`else
    localparam int LINES = 16;
`endif
    localparam int WORDS = LINES * 4 * 3;           // three cache sizes

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    // Master side
    logic         s_hsel = 1'b0, s_hwrite = 1'b0;
    logic [  1:0] s_htrans = 2'b00;
    logic [  2:0] s_hsize = 3'b010;
    logic [A-1:0] s_haddr = '0;
    logic [D-1:0] s_hwdata;
    logic [D-1:0] s_hrdata;
    logic         s_hready;
    logic         invalidate = 1'b0;

    // Memory side
    logic         m_hsel, m_hwrite;
    logic [  1:0] m_htrans;
    logic [  2:0] m_hsize;
    logic [A-1:0] m_haddr;
    logic [D-1:0] m_hwdata, m_hrdata;
    logic         m_hready = 1'b1;

    ahb_direct_mapped_cache #(.A(A), .D(D), .NUM_LINES(LINES), .WRITE_THROUGH(1'b1)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_invalidate(invalidate),
        .i_s_HSEL(s_hsel), .i_s_HTRANS(s_htrans), .s_HWRITE(s_hwrite), .s_HSIZE(s_hsize),
        .s_HADDR(s_haddr), .s_HWDATA(s_hwdata), .s_HRDATA(s_hrdata), .s_HREADY(s_hready),
        .m_HSEL(m_hsel), .m_HTRANS(m_htrans), .m_HWRITE(m_hwrite), .m_HSIZE(m_hsize),
        .m_HADDR(m_haddr), .m_HWDATA(m_hwdata), .m_HRDATA(m_hrdata), .m_HREADY(m_hready));

    //-----------------------------------------------------------------------------------
    // Memory: an AHB slave with random wait states; the host writes it through host_*
    //-----------------------------------------------------------------------------------
    logic [D-1:0] mem [0:WORDS-1];
    logic         mdp_v = 1'b0, mdp_we = 1'b0;
    logic [A-1:0] mdp_addr = '0;
    logic         host_req = 1'b0;
    int           host_idx = 0;
    logic [D-1:0] host_data = '0;
    int           mem_writes = 0, mem_errors = 0;

    function automatic int widx(input logic [A-1:0] a);
        return int'((a >> 2) % WORDS);
    endfunction

    always @(posedge clk) begin
        if (m_hready) begin
            if (mdp_v && mdp_we) begin
                mem[widx(mdp_addr)] <= m_hwdata;
                mem_writes <= mem_writes + 1;
            end
            mdp_v    <= m_hsel && m_htrans[1];
            mdp_we   <= m_hwrite;
            mdp_addr <= m_haddr;
            if (m_hsel && m_htrans[1] && m_hsize != 3'b010) mem_errors <= mem_errors + 1;
        end
        if (host_req) mem[host_idx] <= host_data;
        m_hready <= ($urandom_range(0, 9) < 7);
    end
    assign m_hrdata = mdp_v ? mem[widx(mdp_addr)] : 32'hDEAD_DEAD;

    //-----------------------------------------------------------------------------------
    // Master and host: one synchronous block, so their order is the clock's
    //-----------------------------------------------------------------------------------
    logic [D-1:0] shadow [0:WORDS-1];
    // Address phase on the bus now, and the transfer in its data phase
    logic         ap_v = 1'b0, ap_we = 1'b0;
    logic [A-1:0] ap_addr = '0;
    logic [  2:0] ap_size = 3'b010;
    logic [D-1:0] ap_wdata = '0;
    logic         dp_v = 1'b0, dp_we = 1'b0;
    logic [A-1:0] dp_addr = '0;
    logic [  2:0] dp_size = 3'b010;
    logic [D-1:0] dp_wdata = '0;
    assign s_hwdata = dp_wdata;

    int ops = 20000, done = 0, reads = 0, writes = 0, host_ops = 0, errors = 0;
    int host_phase = 0;
    bit finished = 1'b0;
    bit ap_prev;                                    // An address phase ended at this edge
    int r, sz;
    logic [A-1:0] a;

    function automatic logic [3:0] be_of(input logic [A-1:0] a, input logic [2:0] sz);
        return (sz == 3'd0) ? 4'b0001 << a[1:0] : (sz == 3'd1) ? 4'b0011 << {a[1], 1'b0} : 4'b1111;
    endfunction

    function automatic logic [D-1:0] merge(input logic [D-1:0] o, input logic [D-1:0] n, input logic [3:0] be);
        for (int b = 0; b < 4; b++) if (be[b]) o[8*b +: 8] = n[8*b +: 8];
        return o;
    endfunction

    always @(posedge clk) if (rst_n && !finished) begin
        invalidate <= 1'b0;
        host_req   <= 1'b0;
        if (s_hready) begin
            // The data phase ends: check it against the reference
            if (dp_v) begin
                if (dp_we) begin
                    shadow[widx(dp_addr)] = merge(shadow[widx(dp_addr)], dp_wdata, be_of(dp_addr, dp_size));
                    if (mem[widx(dp_addr)] !== shadow[widx(dp_addr)]) begin
                        if (errors < 10)
                            $display("[wt_tb] FAIL: after a write to %h memory holds %h, expected %h",
                                     dp_addr, mem[widx(dp_addr)], shadow[widx(dp_addr)]);
                        errors++;
                    end
                    writes++;
                end else begin
                    if (s_hrdata !== shadow[widx(dp_addr)]) begin
                        if (errors < 10)
                            $display("[wt_tb] FAIL: read %h returned %h, expected %h",
                                     dp_addr, s_hrdata, shadow[widx(dp_addr)]);
                        errors++;
                    end
                    reads++;
                end
                done++;
            end
            // The address phase ends: it moves to the data phase
            dp_v <= ap_v; dp_we <= ap_we; dp_addr <= ap_addr; dp_size <= ap_size; dp_wdata <= ap_wdata;

            // The next address phase
            ap_prev = ap_v;
            ap_v = 1'b0;
            if (host_phase == 1) begin
                // The bus has drained: the host writes a word, then invalidates
                if (!dp_v && !ap_prev) begin
                    host_idx  = $urandom_range(0, WORDS - 1);
                    host_data = $urandom;
                    host_req  <= 1'b1;
                    host_phase = 2;
                end
            end else if (host_phase == 2) begin
                shadow[host_idx] = host_data;
                invalidate <= 1'b1;
                host_phase = 3;
            end else if (host_phase == 3) begin
                host_phase = 0;
                host_ops++;
            end else if (done >= ops) begin
                if (!dp_v && !ap_prev) finished = 1'b1;
            end else begin
                r = $urandom_range(0, 99);
                if (r < 3) host_phase = 1;
                else if (r < 15) ;                          // idle
                else begin
                    sz = $urandom_range(0, 2);
                    a  = A'($urandom_range(0, WORDS - 1)) << 2;
                    if (sz == 0) a[1:0] = 2'($urandom_range(0, 3));
                    if (sz == 1) a[1]   = 1'($urandom_range(0, 1));
                    ap_v = 1'b1; ap_we = ($urandom_range(0, 1) == 1); ap_addr = a;
                    ap_size = (ap_we) ? 3'(sz) : 3'b010;
                    if (!ap_we) ap_addr[1:0] = 2'b00;
                    ap_wdata = $urandom;
                end
            end
            s_hsel   <= ap_v;
            s_htrans <= ap_v ? 2'b10 : 2'b00;
            s_hwrite <= ap_we;
            s_haddr  <= ap_addr;
            s_hsize  <= ap_size;
        end
    end

    initial begin
        int seed;
        if ($value$plusargs("SEED=%d", seed)) void'($urandom(seed));
        void'($value$plusargs("OPS=%d", ops));
        for (int i = 0; i < WORDS; i++) begin
            mem[i]    = $urandom;
            shadow[i] = mem[i];
        end
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        fork
            wait (finished);
            begin
                repeat (ops * 200) @(posedge clk);
                $display("[wt_tb] FAIL: TIMEOUT after %0d of %0d transfers", done, ops);
                $fatal(1);
            end
        join_any
        repeat (5) @(posedge clk);
        if (mem_writes != writes) begin
            $display("[wt_tb] FAIL: %0d memory writes for %0d master writes", mem_writes, writes);
            errors++;
        end
        if (mem_errors != 0) begin
            $display("[wt_tb] FAIL: %0d memory transfers were not words", mem_errors);
            errors++;
        end
        $display("[wt_tb] NUM_LINES %0d: %0d reads, %0d writes, %0d host writes with invalidate, %0d memory writes",
                 LINES, reads, writes, host_ops, mem_writes);
        if (errors == 0) $display("[wt_tb] SIMULATION PASS");
        else begin
            $display("[wt_tb] SIMULATION FAIL: %0d errors", errors);
            $fatal(1);
        end
        $finish;
    end
endmodule
