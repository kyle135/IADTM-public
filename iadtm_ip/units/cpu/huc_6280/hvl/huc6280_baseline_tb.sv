// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc6280_baseline_tb;
    logic clk;
    logic rst_n;
    logic [7:0] memory [0:65535];
    wire  [7:0] read_data;
    logic [7:0] write_data;
    logic [15:0] address;
    logic write_enable;
    logic sync;
    integer index;
    integer cycles;
    logic done;

    // The HuC6280's zero page ($2000) and stack ($2100) are kept at $0000 and $0100 of
    // this flat memory, so the 6502-style checks of $00xx / $01xx hold.
    wire [15:0] mem_address = (address[15:9] == 7'b0010000) ? {7'd0, address[8:0]} : address;
    assign read_data = memory[mem_address];

    huc_6280_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(1'b1), .i_data(read_data),
        .i_irq1_n(1'b1), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_tiq_n(1'b1),
        .o_addr(address), .o_data(write_data), .o_write(write_enable), .o_sync(sync)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (write_enable) begin
            memory[mem_address] <= write_data;
            if (address == 16'h00FF && write_data == 8'h42)
                done <= 1'b1;
        end
    end

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        done = 1'b0;
        cycles = 0;
        for (index = 0; index < 65536; index = index + 1)
            memory[index] = 8'hEA;

        memory[16'hFFFE] = 8'h00;
        memory[16'hFFFF] = 8'h80;
        memory[16'h8000] = 8'hA9; // LDA #$42
        memory[16'h8001] = 8'h42;
        memory[16'h8002] = 8'h8D; // STA $00FF
        memory[16'h8003] = 8'hFF;
        memory[16'h8004] = 8'h00;

        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        while (!done && cycles < 160) begin
            @(posedge clk);
            #1;
            cycles = cycles + 1;
        end

        if (!done)
            $fatal(1, "Gate-3 program timed out at address %04h", address);
        if (memory[16'h00FF] != 8'h42)
            $fatal(1, "Gate-3 store mismatch: %02h", memory[16'h00FF]);

        $display("[PASS] huc6280_baseline_tb");
        $finish;
    end
endmodule : huc6280_baseline_tb
`default_nettype wire