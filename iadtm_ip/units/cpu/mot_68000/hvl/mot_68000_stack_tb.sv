`timescale 1ns/1ps
`default_nettype none
module mot_68000_stack_tb;
    logic        clk;
    logic        rst_n;
    logic        start;
    logic [1:0]  op;
    logic [31:0] sp_in;
    logic [31:0] return_pc;
    logic        stack_busy;
    logic        stack_done;
    logic        stack_error;
    logic [31:0] stack_sp;
    logic [31:0] stack_pc;
    logic [7:0]  stack_ccr;
    logic        bus_req;
    logic        bus_write;
    logic [23:0] bus_addr;
    logic [15:0] bus_wdata;
    logic        bus_busy;
    logic        bus_done;
    logic        bus_error;
    logic [15:0] bus_rdata;
    logic [15:0] memory_rdata;
    logic        as_n;
    logic        rd_wr_n;
    logic        uds_n;
    logic        lds_n;
    logic [23:1] adr;
    logic [15:0] driven_wdata;
    logic        dtack_n;
    logic        berr_n;
    logic [15:0] memory [0:3];

    assign dtack_n = !bus_busy;
    assign berr_n  = 1'b1;
    assign memory_rdata = (bus_addr == 24'h000100) ? memory[0] :
                          (bus_addr == 24'h000102) ? memory[1] :
                          (bus_addr == 24'h000104) ? memory[2] :
                          (bus_addr == 24'h000106) ? memory[3] : 16'h0000;

    mot_68000_stack_unit stack (
        .i_clk        ( clk        ),
        .i_rst_n      ( rst_n      ),
        .i_start      ( start      ),
        .i_op         ( op         ),
        .i_sp         ( sp_in      ),
        .i_return_pc  ( return_pc  ),
        .o_bus_req    ( bus_req    ),
        .o_bus_write  ( bus_write  ),
        .o_bus_addr   ( bus_addr   ),
        .o_bus_wdata  ( bus_wdata  ),
        .i_bus_busy   ( bus_busy   ),
        .i_bus_done   ( bus_done   ),
        .i_bus_error  ( bus_error  ),
        .i_bus_rdata  ( bus_rdata  ),
        .o_busy       ( stack_busy ),
        .o_done       ( stack_done ),
        .o_error      ( stack_error),
        .o_sp         ( stack_sp   ),
        .o_pc         ( stack_pc   ),
        .o_ccr        ( stack_ccr  )
    );

    mot_68000_bus_cycle_unit bus (
        .i_clk      ( clk         ),
        .i_rst_n    ( rst_n       ),
        .i_req      ( bus_req     ),
        .i_write    ( bus_write   ),
        .i_addr     ( bus_addr    ),
        .i_wdata    ( bus_wdata   ),
        .i_dtack_n  ( dtack_n     ),
        .i_berr_n   ( berr_n      ),
        .t_dat      ( memory_rdata),
        .o_busy     ( bus_busy    ),
        .o_done     ( bus_done    ),
        .o_error    ( bus_error   ),
        .o_rdata    ( bus_rdata   ),
        .o_as_n     ( as_n        ),
        .o_rd_wr_n  ( rd_wr_n     ),
        .o_uds_n    ( uds_n       ),
        .o_lds_n    ( lds_n       ),
        .o_adr      ( adr         ),
        .o_wdata    ( driven_wdata)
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
        start = 1'b0;
        op = 2'b00;
        sp_in = 32'h00000108;
        return_pc = 32'h12345678;
        memory[0] = 16'h1234;
        memory[1] = 16'h5678;
        memory[2] = 16'h9ABC;
        memory[3] = 16'hDEF0;
        tick;
        rst_n = 1'b1;

        start = 1'b1;
        tick;
        start = 1'b0;
        while (!bus_busy) tick;
        if (bus_addr !== 24'h000104 || bus_write !== 1'b1 || bus_wdata !== 16'h1234)
            $fatal(1, "BSR high-word transfer mismatch: addr=%h data=%h", bus_addr, bus_wdata);
        while (!stack_done) begin
            tick;
            if (bus_busy && bus_addr == 24'h000106 &&
                (bus_write !== 1'b1 || bus_wdata !== 16'h5678))
                $fatal(1, "BSR low-word transfer mismatch: addr=%h data=%h", bus_addr, bus_wdata);
        end
        if (stack_error || stack_sp !== 32'h00000104)
            $fatal(1, "BSR completion mismatch: error=%b SP=%h", stack_error, stack_sp);

        op = 2'b01;
        sp_in = 32'h00000100;
        start = 1'b1;
        tick;
        start = 1'b0;
        while (!stack_done) tick;
        if (stack_error || stack_pc !== 32'h12345678 || stack_sp !== 32'h00000104)
            $fatal(1, "RTS result mismatch: error=%b PC=%h SP=%h", stack_error, stack_pc, stack_sp);

        memory[0] = 16'h001F;
        memory[1] = 16'h9ABC;
        memory[2] = 16'hDEF0;
        op = 2'b10;
        sp_in = 32'h00000100;
        start = 1'b1;
        tick;
        start = 1'b0;
        while (!stack_done) tick;
        if (stack_error || stack_ccr !== 8'h1F || stack_pc !== 32'h9ABCDEF0 ||
            stack_sp !== 32'h00000106)
            $fatal(1, "RTR result mismatch: error=%b CCR=%h PC=%h SP=%h", stack_error, stack_ccr, stack_pc, stack_sp);

        $display("[mot_68000_stack_tb] PASS: BSR/JSR push, RTS pull, and RTR CCR/PC pull sequencing");
        $finish;
    end
endmodule : mot_68000_stack_tb
`default_nettype wire
