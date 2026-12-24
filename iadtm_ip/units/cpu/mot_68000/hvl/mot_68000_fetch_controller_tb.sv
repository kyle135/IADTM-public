// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module mot_68000_fetch_controller_tb;
    logic clk;
    logic rst_n;
    logic start;
    logic [31:0] pc;
    logic bus_req;
    logic [23:0] fetch_adr;
    logic bus_done;
    logic bus_error;
    logic [15:0] bus_rdat;
    logic bus_busy;
    logic bus_as_n;
    logic bus_rd_wr_n;
    logic bus_uds_n;
    logic bus_lds_n;
    logic [23:1] bus_adr;
    logic [15:0] bus_wdat;
    logic [15:0] memory_data;
    logic [15:0] memory_opcode;
    logic [15:0] memory_ext1;
    logic [15:0] memory_ext2;
    tri [15:0] dat;
    logic dtack_n;
    logic berr_n;
    logic busy;
    logic valid;
    logic opcode_valid;
    logic error;
    logic [15:0] opcode;
    logic [15:0] ext1;
    logic [15:0] ext2;
    logic [2:0] instruction_words;
    logic [31:0] next_pc;
    logic length_illegal;

    assign dtack_n = bus_as_n;
    assign berr_n = 1'b1;
    assign memory_data = (bus_adr == pc[23:1])       ? memory_opcode :
                         (bus_adr == pc[23:1] + 23'd1) ? memory_ext1 :
                         (bus_adr == pc[23:1] + 23'd2) ? memory_ext2 : 16'h0000;
    assign dat = (!bus_as_n && bus_rd_wr_n) ? memory_data : 16'hzzzz;

    mot_68000_fetch_controller dut (
        .i_sr_s(1'b1),
        .i_clk ( clk ),
        .i_rst_n ( rst_n ),
        .i_ce       ( 1'b1          ),
        .i_start ( start ),
        .i_start_arm ( 1'b1 ),          // Armed from the start: a prefix is delivered as soon as it is whole
        .i_arm ( 1'b0 ),
        .i_gate ( 1'b1 ),
        .i_pc ( pc ),
        .o_bus_req ( bus_req ),
        .o_bus_adr ( fetch_adr ),
        .i_bus_done ( bus_done ),
        .i_bus_err ( bus_error ),
        .i_bus_rdat ( bus_rdat ),
        .o_busy ( busy ),
        .o_valid ( valid ),
        .o_opcode_valid ( opcode_valid ),
        .o_err ( error ),
        .o_opcode ( opcode ),
        .o_ext1 ( ext1 ),
        .o_ext2 ( ext2 ),
        .o_instruction_words ( instruction_words ),
        .o_next_pc ( next_pc ),
        .o_length_illegal ( length_illegal )
    );

    mot_68000_bus_cycle_unit bus (
        .i_clk ( clk ),
        .i_rst_n ( rst_n ),
        .i_ce       ( 1'b1          ),
        .i_req ( bus_req ),
        .i_wr ( 1'b0 ),
        .i_adr ( fetch_adr ),
        .i_wdat ( 16'h0000 ),
        .i_dtack_n ( dtack_n ),
        .i_berr_n ( berr_n ),
        .i_vpa_n    ( 1'b1 ),
        .i_fc       ( 3'b101 ),
        .i_byte     ( 1'b0 ),
        .i_hold     ( 1'b0 ),
        .i_halt_n   ( 1'b1 ),
        .t_dat ( dat ),
        .o_busy ( bus_busy ),
        .o_done ( bus_done ),
        .o_err ( bus_error ),
        .o_rdat ( bus_rdat ),
        .o_as_n ( bus_as_n ),
        .o_rd_wr_n ( bus_rd_wr_n ),
        .o_uds_n ( bus_uds_n ),
        .o_lds_n ( bus_lds_n ),
        .o_adr ( bus_adr ),
        .o_wdat ( bus_wdat )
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
        pc = 32'h00000100;
        memory_opcode = 16'h4EB9; // JSR ($00000120).L
        memory_ext1 = 16'h0000;
        memory_ext2 = 16'h0120;
        tick;
        rst_n = 1'b1;

        start = 1'b1;
        tick;
        start = 1'b0;
        while (!opcode_valid) tick;
        if (!opcode_valid || length_illegal)
            $fatal(1, "opcode handoff mismatch: valid=%b illegal=%b", opcode_valid, length_illegal);
        while (!valid) tick;
        if (error || opcode !== 16'h4EB9 || ext1 !== 16'h0000 || ext2 !== 16'h0120 ||
            instruction_words !== 3'd3 || next_pc !== 32'h00000106)
            $fatal(1, "fetch-controller result mismatch: error=%b opcode=%h ext1=%h ext2=%h words=%d next=%h",
                   error, opcode, ext1, ext2, instruction_words, next_pc);

        memory_opcode = 16'h6006; // BRA +6
        pc = 32'h00000106;
        start = 1'b1;
        tick;
        start = 1'b0;
        while (!opcode_valid) tick;
        while (!valid) tick;
        if (error || opcode !== 16'h6006 || instruction_words !== 3'd1 ||
            next_pc !== 32'h00000108 || length_illegal)
            $fatal(1, "BRA fetch-controller result mismatch: opcode=%h words=%d next=%h illegal=%b",
                   opcode, instruction_words, next_pc, length_illegal);

        memory_opcode = 16'h51C8; // DBcc D0,+4
        memory_ext1 = 16'h0004;
        pc = 32'h00000108;
        start = 1'b1;
        tick;
        start = 1'b0;
        while (!opcode_valid) tick;
        while (!valid) tick;
        if (error || opcode !== 16'h51C8 || ext1 !== 16'h0004 ||
            instruction_words !== 3'd2 || next_pc !== 32'h0000010C || length_illegal)
            $fatal(1, "DBcc fetch-controller result mismatch: opcode=%h ext1=%h words=%d next=%h illegal=%b",
                   opcode, ext1, instruction_words, next_pc, length_illegal);

        memory_opcode = 16'h60FF; // BRA with a $FF byte: -1 on the 68000, one word (the
                                  // 68020 reads a 32-bit displacement after it)
        pc = 32'h0000010C;
        start = 1'b1;
        tick;
        start = 1'b0;
        while (!opcode_valid) tick;
        while (!valid) tick;
        if (error || opcode !== 16'h60FF || instruction_words !== 3'd1 ||
            next_pc !== 32'h0000010E || length_illegal)
            $fatal(1, "$FF-byte BRA fetch-controller result mismatch: opcode=%h words=%d next=%h illegal=%b",
                   opcode, instruction_words, next_pc, length_illegal);

        $display("[mot_68000_fetch_controller_tb] PASS: JSR, BRA, DBcc, and $FF-byte BRA fetches");
        $finish;
    end
endmodule : mot_68000_fetch_controller_tb
`default_nettype wire
