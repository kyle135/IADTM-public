// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_regression_tb;
    logic clk;
    logic rst_n;
    logic [7:0] memory [0:65535];
    wire [7:0] read_data;
    logic [7:0] write_data;
    logic [15:0] address;
    logic write_enable;
    integer max_cycles;
    integer check_addr;
    integer check_val;
    integer index;
    string rom_hex_path;
    string test_name;

    // The HuC6280's zero page ($2000) and stack ($2100) are kept at $0000 and $0100 of
    // this flat memory, so the 6502-style checks of $00xx / $01xx hold.
    wire [15:0] mem_address = (address[15:9] == 7'b0010000) ? {7'd0, address[8:0]} : address;
    assign read_data = memory[mem_address];

    huc_6280_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(1'b1), .i_data(read_data),
        .i_irq1_n(1'b1), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_tiq_n(1'b1),
        .o_addr(address), .o_data(write_data), .o_write(write_enable), .o_sync()
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (write_enable)
            memory[mem_address] <= write_data;
    end

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        if (!$value$plusargs("ROM_HEX=%s", rom_hex_path)) $fatal(1, "ROM_HEX required");
        if (!$value$plusargs("CHECK_ADDR=%h", check_addr)) $fatal(1, "CHECK_ADDR required");
        if (!$value$plusargs("CHECK_VAL=%h", check_val)) $fatal(1, "CHECK_VAL required");
        if (!$value$plusargs("CYCLES=%d", max_cycles)) max_cycles = 300;
        if (!$value$plusargs("TEST_NAME=%s", test_name)) test_name = "unnamed";

        for (index = 0; index < 65536; index = index + 1)
            memory[index] = 8'hEA;
        $readmemh(rom_hex_path, memory);

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (max_cycles) @(posedge clk);
        #1;

        if (memory[check_addr] === check_val[7:0])
            $display("[PASS] %s: mem[%04h]=%02h", test_name, check_addr, memory[check_addr]);
        else
            $display("[FAIL] %s: mem[%04h]=%02h expected=%02h", test_name, check_addr, memory[check_addr], check_val[7:0]);
        $finish;
    end
endmodule : huc_6280_regression_tb
`default_nettype wire