//------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2026 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mos_6502_tb
// Description:
//   Smoke testbench for the mos_6502 top-level skeleton.
//   Verifies:
//     1) Reset vector fetch at 16'hFFFC.
//     2) LDA immediate loads accumulator with 8'h42.
//     3) STA absolute stores 8'h42 to address 16'h00FF.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype wire
module mos_6502_tb;

    localparam int A = 16;
    localparam int D = 8;
    localparam int TIMEOUT_CYCLES = 64;

    reg          clk;
    reg          rst_n;
    reg          m2;
    reg          ready_n;
    reg          so_n;
    reg          irq_n;
    reg          nmi_n;
    wire [D-1:0] dat_i;
    wire [D-1:0] dat_o;
    wire [A-1:0] adr_o;
    wire         rd_wr_n_o;
    integer      cycle_count;
    bit          test_done;

    reg [7:0] mem [0:65535];

    // DUT
    mos_6502 #(
        .A (A),
        .D (D)
    ) dut (
        .i_clk       ( clk      ),
        .i_rst_n      ( rst_n    ),
        .i_phi1      ( 1'b0     ),  // Phase 1 clock (Item 5)
        .i_m2_ext    ( m2       ),  // External M2 before bus controller
        .i_ready_n   ( ready_n   ),  // Ready signal (active-low stall request)
        .i_so_n      ( so_n      ),  // SO_N (active-low overflow-set input)
        .i_irq_n     ( irq_n    ),
        .i_nmi_n     ( nmi_n    ),
        .i_dat       ( dat_i    ),
        .o_dat       ( dat_o    ),
        .o_adr       ( adr_o    ),
        .o_rd_wr_n   ( rd_wr_n_o),
        .o_sync      ( ),        // Sync signal (not used in TB)
        .o_phi2_stopped()        // Clock stopped flag (not used in TB)
    );

    // Simple memory model.
    assign dat_i = mem[adr_o];

    always @(posedge clk) begin
        if (!rd_wr_n_o)
            mem[adr_o] <= dat_o;
    end

    // Clock generation.
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // M2 held high for this smoke test.
    initial begin
        m2 = 1'b1;
    end

    initial begin
        integer i;

        // Default setup.
        rst_n = 1'b0;
        ready_n = 1'b1;
        so_n = 1'b1;
        irq_n = 1'b1;
        nmi_n = 1'b1;
        cycle_count = 0;
        test_done = 1'b0;

        for (i = 0; i < 65536; i = i + 1)
            mem[i] = 8'hEA; // NOP fill

        // Reset vector points to program start at 0x8000.
        // FFFC/FFFD: 00 80 ; reset vector -> 0x8000
        // 8000: A9 42       ; LDA #$42
        // 8002: 8D FF 00    ; STA $00FF
        mem[16'hFFFC] = 8'h00;
        mem[16'hFFFD] = 8'h80;
        mem[16'h8000] = 8'hA9;
        mem[16'h8001] = 8'h42;
        mem[16'h8002] = 8'h8D;
        mem[16'h8003] = 8'hFF;
        mem[16'h8004] = 8'h00;

        if ($test$plusargs("DUMP")) begin
            $dumpfile("mos_6502_tb.vcd");
            $dumpvars(0, mos_6502_tb);
        end

        // Release reset.
        #20;
        rst_n = 1'b1;
        $display("[mos_6502_tb] reset released at t=%0t", $time);

        // 1) After reset release, the vector fetch at FFFC follows the NMOS reset sequence
        //    (BUG-064: 7 cycles, the first ones dummy reads on the stack page).
        begin
            int rst_cyc = 0;
            do begin
                @(posedge clk);
                #1;
                rst_cyc++;
            end while (adr_o !== 16'hFFFC && rst_cyc < 7);
            $display("[mos_6502_tb] vector fetch after %0d cycles adr=%h pc=%h a=%h",
                     rst_cyc, adr_o, dut.w_pc_q, dut.w_reg_a_q);
            if (adr_o !== 16'hFFFC) begin
                $error("Reset vector fetch address mismatch. Expected FFFC within 7 cycles, got %h", adr_o);
                $finish;
            end
        end

        // READY stall check: force wait-state and ensure PC/outputs hold.
        begin
            reg [A-1:0] pc_before_stall;
            reg [A-1:0] adr_before_stall;

            pc_before_stall  = dut.w_pc_q;
            adr_before_stall = adr_o;
            ready_n = 1'b0;
            @(posedge clk);
            #1;

            if (dut.o_phi2_stopped !== 1'b1) begin
                $error("READY stall mismatch. Expected o_phi2_stopped=1 while READY_N=0");
                $finish;
            end

            if (dut.w_pc_q !== pc_before_stall) begin
                $error("PC changed during READY stall. Before=%h After=%h", pc_before_stall, dut.w_pc_q);
                $finish;
            end

            if (adr_o !== adr_before_stall) begin
                $error("Address changed during READY stall. Before=%h After=%h", adr_before_stall, adr_o);
                $finish;
            end

            ready_n = 1'b1;
            @(posedge clk);
            #1;
            if (dut.o_phi2_stopped !== 1'b0) begin
                $error("READY release mismatch. Expected o_phi2_stopped=0 while READY_N=1");
                $finish;
            end
        end

        // SO check: a high->low transition on SO_N must set V flag (P[6]). SO passes
        // two synchronizing flops, so V is set on the third edge.
        begin
            reg v_before_so;
            v_before_so = dut.w_reg_p_q[6];

            so_n = 1'b0;
            repeat (3) @(posedge clk);
            #1;

            if (dut.w_reg_p_q[6] !== 1'b1) begin
                $error("SO mismatch. Expected V flag set after SO_N falling edge. Before=%0b After=%0b",
                       v_before_so, dut.w_reg_p_q[6]);
                $finish;
            end

            so_n = 1'b1;
            @(posedge clk);
            #1;
        end

        // Allow cycles for opcode + operand-low + operand-high microstates.
        repeat (20) @(posedge clk);

        // 2) LDA #$42 should update accumulator in this skeleton flow.
        if (dut.w_reg_a_q !== 8'h42) begin
            $error("Accumulator mismatch. Expected 42, got %h", dut.w_reg_a_q);
            $finish;
        end

        // 3) STA abs should write accumulator value to 0x00FF.
        if (mem[16'h00FF] !== 8'h42) begin
            $error("Store write mismatch. Expected mem[00FF]=42, got %h", mem[16'h00FF]);
            $finish;
        end

        test_done = 1'b1;
        $display("[mos_6502_tb] SMOKE TEST PASS");
        $finish;
    end

    always @(posedge clk) begin
        if (rst_n) begin
            cycle_count <= cycle_count + 1;
            if (cycle_count < 8) begin
                $display("[mos_6502_tb] cycle=%0d adr=%h rd_wr_n=%b dat_i=%h dat_o=%h a=%h",
                         cycle_count, adr_o, rd_wr_n_o, dat_i, dat_o, dut.w_reg_a_q);
            end
            if (cycle_count >= TIMEOUT_CYCLES) begin
                if (!test_done)
                    $fatal(1, "mos_6502_tb timeout after %0d cycles", TIMEOUT_CYCLES);
            end
        end
    end

endmodule : mos_6502_tb
`default_nettype wire
