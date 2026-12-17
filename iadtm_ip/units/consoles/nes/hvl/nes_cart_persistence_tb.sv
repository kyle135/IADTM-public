// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_cart_persistence_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [15:0] cpu_adr = 16'h0000;
    logic cpu_wr = 1'b0;
    logic [7:0] cpu_wdat = 8'h00;
    wire [7:0] cpu_rdat;

`ifdef GATE_V_READBACK
    localparam bit READBACK = 1'b1;
`else
    localparam bit READBACK = 1'b0;
`endif

    nes_cart #(
        .HAS_BATTERY(READBACK),
        .PRG_RAM_INIT(READBACK),
        .PRG_RAM_INIT_FILE("gate_v_save.hex")
    ) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cpu_adr(cpu_adr),
        .i_cpu_wr(cpu_wr), .i_cpu_wdat(cpu_wdat), .i_ppu_a12(1'b0),
        .o_cpu_rdat(cpu_rdat)
    );

    always #5 clk = ~clk;

    task automatic write_ram(input logic [15:0] address, input logic [7:0] value);
        begin
            cpu_adr = address;
            cpu_wdat = value;
            cpu_wr = 1'b1;
            @(posedge clk);
            #1;
            cpu_wr = 1'b0;
        end
    endtask

    task automatic check_ram(input logic [15:0] address, input logic [7:0] expected);
        begin
            cpu_adr = address;
            #1;
            if (cpu_rdat !== expected)
                $fatal(1, "FAIL: persisted PRG RAM at %04h got=%02h exp=%02h", address, cpu_rdat, expected);
        end
    endtask

    initial begin
        repeat (2) @(posedge clk);
        rst_n = 1'b1;
        if (READBACK) begin
            check_ram(16'h6000, 8'hA5);
            check_ram(16'h6123, 8'h5A);
            check_ram(16'h7FFF, 8'hC3);
            $display("PASS: battery-backed PRG RAM survived simulator restart");
        end else begin
            write_ram(16'h6000, 8'hA5);
            write_ram(16'h6123, 8'h5A);
            write_ram(16'h7FFF, 8'hC3);
            $writememh("gate_v_save.hex", dut.r_prg_ram);
            $display("PASS: battery-backed PRG RAM save image written");
        end
        $finish;
    end
endmodule

`default_nettype wire
