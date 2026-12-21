//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        boot_rom_image_tb.sv
// Module:      boot_rom_image_tb
// Description: boot_rom_ahb built with SYNTHESIS, as the ASIC flow does (BUG-095): every word
//              of both ports must equal hdl/boot_rom.hex. Build with -DSYNTHESIS.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module boot_rom_image_tb;

    localparam int DEPTH = 16384;

    bit           clk = 1'b0, rst_n = 1'b0;
    logic [31:0]  addr_a = '0, addr_b = '0;
    wire  [31:0]  rdata_a, rdata_b;
    logic [31:0]  image [DEPTH];
    int           errors = 0, nonzero = 0;

    always #5 clk = ~clk;

    boot_rom_ahb #( .HEX_FILE ( "hdl/boot_rom.hex" ) ) u_dut (
        .clk ( clk ), .rst_n ( rst_n ),
        .HSEL ( 1'b1 ), .HWRITE ( 1'b0 ), .HTRANS ( 2'b10 ), .HSIZE ( 3'd2 ), .HADDR ( addr_a ),
        .HWDATA ( '0 ), .HRDATA ( rdata_a ), .HREADY (),
        .B_HSEL ( 1'b1 ), .B_HTRANS ( 2'b10 ), .B_HADDR ( addr_b ), .B_HRDATA ( rdata_b )
    );

    initial begin
`ifndef SYNTHESIS
        $fatal(1, "[boot_rom_image_tb] build with -DSYNTHESIS");
`endif
        for (int i = 0; i < DEPTH; i++) image[i] = '0;
        $readmemh("hdl/boot_rom.hex", image);
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        for (int i = 0; i < DEPTH; i++) begin
            addr_a = 32'h1FC0_0000 + 32'(4 * i);
            addr_b = 32'h1FC0_0000 + 32'(4 * (DEPTH - 1 - i));
            @(negedge clk);
            if (rdata_a !== image[i] || rdata_b !== image[DEPTH-1-i]) errors++;
            if (image[i] != 0) nonzero++;
        end
        $display("[boot_rom_image_tb] %0d words on each port, %0d not zero, %0d errors", DEPTH, nonzero, errors);
        if (errors != 0 || nonzero == 0) $fatal(1, "[boot_rom_image_tb] SIMULATION FAIL");
        $display("[boot_rom_image_tb] PASS");
        $finish;
    end

endmodule
`default_nettype wire
