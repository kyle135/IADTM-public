//------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mos_6502_rmw_read_tb
// Description:
//   Read-modify-write against a register whose read has a side effect (BUG-064):
//   $2002 and $2012 read $80 until they are read, then $00, like the NES PPUSTATUS
//   vblank bit. The NMOS part reads ROL abs's operand once and rotates that byte;
//   ROL abs,X reads twice (the dummy read at the uncorrected address, then the
//   real one), so it rotates the cleared byte. Writes to the two registers are
//   ignored. As blargg's instr_misc/03-dummy_reads tests 9 and 10:
//
//     8000: D8          CLD
//     8001: A9 00       LDA #$00
//     8003: 18          CLC
//     8004: 2E 02 20    ROL $2002       ; one read: C = 1
//     8007: 6A          ROR A           ; A = $80
//     8008: 8D 00 02    STA $0200
//     800B: A2 02       LDX #$02
//     800D: A9 00       LDA #$00
//     800F: 18          CLC
//     8010: 3E 10 20    ROL $2010,X     ; two reads of $2012: C = 0
//     8013: 6A          ROR A           ; A = $00
//     8014: 8D 01 02    STA $0201
//     8017: 4C 17 80    JMP $8017
//
//   Checks: $0200 = $80, $0201 = $00, and each register was read exactly as
//   often as the NMOS part reads it (once, twice).
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype none
module mos_6502_rmw_read_tb;

    localparam int A = 16;
    localparam int D = 8;

    reg          clk;
    reg          rst_n;
    wire [D-1:0] dat_i;
    wire [D-1:0] dat_o;
    wire [A-1:0] adr_o;
    wire         rd_wr_n_o;
    integer      errors;
    integer      i;
    integer      reads_2002;
    integer      reads_2012;

    reg [7:0] mem [0:65535];
    reg [7:0] r_2002;
    reg [7:0] r_2012;

    mos_6502 #(.A(A), .D(D)) dut (
        .i_clk          ( clk       ),
        .i_rst_n        ( rst_n     ),
        .i_phi1         ( 1'b0      ),
        .i_m2_ext       ( 1'b1      ),
        .i_ready_n      ( 1'b1      ),
        .i_so_n         ( 1'b1      ),
        .i_irq_n        ( 1'b1      ),
        .i_nmi_n        ( 1'b1      ),
        .i_dat          ( dat_i     ),
        .o_dat          ( dat_o     ),
        .o_adr          ( adr_o     ),
        .o_rd_wr_n      ( rd_wr_n_o ),
        .o_sync         (           ),
        .o_phi2_stopped (           ));

    // The two side-effect registers read combinationally, as memory does; a read
    // cycle clears bit 7 at the clock edge that ends it.
    assign dat_i = (adr_o == 16'h2002) ? r_2002 :
                   (adr_o == 16'h2012) ? r_2012 : mem[adr_o];

    always @(posedge clk) begin
        if (rst_n) begin
            if (!rd_wr_n_o) begin
                if (adr_o != 16'h2002 && adr_o != 16'h2012) mem[adr_o] <= dat_o;
            end
            else if (adr_o == 16'h2002) begin
                r_2002[7]  <= 1'b0;
                reads_2002 <= reads_2002 + 1;
            end
            else if (adr_o == 16'h2012) begin
                r_2012[7]  <= 1'b0;
                reads_2012 <= reads_2012 + 1;
            end
        end
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic check;
        input [8*32-1:0] name;
        input integer    actual;
        input integer    expected;
        begin
            if (actual !== expected) begin
                errors = errors + 1;
                $display("[FAIL] %0s: %0h, expected %0h", name, actual, expected);
            end
            else $display("[PASS] %0s = %0h", name, actual);
        end
    endtask

    initial begin
        errors     = 0;
        reads_2002 = 0;
        reads_2012 = 0;
        r_2002     = 8'h80;
        r_2012     = 8'h80;
        for (i = 0; i < 65536; i = i + 1) mem[i] = 8'hEA;
        mem[16'hFFFC] = 8'h00; mem[16'hFFFD] = 8'h80;
        mem[16'h8000] = 8'hD8;                                              // CLD
        mem[16'h8001] = 8'hA9; mem[16'h8002] = 8'h00;                       // LDA #$00
        mem[16'h8003] = 8'h18;                                              // CLC
        mem[16'h8004] = 8'h2E; mem[16'h8005] = 8'h02; mem[16'h8006] = 8'h20; // ROL $2002
        mem[16'h8007] = 8'h6A;                                              // ROR A
        mem[16'h8008] = 8'h8D; mem[16'h8009] = 8'h00; mem[16'h800A] = 8'h02; // STA $0200
        mem[16'h800B] = 8'hA2; mem[16'h800C] = 8'h02;                       // LDX #$02
        mem[16'h800D] = 8'hA9; mem[16'h800E] = 8'h00;                       // LDA #$00
        mem[16'h800F] = 8'h18;                                              // CLC
        mem[16'h8010] = 8'h3E; mem[16'h8011] = 8'h10; mem[16'h8012] = 8'h20; // ROL $2010,X
        mem[16'h8013] = 8'h6A;                                              // ROR A
        mem[16'h8014] = 8'h8D; mem[16'h8015] = 8'h01; mem[16'h8016] = 8'h02; // STA $0201
        mem[16'h8017] = 8'h4C; mem[16'h8018] = 8'h17; mem[16'h8019] = 8'h80; // JMP $8017
        mem[16'h0200] = 8'h5A;                                              // sentinels
        mem[16'h0201] = 8'h5A;

        rst_n = 1'b0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        repeat (200) @(negedge clk);

        check("ROL abs: A after ROR A",   mem[16'h0200], 8'h80);
        check("ROL abs,X: A after ROR A", mem[16'h0201], 8'h00);
        check("ROL abs: reads of $2002",  reads_2002, 1);
        check("ROL abs,X: reads of $2012", reads_2012, 2);

        $display("mos_6502_rmw_read_tb: %0d errors", errors);
        if (errors == 0) $display("PASS");
        else             $display("SIMULATION FAIL");
        $finish;
    end

endmodule
`default_nettype wire
