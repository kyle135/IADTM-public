// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_functional_tb;
    logic clk;
    logic rst_n;
    logic irq1_n;
    logic [7:0] memory [0:65535];
    wire [7:0] read_data;
    logic [7:0] write_data;
    logic [15:0] address;
    logic write_enable;
    logic sync;
    logic hsm;
    logic high_speed_seen;
    integer index;
    integer pass_hits;

    // The HuC6280's zero page ($2000) and stack ($2100) are kept at $0000 and $0100 of
    // this flat memory, so the 6502-style checks of $00xx / $01xx hold.
    wire [15:0] mem_address = (address[15:9] == 7'b0010000) ? {7'd0, address[8:0]} : address;
    assign read_data = memory[mem_address];

    huc_6280_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(1'b1), .i_data(read_data),
        .i_irq1_n(irq1_n), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_tiq_n(1'b1),
        .o_addr(address), .o_data(write_data), .o_write(write_enable),
        .o_sync(sync), .o_hsm(hsm)
    );

    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (write_enable) begin
            memory[mem_address] <= write_data;
            if (address == 16'h0204)
                irq1_n <= 1'b1;
        end
        if (sync && address == 16'h8023)
            irq1_n <= 1'b0;
        if (hsm)
            high_speed_seen <= 1'b1;
    end

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        irq1_n = 1'b1;
        high_speed_seen = 1'b0;
        pass_hits = 0;
        for (index = 0; index < 65536; index = index + 1)
            memory[index] = 8'hEA;
        $readmemh("sw/huc6280_functional.hex", memory);

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (600) begin
            @(posedge clk);
            if (sync && address == 16'h8040)
                pass_hits = pass_hits + 1;
            else if (sync)
                pass_hits = 0;
            if (pass_hits == 8) begin
                if (!high_speed_seen || hsm || memory[16'h02FF] !== 8'hEA)
                    $fatal(1, "functional side-effect check failed");
                $display("[PASS] huc_6280_functional_tb");
                $finish;
                // $finish need not stop this block at once (Verilator runs on), so leave the loop.
                break;
            end
        end

        if (pass_hits != 8)
            $fatal(1, "functional ROM timeout: pc=%04h fail=%02h", address, memory[16'h02FF]);
    end
endmodule : huc_6280_functional_tb
`default_nettype wire