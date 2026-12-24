// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module mot_68000_bus_arbiter_tb;
    logic clk;
    logic rst_n;
    logic fetch_req;
    logic stack_req;
    logic stack_wr, stack_rmw;
    logic fetch_grant, fault_rd;
    logic [23:0] fault_adr;
    logic fetch_busy;
    logic fetch_done;
    logic fetch_error;
    logic [15:0] fetch_rdat;
    logic stack_busy;
    logic stack_done;
    logic stack_error;
    logic [15:0] stack_rdat;
    logic [23:0] fetch_adr;
    logic [23:0] stack_adr;
    logic [15:0] fetch_wdat;
    logic [15:0] stack_wdat;
    logic dtack_n;
    logic berr_n;
    logic respond;                          // Acknowledge the current cycle
    logic respond_err;                      // ...with /BERR instead of /DTACK
    logic [15:0] memory_data;
    logic [15:0] dat;
    logic as_n;
    logic rd_wr_n;
    logic uds_n;
    logic lds_n;
    logic [23:1] adr;
    logic [15:0] bus_wdat;

    assign memory_data = (adr == 23'h000082) ? 16'hAAAA : 16'hBBBB;
    assign dat = (!as_n && rd_wr_n) ? memory_data : 16'hzzzz;
    assign dtack_n = !(respond && !respond_err && !as_n);
    assign berr_n  = !(respond &&  respond_err && !as_n);

    mot_68000_bus_arbiter dut (
        .i_stack_ok(1'b1), .i_stack_drop(1'b0), .o_stack_ending(), .o_stack_grant(),
        .i_clk          ( clk         ),
        .i_rst_n        ( rst_n       ),
        .i_ce       ( 1'b1          ),
        .i_fetch_req    ( fetch_req   ),
        .i_fetch_wr     ( 1'b0        ),
        .i_fetch_adr    ( fetch_adr  ),
        .i_fetch_wdat   ( fetch_wdat ),
        .i_fetch_fc     ( 3'b110     ),
        .o_fetch_busy   ( fetch_busy  ),
        .o_fetch_done   ( fetch_done  ),
        .o_fetch_err    ( fetch_error ),
        .o_fetch_rdat   ( fetch_rdat ),
        .i_stack_req    ( stack_req   ),
        .i_stack_wr     ( stack_wr    ),
        .i_stack_rmw    ( stack_rmw   ),
        .i_stack_adr    ( stack_adr  ),
        .i_stack_wdat   ( stack_wdat ),
        .i_stack_fc     ( 3'b101     ),
        .o_stack_busy   ( stack_busy  ),
        .o_stack_done   ( stack_done  ),
        .o_stack_err    ( stack_error ),
        .o_stack_rdat   ( stack_rdat ),
        .i_dtack_n      ( dtack_n     ),
        .i_berr_n       ( berr_n      ),
        .i_vpa_n        ( 1'b1        ),
        .i_halt_n       ( 1'b1        ),
        .i_hold         ( 1'b0        ),
        .i_stack_byte   ( stack_rmw || stack_wr ),
        .t_dat          ( dat         ),
        .o_as_n         ( as_n        ),
        .o_rd_wr_n      ( rd_wr_n     ),
        .o_uds_n        ( uds_n       ),
        .o_lds_n        ( lds_n       ),
        .o_adr          ( adr         ),
        .o_wdat         ( bus_wdat   ),
        .o_fetch_grant  ( fetch_grant ),
        .o_fault_rd     ( fault_rd    ),
        .o_fault_adr    ( fault_adr   )
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    task automatic wait_as;
        int timeout;
        timeout = 0;
        while (as_n) begin
            tick;
            if (++timeout > 40) $fatal(1, "no bus cycle started");
        end
    endtask

    initial begin
        rst_n = 1'b0;
        fetch_req = 1'b0;
        stack_req = 1'b0; stack_wr = 1'b0; stack_rmw = 1'b0;
        respond = 1'b0;
        respond_err = 1'b0;
        fetch_adr = 24'h000100;
        stack_adr = 24'h000104;
        fetch_wdat = 16'h0000;
        stack_wdat = 16'h0000;
        tick;
        rst_n = 1'b1;

        // Simultaneous requests: the stack wins, and holds the bus through wait states
        // (no acknowledge yet) without either client seeing a completion.
        fetch_req = 1'b1;
        stack_req = 1'b1;
        tick;
        fetch_req = 1'b0;
        stack_req = 1'b0;
        if (!stack_busy || fetch_busy)
            $fatal(1, "stack priority mismatch: stack_busy=%b fetch_busy=%b", stack_busy, fetch_busy);
        wait_as;
        if (adr !== 23'h000082)
            $fatal(1, "stack cycle address mismatch: adr=%h", adr);
        repeat (8) tick;
        if (!stack_busy || fetch_busy || as_n || adr !== 23'h000082 || stack_done || fetch_done)
            $fatal(1, "bus ownership was not held while waiting for DTACK");
        respond = 1'b1;
        while (!stack_done) begin
            tick;
            if (fetch_done) $fatal(1, "stack completion routed to fetch");
        end
        respond = 1'b0;
        if (stack_error || stack_rdat !== 16'hAAAA)
            $fatal(1, "stack completion routing mismatch");

        fetch_req = 1'b1;
        tick;
        fetch_req = 1'b0;
        if (!fetch_busy || stack_busy)
            $fatal(1, "fetch ownership mismatch: stack_busy=%b fetch_busy=%b", stack_busy, fetch_busy);
        wait_as;
        if (adr !== 23'h000080)
            $fatal(1, "fetch cycle address mismatch: adr=%h", adr);
        respond = 1'b1;
        while (!fetch_done) begin
            tick;
            if (stack_done) $fatal(1, "fetch completion routed to stack");
        end
        respond = 1'b0;
        if (fetch_error || fetch_rdat !== 16'hBBBB)
            $fatal(1, "fetch completion routing mismatch");

        stack_req = 1'b1;
        stack_adr = 24'h000106;
        tick;
        stack_req = 1'b0;
        if (!stack_busy || fetch_busy)
            $fatal(1, "stack error-cycle ownership mismatch");
        respond = 1'b1;
        respond_err = 1'b1;
        while (!stack_error) begin
            tick;
            if (fetch_error || fetch_done) $fatal(1, "bus error routed to fetch");
        end
        respond = 1'b0;
        // done fires on ANY completion (success or /BERR), matching
        // mot_68000_bus_cycle_unit's own convention -- err is a qualifier on
        // done, not mutually exclusive with it (a client's `if (i_bus_done)
        // begin if (i_bus_err) ... end` structure needs done to fire here).
        // Only the wrong-client routing (fetch_done/fetch_error) is a bug.
        if (fetch_error || fetch_done || !stack_done)
            $fatal(1, "bus-error completion was routed to the wrong client");

        // TAS: a fetch waiting since before its read is granted only after its write, also when
        // the write comes late; /BERR on the write is recorded as a write to that address.
        for (int k = 0; k < 2; k++) begin
            respond_err = 1'b0; respond = 1'b1;
            repeat (4) tick;
            stack_adr = 24'h000106; stack_req = 1'b1; stack_rmw = 1'b1;
            tick;
            stack_req = 1'b0; stack_rmw = 1'b0;
            fetch_req = 1'b1;                                   // held until granted
            while (!stack_done) begin
                #0 if (fetch_grant) $fatal(1, "TAS: a fetch was granted during its read");
                if (as_n && dut.u_bus_cycle.r_lock) $fatal(1, "TAS: /AS negated");
                tick;
            end
            repeat (k * 4) begin
                if (fetch_grant || as_n) $fatal(1, "TAS: fetch granted %b, /AS %b before its write", fetch_grant, as_n);
                tick;
            end
            respond_err = (k == 1);
            stack_req = 1'b1; stack_wr = 1'b1;
            tick;
            stack_req = 1'b0; stack_wr = 1'b0;
            while (rd_wr_n) begin
                if (as_n || fetch_grant) $fatal(1, "TAS: fetch granted %b, /AS %b between its halves", fetch_grant, as_n);
                tick;
            end
            while (!fetch_grant) begin
                if (as_n && !dut.o_stack_done && !stack_busy) $fatal(1, "TAS: the waiting fetch was not granted");
                tick;
            end
            tick;
            fetch_req = 1'b0;
            if (k == 1 && (fault_rd || fault_adr !== 24'h000106))
                $fatal(1, "TAS: write fault recorded as rd %b adr %h", fault_rd, fault_adr);
            respond_err = 1'b0;
            while (!fetch_done) tick;
        end

        $display("[mot_68000_bus_arbiter_tb] PASS: TAS kept whole, stack priority and owner-specific completion routing");
        $finish;
    end
endmodule : mot_68000_bus_arbiter_tb
`default_nettype wire
