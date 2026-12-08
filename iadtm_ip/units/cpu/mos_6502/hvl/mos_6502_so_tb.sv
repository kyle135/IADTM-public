//------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2026 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mos_6502_so_tb
// Description:
//   SO (set-overflow) pin bench. The program waits in BVC for SO, saves P with
//   PHP/PLA, clears V with CLV while SO is still held low, and saves P again:
//
//     8000: D8          CLD
//     8001: B8          CLV
//     8002: 38          SEC
//     8003: A9 80       LDA #$80        ; N = 1, Z = 0, C = 1
//     8005: 50 FE       BVC $8005       ; wait here until SO sets V
//     8007: 08 68       PHP / PLA
//     8009: 8D 00 02    STA $0200       ; P after the SO edge
//     800C: B8          CLV             ; SO still low: no new edge
//     800D: EA EA EA EA NOP x4
//     8011: 08 68       PHP / PLA
//     8013: 8D 01 02    STA $0201       ; P with V cleared again
//     8016: 4C 16 80    JMP $8016
//
//   Checks, for SO falling at eight different cycle offsets in the BVC loop:
//     - the CPU stays in the loop until SO falls ($0200 untouched);
//     - $0200 = N V 1 B D I Z C = 1 1 1 1 0 x 0 1: V set and nothing else
//       changed (an SO edge outside a P write must not apply the current
//       instruction's flag decode);
//     - $0201 = 1 0 1 1 0 x 0 1: holding SO low sets V only once.
//   I is not checked (x).
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype none
module mos_6502_so_tb;

    localparam int A = 16;
    localparam int D = 8;

    reg          clk;
    reg          rst_n;
    reg          so_n;
    wire [D-1:0] dat_i;
    wire [D-1:0] dat_o;
    wire [A-1:0] adr_o;
    wire         rd_wr_n_o;
    integer      errors;
    integer      checks;
    integer      offset;
    integer      i;

    reg [7:0] mem [0:65535];

    mos_6502 #(.A(A), .D(D)) dut (
        .i_clk          ( clk       ),
        .i_rst_n        ( rst_n     ),
        .i_phi1         ( 1'b0      ),
        .i_m2_ext       ( 1'b1      ),
        .i_ready_n      ( 1'b1      ),
        .i_so_n         ( so_n      ),
        .i_irq_n        ( 1'b1      ),
        .i_nmi_n        ( 1'b1      ),
        .i_dat          ( dat_i     ),
        .o_dat          ( dat_o     ),
        .o_adr          ( adr_o     ),
        .o_rd_wr_n      ( rd_wr_n_o ),
        .o_sync         (           ),
        .o_phi2_stopped (           ));

    assign dat_i = mem[adr_o];

    always @(posedge clk) begin
        if (!rd_wr_n_o)
            mem[adr_o] <= dat_o;
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic check;
        input [8*24-1:0] name;
        input [7:0]      actual;
        input [7:0]      expected;
        begin
            checks = checks + 1;
            if ((actual & 8'hFB) !== expected) begin
                errors = errors + 1;
                $display("[FAIL] offset %0d %0s: %h (I masked) expected %h",
                         offset, name, actual & 8'hFB, expected);
            end
        end
    endtask

    task automatic load_program;
        begin
            for (i = 0; i < 65536; i = i + 1) mem[i] = 8'hEA;
            mem[16'hFFFC] = 8'h00; mem[16'hFFFD] = 8'h80;
            mem[16'h8000] = 8'hD8;                                  // CLD
            mem[16'h8001] = 8'hB8;                                  // CLV
            mem[16'h8002] = 8'h38;                                  // SEC
            mem[16'h8003] = 8'hA9; mem[16'h8004] = 8'h80;           // LDA #$80
            mem[16'h8005] = 8'h50; mem[16'h8006] = 8'hFE;           // BVC $8005
            mem[16'h8007] = 8'h08; mem[16'h8008] = 8'h68;           // PHP, PLA
            mem[16'h8009] = 8'h8D; mem[16'h800A] = 8'h00; mem[16'h800B] = 8'h02;
            mem[16'h800C] = 8'hB8;                                  // CLV
            mem[16'h8011] = 8'h08; mem[16'h8012] = 8'h68;           // PHP, PLA
            mem[16'h8013] = 8'h8D; mem[16'h8014] = 8'h01; mem[16'h8015] = 8'h02;
            mem[16'h8016] = 8'h4C; mem[16'h8017] = 8'h16; mem[16'h8018] = 8'h80;
            mem[16'h0200] = 8'h5A;                                  // sentinels
            mem[16'h0201] = 8'h5A;
        end
    endtask

    initial begin
        errors = 0;
        checks = 0;
        so_n   = 1'b1;
        rst_n  = 1'b0;

        for (offset = 0; offset < 8; offset = offset + 1) begin
            load_program();
            so_n  = 1'b1;
            rst_n = 1'b0;
            repeat (3) @(negedge clk);
            rst_n = 1'b1;
            // Reset sequence and the first instructions take about 20 clocks; wait
            // well into the BVC loop, then step the SO edge across its cycles.
            repeat (60 + offset) @(negedge clk);
            check("still waiting", mem[16'h0200], 8'h5A & 8'hFB);
            so_n = 1'b0;
            repeat (200) @(negedge clk);
            check("P after SO", mem[16'h0200], 8'hF1);
            check("P after CLV", mem[16'h0201], 8'hB1);
            so_n = 1'b1;
        end

        $display("mos_6502_so_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("PASS");
        else             $display("SIMULATION FAIL");
        $finish;
    end

endmodule
`default_nettype wire
