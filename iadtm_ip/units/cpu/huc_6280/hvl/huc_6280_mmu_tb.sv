// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_mmu_tb;
    logic clk;
    logic rst_n;
    logic [15:0] logical_addr;
    logic mpr_write;
    logic [7:0] mpr_mask;
    logic [7:0] mpr_wdata;
    logic [7:0] mpr_rdata;
    logic [20:0] physical_addr;
    logic cer_n;
    logic ce7_n;
    logic cek_n;
    integer page_index;
    integer bank_index;

    huc_6280_mmu dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_logical_addr(logical_addr),
        .i_mpr_write(mpr_write), .i_mpr_mask(mpr_mask), .i_mpr_wdata(mpr_wdata),
        .o_mpr_rdata(mpr_rdata), .o_physical_addr(physical_addr),
        .o_cer_n(cer_n), .o_ce7_n(ce7_n), .o_cek_n(cek_n)
    );

    always #5 clk = ~clk;

    task automatic write_mpr(input [7:0] mask, input [7:0] value);
        begin
            @(negedge clk);
            mpr_mask = mask;
            mpr_wdata = value;
            mpr_write = 1'b1;
            @(posedge clk);
            @(negedge clk);
            mpr_write = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        logical_addr = 16'h0000;
        mpr_write = 1'b0;
        mpr_mask = 8'h00;
        mpr_wdata = 8'h00;
        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        for (page_index = 0; page_index < 8; page_index = page_index + 1) begin
            for (bank_index = 0; bank_index < 256; bank_index = bank_index + 1) begin
                write_mpr(8'h01 << page_index, bank_index[7:0]);
                logical_addr = (page_index << 13) | 16'h0123;
                #1;
                if (physical_addr !== {bank_index[7:0], 13'h0123})
                    $fatal(1, "page %0d bank %02h translation failed",
                           page_index, bank_index);
            end
        end

        write_mpr(8'b00100100, 8'hA5);
        mpr_mask = 8'b00100100;
        #1;
        if (mpr_rdata !== 8'hA5)
            $fatal(1, "multi-register TAM or TMA priority failed");

        write_mpr(8'h01, 8'hF8);
        logical_addr = 16'h0000;
        #1;
        if (cer_n || !ce7_n || !cek_n)
            $fatal(1, "work-RAM decode failed");

        write_mpr(8'h01, 8'hFF);
        logical_addr = 16'h03FF;
        #1;
        if (ce7_n || !cek_n)
            $fatal(1, "VDC decode failed");
        logical_addr = 16'h0400;
        #1;
        if (!ce7_n || cek_n)
            $fatal(1, "VCE decode failed");
        logical_addr = 16'h0800;
        #1;
        if (!ce7_n || !cek_n)
            $fatal(1, "VDC/VCE decode boundary failed");

        $display("[PASS] huc_6280_mmu_tb");
        $finish;
    end
endmodule : huc_6280_mmu_tb
`default_nettype wire