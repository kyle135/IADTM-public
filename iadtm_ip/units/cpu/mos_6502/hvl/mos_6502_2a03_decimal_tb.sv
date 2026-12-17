// Author: Kyle D. Gilsdorf
//------------------------------------------------------------------------------
// Module: mos_6502_2a03_decimal_tb
// Description:
//   Verifies NES/Ricoh 2A03 decimal behavior: SED still sets the D flag, but
//   ADC/SBC execute binary arithmetic because the 2A03 disables BCD correction.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mos_6502_2a03_decimal_tb;

    localparam int A = 16;
    localparam int D = 8;

    logic         clk;
    logic         rst_n;
    wire  [7:0]  dat_i;
    wire  [7:0]  dat_o;
    wire  [15:0] adr_o;
    wire         rd_wr_n_o;

    logic [7:0] mem [0:65535];
    int         cycle;
    int         fails;

    mos_6502 #(
        .A(A),
        .D(D),
        .DECIMAL_ENABLE(1'b0)
    ) dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_phi1(1'b0),
        .i_m2_ext(1'b1),
        .i_irq_n(1'b1),
        .i_nmi_n(1'b1),
        .i_ready_n(1'b1),
        .i_so_n(1'b1),
        .i_dat(dat_i),
        .o_dat(dat_o),
        .o_adr(adr_o),
        .o_rd_wr_n(rd_wr_n_o),
        .o_sync(),
        .o_phi2_stopped()
    );

    assign dat_i = mem[adr_o];

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always_ff @(posedge clk) begin
        if (!rd_wr_n_o)
            mem[adr_o] <= dat_o;
    end

    task automatic check_byte(input [15:0] addr, input [7:0] exp, input string label);
        if (mem[addr] !== exp) begin
            fails++;
            $display("FAIL %s: mem[%04h]=%02h expected=%02h", label, addr, mem[addr], exp);
        end
    endtask

    initial begin
        for (int i = 0; i < 65536; i++)
            mem[i] = 8'hEA;

        // Reset vector -> $8000.
        mem[16'hFFFC] = 8'h00;
        mem[16'hFFFD] = 8'h80;

        // SED; CLC; LDA #$15; ADC #$27; STA $00F0; binary result must be $3C.
        mem[16'h8000] = 8'hF8;
        mem[16'h8001] = 8'h18;
        mem[16'h8002] = 8'hA9;
        mem[16'h8003] = 8'h15;
        mem[16'h8004] = 8'h69;
        mem[16'h8005] = 8'h27;
        mem[16'h8006] = 8'h8D;
        mem[16'h8007] = 8'hF0;
        mem[16'h8008] = 8'h00;

        // SEC; LDA #$50; SBC #$29; STA $00F1; binary result must be $27.
        mem[16'h8009] = 8'h38;
        mem[16'h800A] = 8'hA9;
        mem[16'h800B] = 8'h50;
        mem[16'h800C] = 8'hE9;
        mem[16'h800D] = 8'h29;
        mem[16'h800E] = 8'h8D;
        mem[16'h800F] = 8'hF1;
        mem[16'h8010] = 8'h00;

        // PHP; PLA; STA $00F2; D flag should still be stored as set.
        mem[16'h8011] = 8'h08;
        mem[16'h8012] = 8'h68;
        mem[16'h8013] = 8'h8D;
        mem[16'h8014] = 8'hF2;
        mem[16'h8015] = 8'h00;

        rst_n = 1'b0;
        fails = 0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        repeat (240) @(posedge clk);

        check_byte(16'h00F0, 8'h3C, "2A03 ADC ignores decimal mode");
        check_byte(16'h00F1, 8'h27, "2A03 SBC ignores decimal mode");
        if (mem[16'h00F2][3] !== 1'b1) begin
            fails++;
            $display("FAIL D flag: pushed P=%02h expected bit 3 set", mem[16'h00F2]);
        end

        // $finish need not stop this block at once (Verilator runs it to the
        // end), so the two outcomes must not both print.
        if (fails == 0) begin
            $display("[PASS] mos_6502_2a03_decimal_tb");
            $finish(0);
        end
        else begin
            $display("[FAIL] mos_6502_2a03_decimal_tb: %0d failures", fails);
            $finish(1);
        end
    end

endmodule

`default_nettype wire