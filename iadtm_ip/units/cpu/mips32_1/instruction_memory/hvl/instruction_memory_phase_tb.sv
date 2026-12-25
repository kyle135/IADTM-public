// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps

module instruction_memory_phase_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic stall = 1'b0;
    logic flush = 1'b0;
    logic [31:0] pc = 32'h0000_100c;
    logic [31:0] hrdata = 32'd0;
    logic hready = 1'b1;

    wire hsel;
    wire hwrite;
    wire [1:0] htrans;
    wire [2:0] hsize;
    wire [3:0] hprot;
    wire [31:0] haddr;
    wire [31:0] hwdata;
    wire instruction_valid;
    wire [31:0] instruction;
    wire pc_hold;

    always #5 clk = ~clk;

    instruction_memory dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .Stall(stall),
        .Flush(flush),
        .Invalidate(1'b0),
        .Redirect(1'b0),
        .Defer(1'b0),
        .program_counter_cacheable(1'b0), .program_counter_once(1'b0),
        .program_counter(pc), .program_counter_buffer(pc[4]),
        .HSEL(hsel),
        .HWRITE(hwrite),
        .HTRANS(htrans),
        .HSIZE(hsize),
        .HPROT(hprot),
        .HADDR(haddr),
        .HWDATA(hwdata),
        .HRDATA(hrdata),
        .HREADY(hready),
        .instructionValid(instruction_valid),
        .instruction(instruction),
        .pc_hold(pc_hold),
        .o_line_req(), .o_line_addr(), .o_line_cacheable(),
        .i_line_hit(1'b0), .i_line_data('0)
    );

    initial begin
        int waits;
        logic [31:0] expected_addr;

        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        for (int beat = 0; beat < 4; beat++) begin
            expected_addr = 32'h0000_1000 + (beat * 4);
            wait (hsel && htrans[1]);
            #1;
            if (haddr !== expected_addr)
                $fatal(1, "beat %0d address %08x expected %08x", beat, haddr, expected_addr);
            if (htrans !== (beat == 0 ? 2'b10 : 2'b11))
                $fatal(1, "beat %0d transfer type %b", beat, htrans);

            waits = (beat == 0) ? 3 : (beat & 1);
            repeat (waits) begin
                @(negedge clk);
                hready = 1'b0;
                @(posedge clk);
                #1;
                if (!hsel || !htrans[1] || haddr !== expected_addr)
                    $fatal(1, "beat %0d address phase changed before HREADY", beat);
            end

            @(negedge clk);
            hready = 1'b1;
            @(posedge clk);
            #1;
            if (htrans[1])
                $fatal(1, "beat %0d did not enter its data phase", beat);

            @(negedge clk);
            hrdata = 32'hA500_0000 | beat;
            @(posedge clk);
            #1;
        end

        wait (instruction_valid);
        if (instruction !== 32'hA500_0003)
            $fatal(1, "instruction %08x expected A5000003", instruction);

        $display("[instruction_memory_phase_tb] RESULT: PASS");
        $finish;
    end

    initial begin
        #1000;
        $fatal(1, "timeout waiting for refill completion");
    end
endmodule