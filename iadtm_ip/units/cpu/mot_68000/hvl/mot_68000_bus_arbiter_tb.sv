`timescale 1ns/1ps
`default_nettype none
module mot_68000_bus_arbiter_tb;
    logic clk;
    logic rst_n;
    logic fetch_req;
    logic stack_req;
    logic fetch_busy;
    logic fetch_done;
    logic fetch_error;
    logic [15:0] fetch_rdata;
    logic stack_busy;
    logic stack_done;
    logic stack_error;
    logic [15:0] stack_rdata;
    logic [23:0] fetch_addr;
    logic [23:0] stack_addr;
    logic [15:0] fetch_wdata;
    logic [15:0] stack_wdata;
    logic dtack_n;
    logic berr_n;
    logic [15:0] memory_data;
    logic [15:0] dat;
    logic as_n;
    logic rd_wr_n;
    logic uds_n;
    logic lds_n;
    logic [23:1] adr;
    logic [15:0] bus_wdata;

    assign memory_data = (adr == 23'h000052) ? 16'hAAAA : 16'hBBBB;
    assign dat = (!as_n && rd_wr_n) ? memory_data : 16'hzzzz;

    mot_68000_bus_arbiter dut (
        .i_clk          ( clk         ),
        .i_rst_n        ( rst_n       ),
        .i_fetch_req    ( fetch_req   ),
        .i_fetch_write  ( 1'b0        ),
        .i_fetch_addr   ( fetch_addr  ),
        .i_fetch_wdata  ( fetch_wdata ),
        .o_fetch_busy   ( fetch_busy  ),
        .o_fetch_done   ( fetch_done  ),
        .o_fetch_error  ( fetch_error ),
        .o_fetch_rdata  ( fetch_rdata ),
        .i_stack_req    ( stack_req   ),
        .i_stack_write  ( 1'b0        ),
        .i_stack_addr   ( stack_addr  ),
        .i_stack_wdata  ( stack_wdata ),
        .o_stack_busy   ( stack_busy  ),
        .o_stack_done   ( stack_done  ),
        .o_stack_error  ( stack_error ),
        .o_stack_rdata  ( stack_rdata ),
        .i_dtack_n      ( dtack_n     ),
        .i_berr_n       ( berr_n      ),
        .t_dat          ( dat         ),
        .o_as_n         ( as_n        ),
        .o_rd_wr_n      ( rd_wr_n     ),
        .o_uds_n        ( uds_n       ),
        .o_lds_n        ( lds_n       ),
        .o_adr          ( adr         ),
        .o_wdata        ( bus_wdata   )
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    initial begin
        rst_n = 1'b0;
        fetch_req = 1'b0;
        stack_req = 1'b0;
        dtack_n = 1'b1;
        fetch_addr = 24'h000100;
        stack_addr = 24'h000104;
        fetch_wdata = 16'h0000;
        stack_wdata = 16'h0000;
        tick;
        rst_n = 1'b1;

        fetch_req = 1'b1;
        stack_req = 1'b1;
        tick;
        fetch_req = 1'b0;
        stack_req = 1'b0;
        if (!stack_busy || fetch_busy || adr !== 23'h000052)
            $fatal(1, "stack priority mismatch: stack_busy=%b fetch_busy=%b adr=%h", stack_busy, fetch_busy, adr);
        tick;
        tick;
        if (!stack_busy || fetch_busy || adr !== 23'h000052 || stack_done || fetch_done)
            $fatal(1, "bus ownership was not held while waiting for DTACK");
        dtack_n = 1'b0;
        tick;
        dtack_n = 1'b1;
        while (!stack_done) tick;
        if (fetch_done || stack_error || stack_rdata !== 16'hAAAA)
            $fatal(1, "stack completion routing mismatch");

        fetch_req = 1'b1;
        tick;
        fetch_req = 1'b0;
        if (!fetch_busy || stack_busy || adr !== 23'h000080)
            $fatal(1, "fetch ownership mismatch: stack_busy=%b fetch_busy=%b adr=%h", stack_busy, fetch_busy, adr);
        dtack_n = 1'b0;
        tick;
        dtack_n = 1'b1;
        while (!fetch_done) tick;
        if (stack_done || fetch_error || fetch_rdata !== 16'hBBBB)
            $fatal(1, "fetch completion routing mismatch");

        stack_req = 1'b1;
        stack_addr = 24'h000106;
        tick;
        stack_req = 1'b0;
        if (!stack_busy || fetch_busy)
            $fatal(1, "stack error-cycle ownership mismatch");
        berr_n = 1'b0;
        tick;
        berr_n = 1'b1;
        while (!stack_error) tick;
        if (fetch_error || stack_done || fetch_done)
            $fatal(1, "bus-error completion was routed to the wrong client");

        $display("[mot_68000_bus_arbiter_tb] PASS: stack priority and owner-specific completion routing");
        $finish;
    end
endmodule : mot_68000_bus_arbiter_tb
`default_nettype wire
