`timescale 1ns/1ps
`default_nettype none
module mot_68000_fetch_controller_tb;
    logic clk;
    logic rst_n;
    logic start;
    logic [31:0] pc;
    logic [15:0] decoder_opcode;
    logic is_bra;
    logic is_bsr;
    logic is_bcc;
    logic is_dbcc;
    logic is_jmp;
    logic is_jsr;
    logic [1:0] ea_ext_words;
    logic branch_illegal;
    logic bus_req;
    logic [23:0] bus_addr;
    logic bus_done;
    logic bus_error;
    logic [15:0] bus_rdata;
    logic bus_busy;
    logic bus_as_n;
    logic bus_rd_wr_n;
    logic bus_uds_n;
    logic bus_lds_n;
    logic [23:1] bus_adr;
    logic [15:0] bus_wdata;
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
    assign memory_data = (bus_adr == 23'h000080) ? memory_opcode :
                         (bus_adr == 23'h000081) ? memory_ext1 :
                         (bus_adr == 23'h000082) ? memory_ext2 : 16'h0000;
    assign dat = (!bus_as_n && bus_rd_wr_n) ? memory_data : 16'hzzzz;

    mot_68000_fetch_controller dut (
        .i_clk ( clk ),
        .i_rst_n ( rst_n ),
        .i_start ( start ),
        .i_pc ( pc ),
        .i_decoder_opcode ( decoder_opcode ),
        .i_is_bra ( is_bra ),
        .i_is_bsr ( is_bsr ),
        .i_is_bcc ( is_bcc ),
        .i_is_dbcc ( is_dbcc ),
        .i_is_jmp ( is_jmp ),
        .i_is_jsr ( is_jsr ),
        .i_ea_ext_words ( ea_ext_words ),
        .i_branch_illegal ( branch_illegal ),
        .o_bus_req ( bus_req ),
        .o_bus_addr ( bus_addr ),
        .i_bus_done ( bus_done ),
        .i_bus_error ( bus_error ),
        .i_bus_rdata ( bus_rdata ),
        .o_busy ( busy ),
        .o_valid ( valid ),
        .o_opcode_valid ( opcode_valid ),
        .o_error ( error ),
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
        .i_req ( bus_req ),
        .i_write ( 1'b0 ),
        .i_addr ( bus_addr ),
        .i_wdata ( 16'h0000 ),
        .i_dtack_n ( dtack_n ),
        .i_berr_n ( berr_n ),
        .t_dat ( dat ),
        .o_busy ( bus_busy ),
        .o_done ( bus_done ),
        .o_error ( bus_error ),
        .o_rdata ( bus_rdata ),
        .o_as_n ( bus_as_n ),
        .o_rd_wr_n ( bus_rd_wr_n ),
        .o_uds_n ( bus_uds_n ),
        .o_lds_n ( bus_lds_n ),
        .o_adr ( bus_adr ),
        .o_wdata ( bus_wdata )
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
        decoder_opcode = 16'h4EB9;
        is_bra = 1'b0;
        is_bsr = 1'b0;
        is_bcc = 1'b0;
        is_dbcc = 1'b0;
        is_jmp = 1'b0;
        is_jsr = 1'b1;
        ea_ext_words = 2'd2;
        branch_illegal = 1'b0;
        memory_opcode = 16'h4EB9;
        memory_ext1 = 16'h0000;
        memory_ext2 = 16'h0120;
        tick;
        rst_n = 1'b1;

        start = 1'b1;
        tick;
        start = 1'b0;
        while (!opcode_valid) tick;
        if (opcode !== 16'h4EB9 || !opcode_valid || length_illegal)
            $fatal(1, "opcode handoff mismatch: opcode=%h valid=%b illegal=%b", opcode, opcode_valid, length_illegal);
        while (!valid) tick;
        if (error || ext1 !== 16'h0000 || ext2 !== 16'h0120 ||
            instruction_words !== 3'd3 || next_pc !== 32'h00000106)
            $fatal(1, "fetch-controller result mismatch: error=%b ext1=%h ext2=%h words=%d next=%h",
                   error, ext1, ext2, instruction_words, next_pc);

        memory_opcode = 16'h6006;
        decoder_opcode = 16'h6006;
        is_bra = 1'b1;
        is_jsr = 1'b0;
        ea_ext_words = 2'd0;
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

        memory_opcode = 16'h51C8;
        memory_ext1 = 16'h0004;
        decoder_opcode = 16'h51C8;
        is_bra = 1'b0;
        is_dbcc = 1'b1;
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

        memory_opcode = 16'h60FF;
        decoder_opcode = 16'h60FF;
        is_bra = 1'b1;
        is_dbcc = 1'b0;
        pc = 32'h0000010C;
        start = 1'b1;
        tick;
        start = 1'b0;
        while (!opcode_valid) tick;
        while (busy) tick;
        if (!length_illegal || valid)
            $fatal(1, "illegal branch was reported as valid: illegal=%b valid=%b",
                   length_illegal, valid);

        $display("[mot_68000_fetch_controller_tb] PASS: JSR, BRA, DBcc, and illegal-branch fetches");
        $finish;
    end
endmodule : mot_68000_fetch_controller_tb
`default_nettype wire
