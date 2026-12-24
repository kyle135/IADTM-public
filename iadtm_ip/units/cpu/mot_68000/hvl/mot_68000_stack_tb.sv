// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module mot_68000_stack_tb;
    logic        clk;
    logic        rst_n;
    logic        start;
    logic [2:0]  op;
    logic [31:0] sp_in;
    logic [31:0] return_pc;
    logic [15:0] exc_sr;
    logic [7:0]  exc_vector;
    logic [15:0] exc_status;
    logic [31:0] exc_access;
    logic [15:0] exc_ir;
    logic        bus_vpa;
    logic        read_program;
    logic [31:0] target_pc;
    logic        call_wait;
    logic        call_go;
    logic        call_abort;
    logic [ 1:0] bus_space;
    logic [ 1:0] r_last_space;
    logic [15:0] wlog [0:255];                    // Every word written, by word address
    logic        stack_busy;
    logic        stack_done;
    logic        stack_error;
    logic [31:0] stack_sp;
    logic [31:0] stack_pc;
    logic [7:0]  stack_ccr;
    logic [15:0] stack_sr;
    logic        bus_req;
    logic        bus_write;
    logic [23:0] bus_adr;
    logic [15:0] bus_wdat;
    logic        bus_busy;
    logic        bus_done;
    logic        bus_error;
    logic [15:0] bus_rdat;
    logic [15:0] memory_rdat;
    logic        as_n;
    logic        rd_wr_n;
    logic        uds_n;
    logic        lds_n;
    logic [23:1] adr;
    logic [15:0] driven_wdat;
    logic        dtack_n;
    logic        berr_n;
    logic [15:0] memory [0:3];
    logic [15:0] vector_table [0:1];              // Word addresses 8/9 (byte 16/18): vector 4

    assign dtack_n = !bus_busy;
    assign berr_n  = 1'b1;

    logic [23:0] r_last_adr;
    logic        r_last_write;
    logic [15:0] r_last_wdat;
    always_ff @(posedge clk) begin
        if (!as_n && !rd_wr_n) wlog[adr[8:1]] <= driven_wdat;
    end
    always_ff @(posedge clk) begin
        if (bus_req) begin
            r_last_adr  <= bus_adr;
            r_last_write <= bus_write;
            r_last_wdat <= bus_wdat;
            r_last_space <= bus_space;
        end
    end
    assign memory_rdat = (adr == 23'h000080) ? memory[0] :
                          (adr == 23'h000081) ? memory[1] :
                          (adr == 23'h000082) ? memory[2] :
                          (adr == 23'h000083) ? memory[3] :
                          (adr == 23'h000008) ? vector_table[0] :
                          (adr == 23'h000009) ? vector_table[1] : 16'h0000;

    mot_68000_stack_unit stack (
        .i_exc_ir_next(1'b0), .o_ret_now(), .o_ret_pc(), .o_ret_s(), .i_next_ir(16'd0),
        .i_clk        ( clk        ),
        .i_rst_n      ( rst_n      ),
        .i_ce       ( 1'b1          ),
        .i_start      ( start      ),
        .i_op         ( op         ),
        .i_sp         ( sp_in      ),
        .i_return_pc  ( return_pc  ),
        .i_target_pc  ( target_pc  ),
        .i_exc_sr     ( exc_sr     ),
        .i_exc_vector ( exc_vector ),
        .i_exc_status ( exc_status ),
        .i_exc_access ( exc_access ),
        .i_exc_ir     ( exc_ir     ),
        .i_int_level  ( 3'd0       ),
        .i_read_program ( read_program ),
        .i_call_wait  ( call_wait  ),
        .i_call_go    ( call_go    ),
        .i_call_abort ( call_abort ),
        .o_bus_space  ( bus_space  ),
        .o_bus_req    ( bus_req    ),
        .o_bus_wr  ( bus_write  ),
        .o_bus_adr   ( bus_adr   ),
        .o_bus_wdat  ( bus_wdat  ),
        .i_bus_busy   ( bus_busy   ),
        .i_bus_done   ( bus_done   ),
        .i_bus_err  ( bus_error  ),
        .i_bus_vpa    ( bus_vpa    ),
        .i_bus_rdat  ( bus_rdat  ),
        .o_busy       ( stack_busy ),
        .o_done       ( stack_done ),
        .o_err      ( stack_error),
        .o_sp         ( stack_sp   ),
        .o_pc         ( stack_pc   ),
        .o_ccr        ( stack_ccr  ),
        .o_sr         ( stack_sr   )
    );

    mot_68000_bus_cycle_unit bus (
        .i_clk      ( clk         ),
        .i_rst_n    ( rst_n       ),
        .i_ce       ( 1'b1          ),
        .i_req      ( bus_req     ),
        .i_wr       ( bus_write   ),
        .i_adr      ( bus_adr    ),
        .i_wdat     ( bus_wdat   ),
        .i_dtack_n  ( dtack_n     ),
        .i_berr_n   ( berr_n      ),
        .i_vpa_n    ( 1'b1 ),
        .i_fc       ( 3'b101 ),
        .i_byte     ( 1'b0 ),
        .i_hold     ( 1'b0 ),
        .i_halt_n   ( 1'b1 ),
        .t_dat      ( memory_rdat),
        .o_busy     ( bus_busy    ),
        .o_done     ( bus_done    ),
        .o_err      ( bus_error   ),
        .o_vpa      ( bus_vpa     ),
        .o_rdat     ( bus_rdat   ),
        .o_as_n     ( as_n        ),
        .o_rd_wr_n  ( rd_wr_n     ),
        .o_uds_n    ( uds_n       ),
        .o_lds_n    ( lds_n       ),
        .o_adr      ( adr         ),
        .o_wdat     ( driven_wdat)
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
        exc_sr = 16'h0000;
        exc_vector = 8'h00;
        exc_status = 16'h0000;
        exc_access = 32'h0000_0000;
        exc_ir     = 16'h0000;
        read_program = 1'b0;
        target_pc    = 32'h00000000;
        call_wait    = 1'b0;
        call_go      = 1'b0;
        call_abort   = 1'b0;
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
        if (r_last_adr !== 24'h000104 || r_last_write !== 1'b1 || r_last_wdat !== 16'h1234)
            $fatal(1, "BSR high-word transfer mismatch: adr=%h data=%h", r_last_adr, r_last_wdat);
        while (!stack_done) begin
            tick;
            if (r_last_adr == 24'h000106 &&
                (r_last_write !== 1'b1 || r_last_wdat !== 16'h5678))
                $fatal(1, "BSR low-word transfer mismatch: adr=%h data=%h", r_last_adr, r_last_wdat);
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
        // o_sr exposes the same pulled word in full (not just its low byte) -- this
        // is the exact mechanism RTE reuses (OP_RTR is shared by both at this level;
        // only the top level's choice of which output to read differs).
        if (stack_sr !== 16'h001F)
            $fatal(1, "RTR/RTE shared pull mismatch: full word=%h", stack_sr);

        // EXCEPTION: push the short-format frame (SR at SP-6, PC hi at SP-4, PC lo at
        // SP-2), then read the 2-word vector-table entry at i_exc_vector*4 and return
        // it via o_pc/o_sp -- the same mechanism Gate 8's ILLEGAL-instruction trap
        // (and every later trap type) reuses for exception entry.
        vector_table[0] = 16'h0000;
        vector_table[1] = 16'hA123;
        op = 2'b11;
        sp_in = 32'h00000108;
        return_pc = 32'h00001000;
        exc_sr = 16'hA710;
        exc_vector = 8'd4;
        start = 1'b1;
        tick;
        start = 1'b0;
        // The 68000 pushes PC lo first, then SR, then PC hi.
        while (!bus_busy) tick;
        if (r_last_adr !== 24'h000106 || r_last_write !== 1'b1 || r_last_wdat !== 16'h1000)
            $fatal(1, "EXCEPTION PC-lo-push mismatch: adr=%h data=%h", r_last_adr, r_last_wdat);
        while (r_last_adr === 24'h000106) tick;
        if (r_last_adr !== 24'h000102 || r_last_write !== 1'b1 || r_last_wdat !== 16'hA710)
            $fatal(1, "EXCEPTION SR-push mismatch: adr=%h data=%h", r_last_adr, r_last_wdat);
        while (r_last_adr === 24'h000102) tick;
        if (r_last_adr !== 24'h000104 || r_last_write !== 1'b1 || r_last_wdat !== 16'h0000)
            $fatal(1, "EXCEPTION PC-hi-push mismatch: adr=%h data=%h", r_last_adr, r_last_wdat);
        while (!stack_done) begin
            tick;
        end
        if (stack_error || stack_sp !== 32'h00000102 || stack_pc !== 32'h0000A123)
            $fatal(1, "EXCEPTION completion mismatch: error=%b SP=%h PC=%h",
                   stack_error, stack_sp, stack_pc);

        // EXCEPTION_LONG (group 0): the 14-byte frame, lowest address first --
        // status word, access address hi/lo, IR, SR, PC hi/lo -- then the vector.
        // Uses vector 4's table words again (the vector fetch is shared).
        op         = 3'b100;
        sp_in      = 32'h0000010E;
        return_pc  = 32'h00001234;
        exc_sr     = 16'h2704;
        exc_status = 16'h0016;             // R/W=1 (read), I/N=0, FC=110
        exc_access = 32'h00ABCDEF;
        exc_ir     = 16'h4ED0;
        exc_vector = 8'd4;
        start = 1'b1;
        tick;
        start = 1'b0;
        while (!stack_done) begin
            tick;
            if (stack_error) $fatal(1, "EXCEPTION_LONG ended in a bus error");
        end
        if (stack_sp !== 32'h00000100 || stack_pc !== 32'h0000A123)
            $fatal(1, "EXCEPTION_LONG completion mismatch: SP=%h PC=%h", stack_sp, stack_pc);
        if (wlog[8'h80] !== 16'h0016 || wlog[8'h81] !== 16'h00AB || wlog[8'h82] !== 16'hCDEF ||
            wlog[8'h83] !== 16'h4ED0 || wlog[8'h84] !== 16'h2704 || wlog[8'h85] !== 16'h0000 ||
            wlog[8'h86] !== 16'h1234)
            $fatal(1, "EXCEPTION_LONG frame mismatch: %h %h %h %h %h %h %h",
                   wlog[8'h80], wlog[8'h81], wlog[8'h82], wlog[8'h83], wlog[8'h84],
                   wlog[8'h85], wlog[8'h86]);

        // READ: one operand word at i_target_pc; SP and the continuation PC pass
        // through unchanged, the word comes back on o_sr. Data space by default,
        // program space for a PC-relative operand.
        memory[2]  = 16'h5A5A;             // byte address 0x104
        op         = 3'b111;
        sp_in      = 32'h00000200;
        return_pc  = 32'h00003456;
        target_pc  = 32'h00000104;
        for (int pass = 0; pass < 2; pass++) begin
            read_program = pass[0];
            start = 1'b1;
            tick;
            start = 1'b0;
            while (!stack_done) begin
                tick;
                if (stack_error) $fatal(1, "READ ended in a bus error");
            end
            if (r_last_adr !== 24'h000104 || r_last_write !== 1'b0 ||
                r_last_space !== (pass[0] ? 2'b01 : 2'b00))
                $fatal(1, "READ bus command mismatch: adr=%h wr=%b space=%b",
                       r_last_adr, r_last_write, r_last_space);
            if (stack_sr !== 16'h5A5A || stack_sp !== 32'h00000200 || stack_pc !== 32'h00003456)
                $fatal(1, "READ result mismatch: word=%h SP=%h PC=%h", stack_sr, stack_sp, stack_pc);
        end

        // JSR (i_call_wait): nothing is pushed until the destination's first word is read
        // (i_call_go); if that read ended in /BERR (i_call_abort) the CALL ends with nothing
        // pushed and SP as it was, so the bus error frame goes where the chip puts it.
        op        = 3'b000;
        sp_in     = 32'h00000108;
        return_pc = 32'h00002468;
        target_pc = 32'h00ABC000;
        for (int pass = 0; pass < 2; pass++) begin
            call_wait = 1'b1;
            start = 1'b1;
            tick;
            start = 1'b0;
            call_wait = 1'b0;
            for (int i = 0; i < 6; i++) begin
                if (bus_req || bus_busy) $fatal(1, "JSR pushed before its destination was read");
                if (!stack_busy)         $fatal(1, "JSR ended while waiting for its destination");
                tick;
            end
            if (pass == 0) call_abort = 1'b1; else call_go = 1'b1;
            tick;
            call_abort = 1'b0;
            call_go    = 1'b0;
            if (pass == 0) begin
                if (bus_req || bus_busy) $fatal(1, "JSR pushed after its destination's bus error");
                while (!stack_done) tick;
                if (stack_error || stack_sp !== 32'h00000108 || stack_pc !== 32'h00ABC000)
                    $fatal(1, "JSR abort mismatch: error=%b SP=%h PC=%h", stack_error, stack_sp, stack_pc);
            end else begin
                while (!stack_done) begin
                    tick;
                    if (r_last_adr == 24'h000104 && (r_last_write !== 1'b1 || r_last_wdat !== 16'h0000))
                        $fatal(1, "JSR high-word push mismatch: data=%h", r_last_wdat);
                    if (r_last_adr == 24'h000106 && (r_last_write !== 1'b1 || r_last_wdat !== 16'h2468))
                        $fatal(1, "JSR low-word push mismatch: data=%h", r_last_wdat);
                end
                if (stack_error || stack_sp !== 32'h00000104 || stack_pc !== 32'h00ABC000 ||
                    wlog[8'h82] !== 16'h0000 || wlog[8'h83] !== 16'h2468)
                    $fatal(1, "JSR completion mismatch: error=%b SP=%h PC=%h", stack_error, stack_sp, stack_pc);
            end
        end

        $display("[mot_68000_stack_tb] PASS: BSR/JSR push, JSR's wait for its destination and its abort, RTS pull, RTR CCR/PC pull, EXCEPTION and EXCEPTION_LONG entry sequencing, operand READ");
        $finish;
    end
endmodule : mot_68000_stack_tb
`default_nettype wire
