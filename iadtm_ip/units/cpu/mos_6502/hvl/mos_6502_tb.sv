//------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2026 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mos_6502_tb
// Description:
//   Smoke testbench for the mos_6502 top-level skeleton.
//   Verifies:
//     1) Reset vector fetch at 16'hFFFC.
//     2) LDA immediate loads accumulator with 8'h42.
//     3) STA absolute stores 8'h42 to address 16'h00FF.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype wire
module mos_6502_tb;

    localparam int A = 16;
    localparam int D = 8;

    reg          clk;
    reg          rst_n;
    reg          m2;
    reg          irq_n;
    reg          nmi_n;
    reg  [D-1:0] dat_i;
    wire [D-1:0] dat_o;
    wire [A-1:0] adr_o;
    wire         rd_wr_n_o;

    reg [7:0] mem [0:65535];

    // DUT
    mos_6502 #(
        .A (A),
        .D (D)
    ) dut (
        .i_clk    ( clk      ),
        .i_rst_n  ( rst_n    ),
        .i_m2     ( m2       ),
        .i_irq_n  ( irq_n    ),
        .i_nmi_n  ( nmi_n    ),
        .i_dat    ( dat_i    ),
        .o_dat    ( dat_o    ),
        .o_adr    ( adr_o    ),
        .o_rd_wr_n( rd_wr_n_o)
    );

    // Simple memory model.
    always @* begin
        dat_i = mem[adr_o];
    end

    always @(posedge clk) begin
        if (!rd_wr_n_o)
            mem[adr_o] <= dat_o;
    end

    // Clock generation.
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // M2 held high for this smoke test.
    initial begin
        m2 = 1'b1;
    end

    initial begin
        integer i;

        // Default setup.
        rst_n = 1'b0;
        irq_n = 1'b1;
        nmi_n = 1'b1;

        for (i = 0; i < 65536; i = i + 1)
            mem[i] = 8'hEA; // NOP fill

        // Program at reset vector location.
        // FFFC: A9 42   ; LDA #$42
        // FFFE: 8D FF 00; STA $00FF
        mem[16'hFFFC] = 8'hA9;
        mem[16'hFFFD] = 8'h42;
        mem[16'hFFFE] = 8'h8D;
        mem[16'hFFFF] = 8'hFF;
        mem[16'h0000] = 8'h00;

        $dumpfile("mos_6502_tb.vcd");
        $dumpvars(0, mos_6502_tb);

        // Release reset.
        #20;
        rst_n = 1'b1;

        // 1) After reset release, first fetch should point at FFFC.
        @(posedge clk);
        #1;
        if (adr_o !== 16'hFFFC) begin
            $error("Reset vector fetch address mismatch. Expected FFFC, got %h", adr_o);
            $finish;
        end

        // Allow cycles for opcode + operand-low + operand-high microstates.
        repeat (20) @(posedge clk);

        // 2) LDA #$42 should update accumulator in this skeleton flow.
        if (dut.reg_a_q !== 8'h42) begin
            $error("Accumulator mismatch. Expected 42, got %h", dut.reg_a_q);
            $finish;
        end

        // 3) STA abs should write accumulator value to 0x00FF.
        if (mem[16'h00FF] !== 8'h42) begin
            $error("Store write mismatch. Expected mem[00FF]=42, got %h", mem[16'h00FF]);
            $finish;
        end

        $display("[mos_6502_tb] SMOKE TEST PASS");
        $finish;
    end

endmodule : mos_6502_tb
`default_nettype wire
