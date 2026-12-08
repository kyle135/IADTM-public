//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name: ahb_arbiter_contention_tb
// Description: Self-checking contention bench for ahb_arbiter (N = 3).
//
//              Three AHB-Lite masters run at once. Each is pipelined: it
//              presents its next address during its current data phase, and
//              holds address, control and HWDATA while its HREADY is low. Each
//              owns a 16-word region and runs OPS random writes and
//              read-backs, with random idle cycles between transfers. The
//              slave is a word memory that inserts 0 to 3 wait states per
//              transfer (pseudo-random).
//
//              Checks:
//                - every read returns the value that master last wrote to
//                  that word (catches HWDATA or HRDATA routed to the wrong
//                  master, and early HREADY);
//                - at the end, every word holds its master's last write;
//                - every master finishes all its transfers (no lock-up);
//                - the slave never sees SEQ unless the previous transfer was
//                  from the same master (the arbiter downgrades it).
//              Four phases: wait states 0..3 with idles; no wait states, no
//              idles (pure back-to-back); heavy waits; and one master alone.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ahb_arbiter_contention_tb;

    localparam int N    = 3;
    localparam int A    = 32;
    localparam int D    = 32;
    localparam int OPS  = 400;
    localparam int WORDS = 16;

    logic             clk = 1'b0;
    logic             rst_n = 1'b0;
    always #5 clk = ~clk;

    // Master-side buses
    logic [N-1:0]     m_hsel;
    logic [N-1:0]     m_hwrite;
    logic [N*2-1:0]   m_htrans;
    logic [N*3-1:0]   m_hsize;
    logic [N*4-1:0]   m_hprot;
    logic [N*A-1:0]   m_haddr;
    logic [N*D-1:0]   m_hwdata;
    wire  [N*D-1:0]   m_hrdata;
    wire  [N-1:0]     m_hready;

    // Slave-side bus
    wire              s_hsel;
    wire              s_hwrite;
    wire  [1:0]       s_htrans;
    wire  [2:0]       s_hsize;
    wire  [3:0]       s_hprot;
    wire  [A-1:0]     s_haddr;
    wire  [D-1:0]     s_hwdata;
    logic [D-1:0]     s_hrdata;
    logic             s_hready;

    ahb_arbiter #(.N(N), .A(A), .D(D)) dut (
        .i_clk      ( clk      ), .i_rst_n    ( rst_n    ),
        .i_m_HSEL   ( m_hsel   ), .i_m_HWRITE ( m_hwrite ),
        .i_m_HTRANS ( m_htrans ), .i_m_HSIZE  ( m_hsize  ),
        .i_m_HPROT  ( m_hprot  ), .i_m_HADDR  ( m_haddr  ),
        .i_m_HWDATA ( m_hwdata ), .o_m_HRDATA ( m_hrdata ),
        .o_m_HREADY ( m_hready ),
        .o_s_HSEL   ( s_hsel   ), .o_s_HWRITE ( s_hwrite ),
        .o_s_HTRANS ( s_htrans ), .o_s_HSIZE  ( s_hsize  ),
        .o_s_HPROT  ( s_hprot  ), .o_s_HADDR  ( s_haddr  ),
        .o_s_HWDATA ( s_hwdata ), .i_s_HRDATA ( s_hrdata ),
        .i_s_HREADY ( s_hready ));

    //-------------------------------------------------------------------------
    // Test control
    //-------------------------------------------------------------------------
    int  wait_max;                              // slave wait states, 0..wait_max
    int  idle_pct;                              // master idle probability, percent
    bit  active [N];                            // master takes part in this phase
    int  errors = 0;
    int  checks = 0;
    int  seq_violations = 0;

    //-------------------------------------------------------------------------
    // Operation lists (built per phase): write or read-back with expected value
    //-------------------------------------------------------------------------
    bit          op_write [N][OPS];
    logic [A-1:0] op_addr [N][OPS];
    logic [D-1:0] op_data [N][OPS];             // write data, or expected read data
    logic [D-1:0] last_write [N][WORDS];
    bit           written [N][WORDS];
    int           op_count [N];

    function automatic logic [A-1:0] region_addr(int m, int w);
        return A'(32'h0001_0000 * (m + 1) + 4 * w);
    endfunction

    task automatic build_ops(int m);
        int w;
        for (int k = 0; k < WORDS; k++) written[m][k] = 1'b0;
        op_count[m] = active[m] ? OPS : 0;
        for (int i = 0; i < op_count[m]; i++) begin
            w = $urandom_range(WORDS - 1);
            op_addr[m][i] = region_addr(m, w);
            if (!written[m][w] || ($urandom_range(1) == 0)) begin
                op_write[m][i]   = 1'b1;
                op_data[m][i]    = $urandom;
                last_write[m][w] = op_data[m][i];
                written[m][w]    = 1'b1;
            end
            else begin
                op_write[m][i] = 1'b0;
                op_data[m][i]  = last_write[m][w];
            end
        end
    endtask

    //-------------------------------------------------------------------------
    // Pipelined AHB-Lite masters
    //-------------------------------------------------------------------------
    int  next_op [N];                           // next op to present
    int  ap_op   [N];                           // op in address phase, -1 none
    int  dp_op   [N];                           // op in data phase,    -1 none
    int  done_ops [N];

    always_comb begin
        for (int m = 0; m < N; m++) begin
            m_hsel[m]          = (ap_op[m] >= 0);
            m_htrans[m*2 +: 2] = (ap_op[m] >= 0) ? 2'b10 : 2'b00;
            m_hwrite[m]        = (ap_op[m] >= 0) ? op_write[m][ap_op[m]] : 1'b0;
            m_haddr[m*A +: A]  = (ap_op[m] >= 0) ? op_addr[m][ap_op[m]] : '0;
            m_hsize[m*3 +: 3]  = 3'b010;
            m_hprot[m*4 +: 4]  = 4'b0011;
            m_hwdata[m*D +: D] = (dp_op[m] >= 0 && op_write[m][dp_op[m]]) ? op_data[m][dp_op[m]]
                                                                           : 32'hDEAD_BEEF;
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            for (int m = 0; m < N; m++) begin
                next_op[m]  <= 0;
                ap_op[m]    <= -1;
                dp_op[m]    <= -1;
                done_ops[m] <= 0;
            end
        end
        else begin
            for (int m = 0; m < N; m++) begin
                if (m_hready[m]) begin
                    if (dp_op[m] >= 0) begin
                        if (!op_write[m][dp_op[m]]) begin
                            checks++;
                            if (m_hrdata[m*D +: D] !== op_data[m][dp_op[m]]) begin
                                errors++;
                                if (errors <= 10)
                                    $display("[FAIL] master %0d op %0d read %h at %h, expected %h",
                                             m, dp_op[m], m_hrdata[m*D +: D],
                                             op_addr[m][dp_op[m]], op_data[m][dp_op[m]]);
                            end
                        end
                        done_ops[m] <= done_ops[m] + 1;
                    end
                    dp_op[m] <= ap_op[m];
                    if (next_op[m] < op_count[m] && $urandom_range(99) >= idle_pct) begin
                        ap_op[m]   <= next_op[m];
                        next_op[m] <= next_op[m] + 1;
                    end
                    else begin
                        ap_op[m] <= -1;
                    end
                end
            end
        end
    end

    //-------------------------------------------------------------------------
    // Slave: word memory with random wait states
    //-------------------------------------------------------------------------
    logic [D-1:0] mem [logic [A-1:0]];
    bit           s_dp_valid;
    bit           s_dp_write;
    logic [A-1:0] s_dp_addr;
    int           s_wait;
    bit           last_issue_valid;
    logic [1:0]   prev_htrans_owner;           // master of the previous slave transfer
    int           cur_owner;

    assign s_hready = !(s_dp_valid && s_wait > 0);
    assign s_hrdata = (s_dp_valid && !s_dp_write && s_wait == 0)
                    ? (mem.exists(s_dp_addr) ? mem[s_dp_addr] : '0) : 32'h0BAD_0BAD;

    always @(posedge clk) begin
        if (!rst_n) begin
            s_dp_valid       <= 1'b0;
            s_wait           <= 0;
            last_issue_valid <= 1'b0;
        end
        else if (s_dp_valid && s_wait > 0) begin
            s_wait <= s_wait - 1;
        end
        else begin
            if (s_dp_valid && s_dp_write) mem[s_dp_addr] = s_hwdata;
            s_dp_valid <= 1'b0;
            if (s_hsel && s_htrans[1]) begin
                // Which master's region is this?
                cur_owner = int'(s_haddr >> 16) - 1;
                if (s_htrans == 2'b11 && !(last_issue_valid && prev_htrans_owner == cur_owner[1:0]))
                    seq_violations++;
                last_issue_valid  <= 1'b1;
                prev_htrans_owner <= cur_owner[1:0];
                s_dp_valid <= 1'b1;
                s_dp_write <= s_hwrite;
                s_dp_addr  <= s_haddr;
                s_wait     <= $urandom_range(wait_max);
            end
        end
    end

    //-------------------------------------------------------------------------
    // Phases
    //-------------------------------------------------------------------------
    task automatic run_phase(string name, int wmax, int idle, bit a0, bit a1, bit a2);
        int cycles;
        bit finished;
        wait_max  = wmax;
        idle_pct  = idle;
        active[0] = a0; active[1] = a1; active[2] = a2;
        mem.delete();
        for (int m = 0; m < N; m++) build_ops(m);
        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        cycles = 0;
        do begin
            @(posedge clk);
            cycles++;
            finished = 1'b1;
            for (int m = 0; m < N; m++)
                if (done_ops[m] != op_count[m]) finished = 1'b0;
        end while (!finished && cycles < 200_000);
        repeat (6) @(posedge clk);              // let the last write land
        for (int m = 0; m < N; m++) begin
            checks++;
            if (done_ops[m] != op_count[m]) begin
                errors++;
                $display("[FAIL] %s: master %0d finished %0d of %0d transfers",
                         name, m, done_ops[m], op_count[m]);
            end
            for (int w = 0; w < WORDS; w++) begin
                if (written[m][w]) begin
                    checks++;
                    if (mem[region_addr(m, w)] !== last_write[m][w]) begin
                        errors++;
                        $display("[FAIL] %s: word %h holds %h, last write was %h",
                                 name, region_addr(m, w), mem[region_addr(m, w)], last_write[m][w]);
                    end
                end
            end
        end
        $display("[ahb_arbiter_contention_tb] %s: %0d cycles", name, cycles);
    endtask

    initial begin
        void'($urandom(32'd20261208));
        run_phase("mixed",        3, 30, 1, 1, 1);
        run_phase("back-to-back", 0,  0, 1, 1, 1);
        run_phase("heavy-wait",   7, 10, 1, 1, 1);
        run_phase("single",       2, 20, 0, 1, 0);
        checks++;
        if (seq_violations != 0) begin
            errors++;
            $display("[FAIL] %0d SEQ transfers followed another master's transfer", seq_violations);
        end
        $display("ahb_arbiter_contention_tb: %0d checks, %0d errors", checks, errors);
        if (errors == 0) $display("PASS");
        else             $display("SIMULATION FAIL");
        $finish;
    end

endmodule

`default_nettype wire
