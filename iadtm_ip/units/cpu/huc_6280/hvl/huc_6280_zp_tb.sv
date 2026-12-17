// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// The HuC6280's zero page and stack pages, and the 65C02 (zp) indirect instructions, on a
// flat 64 KB memory (no mirroring):
//  - STA zp writes logical $20xx (not $00xx); PHA and JSR push to $21xx
//  - LDA, ORA, AND, EOR, ADC, SBC, CMP and STA through a (zp) pointer at $2020/$2021,
//    each two bytes long (the program continues in step after each)
module huc_6280_zp_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    logic [7:0] memory [0:65535];
    wire  [7:0] read_data;
    wire  [7:0] write_data;
    wire  [15:0] address;
    wire  write_enable;
    int pass_count = 0, fail_count = 0;
    logic [15:0] pc = 16'h8000;

    assign read_data = memory[address];
    huc_6280_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(1'b1), .i_data(read_data),
        .i_irq1_n(1'b1), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_tiq_n(1'b1),
        .o_addr(address), .o_data(write_data), .o_write(write_enable), .o_sync());
    always #5 clk = ~clk;
    always @(posedge clk) if (write_enable) memory[address] <= write_data;

    task automatic emit(input logic [7:0] b); memory[pc] = b; pc++; endtask
    task automatic check(input string what, input logic [7:0] got, input logic [7:0] exp);
        if (got === exp) pass_count++;
        else begin fail_count++; $display("FAIL: %s: %02h, expected %02h", what, got, exp); end
    endtask

    initial begin
        logic [15:0] ret;
        for (int i = 0; i < 65536; i++) memory[i] = 8'hEA;
        memory[16'hFFFE] = 8'h00; memory[16'hFFFF] = 8'h80;
        memory[16'h3000] = 8'h0F;
        emit(8'hA9); emit(8'h11); emit(8'h85); emit(8'h10);              // LDA #$11; STA $10
        emit(8'hA2); emit(8'hFF); emit(8'h9A);                           // LDX #$FF; TXS
        emit(8'hA9); emit(8'h5A); emit(8'h48);                           // LDA #$5A; PHA
        emit(8'h20); emit(8'h00); emit(8'h90);                           // JSR $9000
        ret = pc - 16'd1;
        emit(8'hA9); emit(8'h00); emit(8'h85); emit(8'h20);              // pointer $2020/1 = $3000
        emit(8'hA9); emit(8'h30); emit(8'h85); emit(8'h21);
        emit(8'hB2); emit(8'h20); emit(8'h8D); emit(8'h00); emit(8'h40);              // LDA ($20)
        emit(8'hA9); emit(8'hF0); emit(8'h12); emit(8'h20); emit(8'h8D); emit(8'h01); emit(8'h40); // ORA
        emit(8'hA9); emit(8'h3C); emit(8'h32); emit(8'h20); emit(8'h8D); emit(8'h02); emit(8'h40); // AND
        emit(8'hA9); emit(8'hFF); emit(8'h52); emit(8'h20); emit(8'h8D); emit(8'h03); emit(8'h40); // EOR
        emit(8'h18); emit(8'hA9); emit(8'h01); emit(8'h72); emit(8'h20); emit(8'h8D); emit(8'h04); emit(8'h40); // ADC
        emit(8'h38); emit(8'hA9); emit(8'h20); emit(8'hF2); emit(8'h20); emit(8'h8D); emit(8'h05); emit(8'h40); // SBC
        emit(8'hA9); emit(8'h0F); emit(8'hD2); emit(8'h20);             // CMP ($20): equal
        emit(8'h08); emit(8'h68); emit(8'h8D); emit(8'h06); emit(8'h40); // PHP; PLA; STA $4006
        emit(8'hA9); emit(8'h77); emit(8'h92); emit(8'h20);             // STA ($20)
        emit(8'hA9); emit(8'hA5); emit(8'h8D); emit(8'h07); emit(8'h40); // marker: reached the end
        emit(8'h80); emit(8'hFE);                                        // BRA *
        memory[16'h9000] = 8'h60;                                        // RTS
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (600) @(posedge clk);
        check("STA $10 wrote $2010", memory[16'h2010], 8'h11);
        check("STA $10 left $0010 alone", memory[16'h0010], 8'hEA);
        check("PHA pushed to $21FF", memory[16'h21FF], 8'h5A);
        check("PHA left $01FF alone", memory[16'h01FF], 8'hEA);
        check("PHP (after RTS) pushed P to $21FE, where JSR had its high byte", memory[16'h21FE] & 8'h03, 8'h03);
        check("JSR pushed the return low byte to $21FD", memory[16'h21FD], ret[7:0]);
        check("LDA (zp)", memory[16'h4000], 8'h0F);
        check("ORA (zp)", memory[16'h4001], 8'hFF);
        check("AND (zp)", memory[16'h4002], 8'h0C);
        check("EOR (zp)", memory[16'h4003], 8'hF0);
        check("ADC (zp)", memory[16'h4004], 8'h10);
        check("SBC (zp)", memory[16'h4005], 8'h11);
        check("CMP (zp): Z and C", memory[16'h4006] & 8'h03, 8'h03);
        check("STA (zp)", memory[16'h3000], 8'h77);
        check("program reached its end in step", memory[16'h4007], 8'hA5);
        $display("huc_6280_zp_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "huc_6280_zp_tb failed");
        $display("[PASS] huc_6280_zp_tb");
        $finish;
    end
endmodule
`default_nettype wire
