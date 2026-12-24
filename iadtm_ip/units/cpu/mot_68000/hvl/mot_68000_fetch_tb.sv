// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module mot_68000_fetch_tb;
    logic clk;
    logic rst_n;
    logic start;
    logic [31:0] pc;
    logic [1:0] ext_words;
    logic ext_words_valid;
    logic req;
    logic [23:0] fetch_adr;
    logic bus_busy;
    logic bus_done;
    logic bus_error;
    logic [15:0] bus_rdat;
    logic bus_as_n;
    logic bus_rd_wr_n;
    logic bus_uds_n;
    logic bus_lds_n;
    logic [23:1] bus_adr;
    logic [15:0] bus_wdat;
    logic dtack_n;
    logic berr_n;
    tri [15:0] dat;
    logic [15:0] memory [0:4];
    logic fetch_busy;
    logic fetch_valid;
    logic opcode_valid;
    logic fetch_error;
    logic [2:0] instruction_words;
    logic [31:0] next_pc;
    logic [15:0] opcode;
    logic [15:0] ext1;
    logic [15:0] ext2;
    logic [15:0] memory_data;

    assign dtack_n = bus_as_n;
    assign berr_n = 1'b1;
    assign memory_data = (bus_adr == 23'h000080) ? memory[0] :
                         (bus_adr == 23'h000081) ? memory[1] :
                         (bus_adr == 23'h000082) ? memory[2] :
                         (bus_adr == 23'h000083) ? memory[3] :
                         (bus_adr == 23'h000084) ? memory[4] : 16'h0000;
    assign dat = (!bus_as_n && bus_rd_wr_n) ? memory_data : 16'hzzzz;

    mot_68000_fetch_sequencer fetch (
        .i_late(2'd0), .o_late_wait(), .o_late_any(), .o_all(), .o_late_bad(),
        .i_clk        ( clk        ),
        .i_rst_n      ( rst_n      ),
        .i_ce       ( 1'b1          ),
        .i_start      ( start      ),
        .i_pc         ( pc         ),
        .i_ext_words  ( ext_words  ),
        .i_ext_words_valid ( ext_words_valid ),
        .o_bus_req    ( req        ),
        .o_bus_adr   ( fetch_adr   ),
        .i_bus_done   ( bus_done   ),
        .i_bus_err  ( bus_error  ),
        .i_bus_rdat  ( bus_rdat  ),
        .o_busy       ( fetch_busy ),
        .o_valid      ( fetch_valid),
        .o_opcode_valid ( opcode_valid ),
        .o_err      ( fetch_error),
        .o_instruction_words ( instruction_words ),
        .o_next_pc   ( next_pc    ),
        .o_opcode     ( opcode     ),
        .o_ext1       ( ext1       ),
        .o_ext2       ( ext2       )
    );

    mot_68000_bus_cycle_unit bus (
        .i_clk      ( clk         ),
        .i_rst_n    ( rst_n       ),
        .i_ce       ( 1'b1          ),
        .i_req      ( req         ),
        .i_wr       ( 1'b0        ),
        .i_adr      ( fetch_adr    ),
        .i_wdat     ( 16'h0000    ),
        .i_dtack_n  ( dtack_n     ),
        .i_berr_n   ( berr_n      ),
        .i_vpa_n    ( 1'b1 ),
        .i_fc       ( 3'b101 ),
        .i_byte     ( 1'b0 ),
        .i_hold     ( 1'b0 ),
        .i_halt_n   ( 1'b1 ),
        .t_dat      ( dat         ),
        .o_busy     ( bus_busy    ),
        .o_done     ( bus_done    ),
        .o_err      ( bus_error   ),
        .o_rdat     ( bus_rdat   ),
        .o_as_n     ( bus_as_n    ),
        .o_rd_wr_n  ( bus_rd_wr_n ),
        .o_uds_n    ( bus_uds_n   ),
        .o_lds_n    ( bus_lds_n   ),
        .o_adr      ( bus_adr     ),
        .o_wdat     ( bus_wdat   )
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    task automatic wait_fetch;
        while (!opcode_valid) tick;
        ext_words_valid = 1'b1;
        tick;
        ext_words_valid = 1'b0;
        while (fetch_busy) tick;
    endtask

    initial begin
        rst_n = 1'b0;
        start = 1'b0;
        pc = 32'h00000100;
        ext_words = 2'd2;
        memory[0] = 16'h4EB9;
        memory[1] = 16'h0000;
        memory[2] = 16'h0120;
        memory[3] = 16'h4E71;
        memory[4] = 16'h4E71;
        tick;
        rst_n = 1'b1;

        start = 1'b1;
        tick;
        start = 1'b0;
        ext_words_valid = 1'b0;
        wait_fetch;
        if (fetch_error || !fetch_valid || instruction_words !== 3'd3 || next_pc !== 32'h00000106 || opcode !== 16'h4EB9 ||
            ext1 !== 16'h0000 || ext2 !== 16'h0120)
            $fatal(1, "two-extension fetch mismatch: valid=%b opcode=%h ext1=%h ext2=%h",
                   fetch_valid, opcode, ext1, ext2);

        pc = 32'h00000106;
        ext_words = 2'd1;
        start = 1'b1;
        tick;
        start = 1'b0;
        wait_fetch;
        if (fetch_error || !fetch_valid || instruction_words !== 3'd2 || next_pc !== 32'h0000010A || opcode !== 16'h4E71 || ext1 !== 16'h4E71)
            $fatal(1, "one-extension fetch mismatch: valid=%b opcode=%h ext1=%h",
                   fetch_valid, opcode, ext1);

        pc = 32'h00000106;
        ext_words = 2'd0;
        start = 1'b1;
        tick;
        start = 1'b0;
        wait_fetch;
        if (fetch_error || !fetch_valid || instruction_words !== 3'd1 || next_pc !== 32'h00000108 || opcode !== 16'h4E71)
            $fatal(1, "opcode-only fetch mismatch: valid=%b opcode=%h", fetch_valid, opcode);

        $display("[mot_68000_fetch_tb] PASS: opcode, one-extension, and two-extension bus fetches");
        $finish;
    end
endmodule : mot_68000_fetch_tb
`default_nettype wire
