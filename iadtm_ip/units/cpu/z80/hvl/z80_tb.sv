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
    localparam int TIMEOUT_CYCLES = 256;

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
        if (!wr_n_o)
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

        for (i = 0; i < 32; i = i + 1)
            mem[i] = 8'h00;
        mem[16'h2000] = 8'h00;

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

        #1;
        if (adr_o !== 16'h0000) begin
            $error("Reset fetch address mismatch. Expected 0000, got %h", adr_o);
            $finish;
        end

        // Verify each prefix fetch is observed in order and the prefix latch tracks it.
        begin
            int idx;
            reg [7:0] expected_opcode;
            reg [7:0] latched_prefix;

            for (idx = 0; idx < 5; idx = idx + 1) begin
                expected_opcode = mem[idx];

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
                end

                @(posedge clk);
                #1;

                latched_prefix = (idx < 4) ? mem[idx] : 8'h00;
                if (idx < 4) begin
                    if (dut.r_prefix_q !== latched_prefix) begin
                        $error("Prefix latch mismatch after step %0d. Expected %h, got %h", idx, latched_prefix, dut.r_prefix_q);
                        $finish;
                    end
                end else begin
                    if (dut.r_prefix_q !== 8'h00) begin
                        $error("Prefix latch should clear after decode. Got %h", dut.r_prefix_q);
                        $finish;
                    end
                end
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

        $display("[z80_tb] prefix/halt smoke pass");

        //-------------------------------------------------------------------------
        // Directed arithmetic + memory-immediate program
        //-------------------------------------------------------------------------
        rst_n = 1'b0;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 64; i = i + 1)
            mem[i] = 8'h00;
        mem[16'h2000] = 8'h00;

        // 0000: 3E 12    LD A,12
        // 0002: C6 05    ADD A,05  -> 17
        // 0004: D6 02    SUB 02    -> 15
        // 0006: E6 0F    AND 0F    -> 05
        // 0008: F6 10    OR 10     -> 15
        // 000A: EE 05    XOR 05    -> 10
        // 000C: FE 10    CP 10     -> Z=1
        // 000E: 26 20    LD H,20
        // 0010: 2E 00    LD L,00
        // 0012: 36 5A    LD (HL),5A
        // 0014: 7E       LD A,(HL)
        // 0015: 76       HALT
        mem[16'h0000] = 8'h3E; mem[16'h0001] = 8'h12;
        mem[16'h0002] = 8'hC6; mem[16'h0003] = 8'h05;
        mem[16'h0004] = 8'hD6; mem[16'h0005] = 8'h02;
        mem[16'h0006] = 8'hE6; mem[16'h0007] = 8'h0F;
        mem[16'h0008] = 8'hF6; mem[16'h0009] = 8'h10;
        mem[16'h000A] = 8'hEE; mem[16'h000B] = 8'h05;
        mem[16'h000C] = 8'hFE; mem[16'h000D] = 8'h10;
        mem[16'h000E] = 8'h26; mem[16'h000F] = 8'h20;
        mem[16'h0010] = 8'h2E; mem[16'h0011] = 8'h00;
        mem[16'h0012] = 8'h36; mem[16'h0013] = 8'h5A;
        mem[16'h0014] = 8'h7E;
        mem[16'h0015] = 8'h76;

        #20;
        rst_n = 1'b1;

        repeat (120) @(posedge clk);
        #1;

        if (halt_n_o !== 1'b0) begin
            $error("Directed program did not reach HALT");
            $finish;
        end

        if (dut.w_a_q !== 8'h5A) begin
            $error("Accumulator mismatch. Expected 5A, got %h", dut.w_a_q);
            $finish;
        end

        if (dut.w_h_q !== 8'h20 || dut.w_l_q !== 8'h00) begin
            $error("HL mismatch. Expected 2000, got %h%h", dut.w_h_q, dut.w_l_q);
            $finish;
        end

        if (mem[16'h2000] !== 8'h5A) begin
            $error("Memory write mismatch. Expected mem[2000]=5A, got %h", mem[16'h2000]);
            $finish;
        end

        if (dut.w_f_q[6] !== 1'b0) begin
            $display("[z80_tb] note: Z flag after final LD A,(HL) is %b", dut.w_f_q[6]);
        end

        test_done = 1'b1;
        $display("[z80_tb] DIRECTED TEST PASS");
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
