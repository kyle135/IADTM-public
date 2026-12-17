// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module ps1_memory_tb;
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ram_sel;
    logic [20:0] ram_adr;
    logic [31:0] ram_wdat;
    logic [3:0]  ram_byte_en;
    logic        ram_we;
    logic        ram_re;
    logic [31:0] ram_rdat;
    logic        ram_ack;
    logic        bios_sel;
    logic [18:0] bios_adr;
    logic        bios_re;
    logic [31:0] bios_rdat;
    logic        bios_ack;
    int          failures;

    ps1_ram u_ram (
        .i_clk(clk), .i_rst_n(rst_n), .i_sel(ram_sel), .i_adr(ram_adr),
        .i_wdat(ram_wdat), .i_byte_en(ram_byte_en), .i_we(ram_we),
        .i_re(ram_re), .o_rdat(ram_rdat), .o_ack(ram_ack)
    );

    ps1_bios #(.BIOS_FILE("hvl/ps1_bios_test.hex")) u_bios (
        .i_clk(clk), .i_sel(bios_sel), .i_adr(bios_adr), .i_re(bios_re),
        .o_rdat(bios_rdat), .o_ack(bios_ack)
    );

    always #5 clk = ~clk;

    task automatic ram_write(input logic [20:0] adr, input logic [31:0] data,
                             input logic [3:0] byte_en);
        begin
            ram_sel = 1'b1;
            ram_adr = adr;
            ram_wdat = data;
            ram_byte_en = byte_en;
            ram_we = 1'b1;
            @(posedge clk);
            #1;
            if (!ram_ack) begin
                $error("RAM write was not acknowledged");
                failures++;
            end
            ram_sel = 1'b0;
            ram_we = 1'b0;
        end
    endtask

    task automatic ram_read(input logic [20:0] adr, input logic [31:0] expected);
        begin
            ram_sel = 1'b1;
            ram_adr = adr;
            ram_re = 1'b1;
            @(posedge clk);
            #1;
            if (!ram_ack || ram_rdat !== expected) begin
                $error("RAM read mismatch: expected %08h, got %08h", expected, ram_rdat);
                failures++;
            end
            ram_sel = 1'b0;
            ram_re = 1'b0;
        end
    endtask

    initial begin
        ram_sel = 1'b0; ram_adr = '0; ram_wdat = '0; ram_byte_en = '0;
        ram_we = 1'b0; ram_re = 1'b0; bios_sel = 1'b0; bios_adr = '0;
        bios_re = 1'b0; failures = 0;
        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        if (u_bios.r_rom[1] !== 32'h89AB_CDEF) begin
            $error("BIOS image preload mismatch: expected 89abcdef, got %08h", u_bios.r_rom[1]);
            failures++;
        end

        ram_write(21'h000004, 32'h1122_3344, 4'b1111);
        ram_write(21'h000004, 32'h0000_AA00, 4'b0010);
        ram_read(21'h000004, 32'h1122_AA44);

        bios_sel = 1'b1;
        bios_adr = 19'h00004;
        bios_re = 1'b1;
        @(posedge clk);
        #1;
        if (!bios_ack || bios_rdat !== 32'h89AB_CDEF) begin
            $error("BIOS read mismatch: expected 89abcdef, got %08h", bios_rdat);
            failures++;
        end
        bios_sel = 1'b0;
        bios_re = 1'b0;

        if (failures == 0)
            $display("PASS: PS1 RAM byte lanes and BIOS image read verified");
        else
            $display("FAIL: %0d memory mismatches", failures);
        $finish;
    end
endmodule
`default_nettype wire