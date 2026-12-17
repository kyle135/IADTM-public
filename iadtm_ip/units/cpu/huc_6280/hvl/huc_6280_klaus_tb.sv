// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_klaus_tb;
    logic clk;
    logic rst_n;
    logic [7:0] memory [0:65535];
    wire [7:0] read_data;
    logic [7:0] write_data;
    logic [15:0] address;
    logic write_enable;
    logic sync;
    integer max_cycles;
    integer pass_pc;
    integer loop_hold;
    integer pass_hits;
    integer index;
    integer cycle_count;
    integer trace_index;
    logic [15:0] fetch_pc [0:15];
    logic [7:0] fetch_op [0:15];
    string rom_hex_path;
    string test_name;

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
    always @(posedge clk) if (write_enable) memory[mem_address] <= write_data;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        pass_hits = 0;
        cycle_count = 0;
        trace_index = 0;
        if (!$value$plusargs("ROM_HEX=%s", rom_hex_path)) $fatal(1, "ROM_HEX required");
        if (!$value$plusargs("PASS_PC=%h", pass_pc)) $fatal(1, "PASS_PC required");
        if (!$value$plusargs("CYCLES=%d", max_cycles)) max_cycles = 2000000;
        if (!$value$plusargs("LOOP_HOLD=%d", loop_hold)) loop_hold = 64;
        if (!$value$plusargs("TEST_NAME=%s", test_name)) test_name = "klaus";

        for (index = 0; index < 65536; index = index + 1)
            memory[index] = 8'hEA;
        $readmemh(rom_hex_path, memory);
        memory[16'hFFFE] = memory[16'hFFFC];
        memory[16'hFFFF] = memory[16'hFFFD];

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        repeat (max_cycles) begin
            @(posedge clk);
            cycle_count = cycle_count + 1;
            if (sync) begin
                fetch_pc[trace_index & 15] = address;
                fetch_op[trace_index & 15] = read_data;
                trace_index = trace_index + 1;
                if (address == pass_pc[15:0])
                    pass_hits = pass_hits + 1;
                else
                    pass_hits = 0;
                if (address >= 16'h3E00 && address < 16'hFFFA) begin
                    $display("[FAIL] first invalid fetch at %04h after %0d cycles", address, cycle_count);
                    for (index = 0; index < 16; index = index + 1)
                        $display("  fetch %04h: %02h", fetch_pc[(trace_index + index) & 15], fetch_op[(trace_index + index) & 15]);
                    $finish;
                end
            end
            if (pass_hits >= loop_hold) begin
                $display("[PASS] %s: fetch loop reached %04h", test_name, pass_pc[15:0]);
                $finish;
            end
        end

        $display("[FAIL] %s: timeout after %0d cycles, address=%04h A=%02h X=%02h Y=%02h P=%02h S=%02h stack=%02h%02h/%02h",
             test_name, cycle_count, address,
             dut.w_a, dut.w_x, dut.w_y, dut.w_p, dut.w_s,
             memory[16'h0100 + dut.w_s + 8'd3],
             memory[16'h0100 + dut.w_s + 8'd2],
             memory[16'h0100 + dut.w_s + 8'd1]);
        for (index = 0; index < 16; index = index + 1)
            $display("  fetch %04h: %02h", fetch_pc[(trace_index + index) & 15], fetch_op[(trace_index + index) & 15]);
        $finish;
    end
endmodule : huc_6280_klaus_tb
`default_nettype wire