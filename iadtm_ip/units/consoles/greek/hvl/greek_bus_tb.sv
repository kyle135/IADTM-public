//---------------------------------------------------------------------------------------
//  Copyright (c) 2027 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_bus_tb.sv
//  Module:      greek_bus_tb
//  Description:
//      greek_bus with its RAM, the way to the DDR and a model of it, the SH-2 at a half, a third and
//      a fifth of the clock. The bench asks as hit_sh2 does: one cycle at a time, held until it is
//      answered, and lines of four words, the wanted one last. Against its own copy of the memories:
//      every word read; that whatever was written is in the memory before an engine's register is read
//      or written; what reads 0; o_fault. And the clocks: a write to the RAM one, also right after
//      another, one to the DDR one, a word from the RAM three, a line from it six.
//
//  Date:        2027-01-01
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module greek_bus_tb;
    localparam int OPS = 30000;
    logic          clk = 1'b0, rst_n = 1'b0, ce = 1'b0;
    always #5 clk = !clk;
    int            div = 2, phase = 0;
    always @(posedge clk) begin phase <= (phase >= div - 1) ? 0 : phase + 1; ce <= (phase >= div - 1); end

    logic          req = 0, we = 0, burst = 0;
    logic [26:0]   adr = 0;
    logic [3:0]    be = 0;
    logic [31:0]   wdat = 0;
    wire           ready;
    wire  [31:0]   rdat;
    wire  [26:0]   c_adr;
    wire           c_we, ram_ena, ddr_ena, ddr_line, ddr_done, ddr_error, psel, tri_psel, penable, fault;
    wire  [3:0]    c_be;
    wire  [31:0]   c_wdat, ram_wdat, ram_rdat;
    wire  [16:2]   ram_adr;
    wire  [127:0]  ddr_data;
    logic          pready = 0;
    logic [31:0]   prdata = 0;
    wire  [31:0]   araddr, awaddr;
    wire  [1:0]    arid, rid, rresp, bresp;
    wire  [3:0]    arlen;
    wire           arvalid, arready, rlast, rvalid, rready, awvalid, awready, wvalid, wready, bvalid, bready;
    wire  [63:0]   rdata, wdata;
    wire  [7:0]    wstrb;
    int            m_errors, m_reads, m_writes;
    wire           ram_pair;
    wire  [31:0]   mate, ram_mate;              // The other word of 8 bytes

    greek_bus #( .HEX_FILE ( "sw/greek_demo.hex" ) ) u_dut (
        .i_clk ( clk ), .i_ce ( ce ), .i_rst_n ( rst_n ),
        .i_req ( req ), .i_adr ( adr ), .i_we ( we ), .i_burst ( burst ), .i_be ( be ), .i_wdat ( wdat ), .o_ready ( ready ), .o_rdat ( rdat ), .o_rdat_mate ( mate ),
        .o_adr ( c_adr ), .o_we ( c_we ), .o_be ( c_be ), .o_wdat ( c_wdat ),
        .o_ram_ena ( ram_ena ), .o_ram_adr ( ram_adr ), .o_ram_wdat ( ram_wdat ), .i_ram_rdat ( ram_rdat ), .o_ram_pair ( ram_pair ), .i_ram_rdat_mate ( ram_mate ),
        .o_ddr_ena ( ddr_ena ), .o_ddr_line ( ddr_line ), .i_ddr_done ( ddr_done ), .i_ddr_line ( ddr_data ),
        .o_psel ( psel ), .o_tri_psel ( tri_psel ), .o_penable ( penable ), .i_pready ( pready ), .i_prdata ( prdata ), .i_pslverr ( 1'b0 ),
        .i_pads ( 32'h1234_5678 ), .i_sticks ( 32'h9ABC_DEF0 ), .o_fault ( fault ));
    greek_ram u_ram (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ena ( ram_ena ), .i_we ( c_we ), .i_adr ( ram_adr ), .i_be ( c_be ), .i_wdat ( ram_wdat ), .o_rdat ( ram_rdat ), .i_pair ( ram_pair ), .o_rdat_mate ( ram_mate ),
        .i_araddr ( 32'd0 ), .i_arlen ( 4'd0 ), .i_arvalid ( 1'b0 ), .o_arready (), .o_rdata (), .o_rresp (), .o_rlast (), .o_rvalid (), .i_rready ( 1'b1 ));
    greek_ddr u_way (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ena ( ddr_ena ), .i_line ( ddr_line ), .i_we ( c_we ), .i_adr ( c_adr[25:2] ), .i_be ( c_be ), .i_wdat ( c_wdat ),
        .o_done ( ddr_done ), .o_line ( ddr_data ), .o_error ( ddr_error ),
        .i_se_araddr ( 32'd0 ), .i_se_arlen ( 4'd0 ), .i_se_arvalid ( 1'b0 ), .o_se_arready (), .o_se_rdata (), .o_se_rresp (), .o_se_rlast (), .o_se_rvalid (), .i_se_rready ( 1'b1 ),
        .i_sm_araddr ( 32'd0 ), .i_sm_arvalid ( 1'b0 ), .o_sm_arready (), .o_sm_rdata (), .o_sm_rresp (), .o_sm_rvalid (),
        .i_te_araddr ( 32'd0 ), .i_te_arvalid ( 1'b0 ), .o_te_arready (), .o_te_rdata (), .o_te_rresp (), .o_te_rlast (), .o_te_rvalid (),
        .o_ram_arvalid (), .i_ram_arready ( 1'b0 ), .i_ram_rdata ( 64'd0 ), .i_ram_rresp ( 2'd0 ), .i_ram_rlast ( 1'b0 ), .i_ram_rvalid ( 1'b0 ), .o_ram_rready (),
        .o_araddr ( araddr ), .o_arid ( arid ), .o_arlen ( arlen ), .o_arvalid ( arvalid ), .i_arready ( arready ),
        .i_rdata ( rdata ), .i_rid ( rid ), .i_rresp ( rresp ), .i_rlast ( rlast ), .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awvalid ( awvalid ), .i_awready ( awready ), .o_wdata ( wdata ), .o_wstrb ( wstrb ),
        .o_wvalid ( wvalid ), .i_wready ( wready ), .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ));
    greek_ddr_model u_model (
        .i_clk ( clk ), .i_araddr ( araddr ), .i_arid ( arid ), .i_arlen ( arlen ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( rid ), .o_rresp ( rresp ), .o_rlast ( rlast ), .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awvalid ( awvalid ), .o_awready ( awready ), .i_wdata ( wdata ), .i_wstrb ( wstrb ),
        .i_wvalid ( wvalid ), .o_wready ( wready ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ),
        .o_errors ( m_errors ), .o_reads ( m_reads ), .o_writes ( m_writes ));

    int checks, failed;
    function automatic void check(input logic [31:0] got, input logic [31:0] want, input string what);
        checks++;
        if (got !== want) begin
            failed++;
            if (failed <= 20) $display("[FAIL] %s: got %08x, want %08x at %0t", what, got, want, $time);
        end
    endfunction

    // The engines: eight registers, which answer after 0 to 3 clocks
    logic [31:0]   regs [0:7];
    int            ram_writes, ram_asked, ddr_asked, reg_cycles;
    typedef struct { int ram, ddr; } asked_t;
    asked_t        due [$];                     // For each register's cycle to come: the writes asked for before it
    always @(posedge clk) begin : ENGINES
        pready <= 1'b0;
        if (!rst_n) ram_writes <= 0;
        else begin
            if (ram_ena && c_we) ram_writes <= ram_writes + 1;
            if ((psel || tri_psel) && !penable) begin
                check(32'(due.size() != 0), 1, "a register's cycle that was asked for");
                if (due.size() != 0) begin
                    check(ram_writes, due[0].ram, "writes in the RAM before a register's cycle");
                    check(m_writes, due[0].ddr, "writes in the DDR before a register's cycle");
                    void'(due.pop_front());
                end
            end
            if (penable && !pready && ($urandom_range(3) == 0)) begin pready <= 1'b1; prdata <= regs[c_adr[4:2]]; end
            if (penable && pready) begin
                reg_cycles++;
                if (c_we) for (int i = 0; i < 4; i++) if (c_be[i]) regs[c_adr[4:2]][8*i +: 8] <= c_wdat[8*i +: 8];
            end
        end
    end : ENGINES

    // The bench's own copies: 64 words of each, at the start and the end of the memory
    logic [31:0]   rom [0:4095], ram [0:63], ddr [0:63], own [0:7];
    logic [31:0]   mate_q;
    int            clocks;                      // The SH-2's, of the last cycle or line
    // One of the SH-2's clocks: what is there at the edge with ce
    task automatic cycle(input logic [26:0] a, input bit w, input bit b, input logic [3:0] e, input logic [31:0] d, output logic [31:0] q);
        req = 1'b1; adr = a; we = w; burst = b; be = e; wdat = d;
        if ((a[26:13] == 14'h1000) || (a[26:16] == 11'h201)) due.push_back('{ram: ram_asked, ddr: ddr_asked});
        forever begin
            @(negedge clk);
            if (ce) begin
                clocks++;
                if (ready) begin q = rdat; mate_q = mate; @(posedge clk); #1; req = 1'b0; we = 1'b0; burst = 1'b0; return; end
            end
        end
    endtask
    function automatic logic [26:0] where(input int kind, input int n);      // 0 ROM, 1 RAM, 2 DDR
        case (kind)
            0:       return 27'(4 * n);
            1:       return 27'h3000000 + 27'(4 * (n % 32)) + (n >= 32 ? 27'h1FF80 : 27'd0);
            default: return 27'h4000000 + 27'(4 * (n % 32)) + (n >= 32 ? 27'h3FFFF80 : 27'd0);
        endcase
    endfunction
    function automatic logic [31:0] holds(input int kind, input int n);
        return kind == 0 ? rom[n] : kind == 1 ? ram[n] : ddr[n];
    endfunction
    task automatic store(input int kind, input int n, input logic [3:0] e, input logic [31:0] d);
        logic [31:0] q;
        if (kind == 1) ram_asked++; else ddr_asked++;
        for (int i = 0; i < 4; i++) if (e[i]) begin if (kind == 1) ram[n][8*i +: 8] = d[8*i +: 8]; else ddr[n][8*i +: 8] = d[8*i +: 8]; end
        cycle(where(kind, n), 1'b1, 1'b0, e, d, q);
    endtask
    task automatic line(input int kind, input int n);
        logic [31:0] q;
        int          m;
        for (int i = 0; i < 2; i++) begin           // The other half, and the half with the word
            m = n ^ (i == 0 ? 2 : 0);
            cycle(where(kind, m), 1'b0, 1'b1, 4'hF, $urandom, q);
            check(q, holds(kind, m), "word of a line");
            check(mate_q, holds(kind, m ^ 1), "other word of a line");
        end
    endtask
    task automatic rest(input int n); repeat (n * div) @(posedge clk); while (!ce) @(negedge clk); @(posedge clk); #1; endtask

    initial begin : TEST
        logic [31:0] q, d;
        logic [3:0]  e;
        int          n, k;
        $readmemh("sw/greek_demo.hex", rom);
        for (int speed = 0; speed < 3; speed++) begin
            div = speed == 0 ? 2 : speed == 1 ? 3 : 5;
            rst_n = 1'b0; req = 1'b0; ram_asked = 0; ddr_asked = m_writes;
            repeat (100) @(posedge clk);
            for (int i = 0; i < 8; i++) begin regs[i] = $urandom; own[i] = regs[i]; end
            rst_n = 1'b1;
            rest(3);
            for (int i = 0; i < 64; i++) begin store(1, i, 4'hF, $urandom); store(2, i, 4'hF, $urandom); end

            // The clocks
            rest(40); clocks = 0;
            for (int i = 0; i < 8; i++) store(1, i, 4'hF, $urandom);
            check(clocks, 8, "clocks of eight writes to the RAM");
            clocks = 0; store(2, 5, 4'hF, $urandom); check(clocks, 1, "clocks of a write to the DDR");
            rest(40); clocks = 0; own[2] = $urandom; cycle(27'h2018008, 1'b1, 1'b0, 4'hF, own[2], q);
            check(clocks, 1, "clocks of a corner for the triangle engine");
            rest(40); clocks = 0;
            cycle(where(1, 3), 1'b0, 1'b0, 4'hF, 32'd0, q); check(clocks, 3, "clocks of a word from the RAM"); check(q, ram[3], "word from the RAM");
            clocks = 0; line(1, 6); check(clocks, 4, "clocks of a line from the RAM");
            clocks = 0; line(0, 9); check(clocks, 4, "clocks of a line from the ROM");

            for (int i = 0; i < OPS; i++) begin
                k = $urandom_range(2); n = $urandom_range(63); d = $urandom; e = 4'($urandom_range(15));
                case ($urandom_range(16))
                    0, 1, 2, 3, 4: store(k == 0 ? 1 : k, n, e, d);
                    5, 6, 7, 8:    line(k, n);
                    9, 10, 11, 12: begin cycle(where(k, n), 1'b0, 1'b0, e, d, q); check(q, holds(k, n), "word"); end
                    13: begin                                   // A register, of one engine or another
                        n = $urandom_range(11);                 // To H'201002C, the triangle engine's that are waited for
                        for (int j = 0; j < 4; j++) if (e[j]) own[n & 7][8*j +: 8] = d[8*j +: 8];
                        cycle((k == 0 ? 27'h2000000 : k == 1 ? 27'h2001000 : 27'h2010000) + 27'(4 * n), 1'b1, 1'b0, e, d, q);
                        check(regs[n & 7], own[n & 7], "register, right after it was written");
                    end
                    16: begin                                   // For the triangle engine to draw: taken at once, and there when it is read
                        for (int c = 0; c <= k; c++) begin
                            n = $urandom_range(7); d = $urandom; e = 4'($urandom_range(15));
                            for (int j = 0; j < 4; j++) if (e[j]) own[n][8*j +: 8] = d[8*j +: 8];
                            cycle(27'h2018000 + 27'(4 * n), 1'b1, 1'b0, e, d, q);
                        end
                        if ($urandom_range(1) == 0) begin cycle(27'h2010000 + 27'(4 * n), 1'b0, 1'b0, 4'hF, d, q); check(q, own[n], "a corner, read back"); end
                    end
                    14: begin n = $urandom_range(7); cycle(27'h2000000 + 27'(4 * n), 1'b0, k == 0, 4'hF, d, q); check(q, own[n], "register"); end
                    default: begin n = $urandom_range(1); cycle(27'h2002000 + 27'(4 * n), 1'b0, 1'b0, 4'hF, d, q); check(q, n == 1 ? 32'h9ABC_DEF0 : 32'h1234_5678, n == 1 ? "sticks" : "pads"); end
                endcase
                if ($urandom_range(3) == 0) rest($urandom_range(12));
            end
            rest(200);
            check(ram_writes, ram_asked, "writes in the RAM");
            check(m_writes, ddr_asked, "writes in the DDR");
            check(32'(fault), 0, "no fault");
            case (speed)
                0:       cycle(27'h0000100, 1'b1, 1'b0, 4'hF, 32'd0, q);
                1:       begin cycle(27'h2002008, 1'b0, 1'b0, 4'hF, 32'd0, q); check(q, 0, "nothing there"); end
                default: cycle(27'h2002004, 1'b1, 1'b0, 4'hF, 32'd0, q);
            endcase
            rest(4);
            check(32'(fault), 1, "a fault");
            line(0, 0);                                         // The ROM is as it was
        end
        check(m_errors, 0, "what the AXI port doesn't allow");
        check(32'(ddr_error), 0, "no error from the DDR");
        check(32'(reg_cycles > OPS / 5), 1, "registers");
        if (failed == 0) $display("PASS: %0d checks, %0d DDR reads, %0d DDR writes", checks, m_reads, m_writes);
        else             $display("SIMULATION FAIL: %0d of %0d checks", failed, checks);
        $finish;
    end : TEST
    initial begin #200ms; $display("SIMULATION FAIL: it hangs"); $finish; end
endmodule : greek_bus_tb
`default_nettype wire
