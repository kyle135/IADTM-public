//------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2026 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  z80_tb
// Description:
//   Smoke testbench for the z80 top-level scaffold.
//   Verifies:
//     1) Reset drives opcode fetch from address 0.
//     2) Prefix bytes are consumed as a chain before decode.
//     3) HALT drives o_halt_n low and holds the core in the halt state.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype wire
module z80_tb;

    localparam int A = 16;
    localparam int D = 8;
    localparam int TIMEOUT_CYCLES = 64;

    reg          clk;
    reg          rst_n;
    reg          wait_n;
    reg          int_n;
    reg          nmi_n;
    reg          busrq_n;
    wire [D-1:0] dat_i;
    wire [D-1:0] dat_o;
    wire [A-1:0] adr_o;
    wire         m1_n_o;
    wire         mreq_n_o;
    wire         iorq_n_o;
    wire         rd_n_o;
    wire         wr_n_o;
    wire         rfsh_n_o;
    wire         halt_n_o;
    wire         busak_n_o;
    integer      cycle_count;
    bit          test_done;

    reg [7:0] mem [0:65535];

    z80 #(
        .A (A),
        .D (D)
    ) dut (
        .i_clk    ( clk      ),
        .i_rstn   ( rst_n    ),
        .i_wait_n ( wait_n   ),
        .i_int_n  ( int_n    ),
        .i_nmi_n  ( nmi_n    ),
        .i_busrq_n( busrq_n  ),
        .i_dat    ( dat_i    ),
        .o_dat    ( dat_o    ),
        .o_adr    ( adr_o    ),
        .o_m1_n   ( m1_n_o   ),
        .o_mreq_n ( mreq_n_o ),
        .o_iorq_n ( iorq_n_o ),
        .o_rd_n   ( rd_n_o   ),
        .o_wr_n   ( wr_n_o   ),
        .o_rfsh_n ( rfsh_n_o ),
        .o_halt_n ( halt_n_o ),
        .o_busak_n( busak_n_o)
    );

    assign dat_i = mem[adr_o];

    always @(posedge clk) begin
        if (!rd_n_o || !wr_n_o)
            mem[adr_o] <= dat_o;
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        integer i;

        rst_n = 1'b0;
        wait_n = 1'b1;
        int_n = 1'b1;
        nmi_n = 1'b1;
        busrq_n = 1'b1;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 65536; i = i + 1)
            mem[i] = 8'h00;

        // Prefix chain followed by HALT.
        mem[16'h0000] = 8'hDD;
        mem[16'h0001] = 8'hFD;
        mem[16'h0002] = 8'hED;
        mem[16'h0003] = 8'hCB;
        mem[16'h0004] = 8'h76;

        if ($test$plusargs("DUMP")) begin
            $dumpfile("z80_tb.vcd");
            $dumpvars(0, z80_tb);
        end

        #20;
        rst_n = 1'b1;
        $display("[z80_tb] reset released at t=%0t", $time);

        @(posedge clk);
        #1;
        if (adr_o !== 16'h0000) begin
            $error("Reset fetch address mismatch. Expected 0000, got %h", adr_o);
            $finish;
        end

        // Verify each prefix fetch is observed in order and the prefix latch tracks it.
        begin
            int idx;
            reg [7:0] expected_opcode;
            reg [7:0] expected_prefix;

            for (idx = 0; idx < 5; idx = idx + 1) begin
                expected_opcode = mem[idx];
                expected_prefix = (idx < 4) ? mem[idx] : 8'h00;

                #1;
                if (adr_o !== idx[15:0]) begin
                    $error("Fetch address mismatch at step %0d. Expected %h, got %h", idx, idx[15:0], adr_o);
                    $finish;
                end

                if (dat_i !== expected_opcode) begin
                    $error("Fetch data mismatch at step %0d. Expected %h, got %h", idx, expected_opcode, dat_i);
                    $finish;
                end

                if (idx < 4) begin
                    if (m1_n_o !== 1'b0 || mreq_n_o !== 1'b0 || rd_n_o !== 1'b0 ||
                        wr_n_o !== 1'b1 || iorq_n_o !== 1'b1 || rfsh_n_o !== 1'b0) begin
                        $error("Prefix fetch bus mismatch at step %0d. m1_n=%b mreq_n=%b rd_n=%b wr_n=%b iorq_n=%b rfsh_n=%b",
                               idx, m1_n_o, mreq_n_o, rd_n_o, wr_n_o, iorq_n_o, rfsh_n_o);
                        $finish;
                    end

                    if (dut.r_prefix_q !== expected_prefix) begin
                        $error("Prefix latch mismatch at step %0d. Expected %h, got %h", idx, expected_prefix, dut.r_prefix_q);
                        $finish;
                    end
                end else begin
                    if (dut.r_prefix_q !== 8'h00) begin
                        $error("Prefix latch should clear before decode. Got %h", dut.r_prefix_q);
                        $finish;
                    end
                end

                @(posedge clk);
            end
        end

        repeat (4) @(posedge clk);
        #1;
        if (halt_n_o !== 1'b0) begin
            $error("HALT mismatch. Expected o_halt_n low after HALT opcode, got %b", halt_n_o);
            $finish;
        end

        if (m1_n_o !== 1'b1 && mreq_n_o !== 1'b1) begin
            $display("[z80_tb] halt bus state: m1_n=%b mreq_n=%b iorq_n=%b rd_n=%b wr_n=%b rfsh_n=%b busak_n=%b",
                     m1_n_o, mreq_n_o, iorq_n_o, rd_n_o, wr_n_o, rfsh_n_o, busak_n_o);
        end

        test_done = 1'b1;
        $display("[z80_tb] SMOKE TEST PASS");
        $finish;
    end

    always @(posedge clk) begin
        if (rst_n) begin
            cycle_count <= cycle_count + 1;
            if (cycle_count < 8) begin
                $display("[z80_tb] cycle=%0d adr=%h dat_i=%h dat_o=%h m1_n=%b mreq_n=%b iorq_n=%b rd_n=%b wr_n=%b halt_n=%b",
                         cycle_count, adr_o, dat_i, dat_o, m1_n_o, mreq_n_o, iorq_n_o, rd_n_o, wr_n_o, halt_n_o);
            end
            if (cycle_count >= TIMEOUT_CYCLES && !test_done)
                $fatal(1, "z80_tb timeout after %0d cycles", TIMEOUT_CYCLES);
        end
    end

endmodule : z80_tb
`default_nettype wire
