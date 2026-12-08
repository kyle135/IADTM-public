//------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2026 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module:       mos_6502_regression_tb
// Description:
//   Generic regression testbench for the MOS 6502 CPU.
//   Loads a sparse hex ROM image, runs for a configurable cycle budget, then
//   checks one memory address against an expected value.
//
//   Plusargs:
//     +ROM_HEX=<path>       Sparse hex ROM image (required)
//     +CHECK_ADDR=<HHHH>    Hex address to inspect after simulation (required)
//     +CHECK_VAL=<HH>       Expected byte value at CHECK_ADDR (required)
//     +CYCLES=<N>           Cycle budget (default: 200)
//     +TEST_NAME=<string>   Label printed in result line (default: unnamed)
//     +CHECK_SO             Pulse SO_N and verify V flag set after run
//     +DUMP                 Enable VCD dump
//------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype wire
module mos_6502_regression_tb;

    localparam int A = 16;
    localparam int D = 8;

    //--------------------------------------------------------------------------
    // Signals
    //--------------------------------------------------------------------------
    reg          clk;
    reg          rst_n;
    reg          m2;
    reg          so_n;
    reg          irq_n;
    reg          nmi_n;
    wire [D-1:0] dat_i;
    wire [D-1:0] dat_o;
    wire [A-1:0] adr_o;
    wire         rd_wr_n_o;

    reg  [7:0]  mem [0:65535];
    integer     cycle_count;
    integer     max_cycles;
    integer     check_addr_int;
    integer     check_val_int;
    string      rom_hex_path;
    string      test_name;
    bit         trace_enable;
    bit         check_so;

    //--------------------------------------------------------------------------
    // DUT
    //--------------------------------------------------------------------------
    mos_6502 #(
        .A (A),
        .D (D)
    ) dut (
        .i_clk         (clk),
        .i_rst_n        (rst_n),
        .i_phi1        (1'b0),
        .i_m2_ext      (m2),
        .i_ready_n     (1'b1),
        .i_so_n        (so_n),
        .i_irq_n       (irq_n),
        .i_nmi_n       (nmi_n),
        .i_dat         (dat_i),
        .o_dat         (dat_o),
        .o_adr         (adr_o),
        .o_rd_wr_n     (rd_wr_n_o),
        .o_sync        (),
        .o_phi2_stopped()
    );

    //--------------------------------------------------------------------------
    // Flat memory model
    //--------------------------------------------------------------------------
    assign dat_i = mem[adr_o];

    always @(posedge clk) begin
        if (!rd_wr_n_o)
            mem[adr_o] <= dat_o;

        if (trace_enable && rst_n) begin
            $display("TRACE t=%0t st=%0d pc=%04h ir=%02h am=%0d alu=%0h we_a=%0b we_p=%0b mrd=%0b mwr=%0b a=%02h p=%02h p_next=%02h op_lo=%02h op_hi=%02h adr=%04h rd_wr_n=%0b so_n=%0b so_sync=%0b so_fall=%0b we_p_merge=%0b",
                     $time,
                     dut.u_control_unit.r_state,
                     dut.w_pc_q,
                     dut.w_ir_opcode,
                     dut.w_ctrl_addr_mode,
                     dut.w_ctrl_alu_op,
                     dut.w_ctrl_we_a,
                     dut.w_ctrl_we_p,
                     dut.w_ctrl_mem_read,
                     dut.w_ctrl_mem_write,
                     dut.w_reg_a_q,
                     dut.w_reg_p_q,
                     dut.w_p_next,
                     dut.w_op_lo,
                     dut.w_op_hi,
                     adr_o,
                     rd_wr_n_o,
                     so_n,
                     dut.u_status_register.r_so_sync,
                     dut.u_status_register.w_so_fall,
                     dut.w_we_p);
        end
    end

    //--------------------------------------------------------------------------
    // Clock: 100 MHz / 10 ns period
    //--------------------------------------------------------------------------
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    //--------------------------------------------------------------------------
    // Main test flow
    //--------------------------------------------------------------------------
    integer i;
    initial begin
        rst_n = 1'b0;
        m2    = 1'b1;
        so_n  = 1'b1;
        irq_n = 1'b1;
        nmi_n = 1'b1;
        cycle_count = 0;

        // Read plusargs
        if (!$value$plusargs("ROM_HEX=%s",    rom_hex_path))    $fatal(1, "ROM_HEX plusarg required");
        if (!$value$plusargs("CHECK_ADDR=%h", check_addr_int))  $fatal(1, "CHECK_ADDR plusarg required");
        if (!$value$plusargs("CHECK_VAL=%h",  check_val_int))   $fatal(1, "CHECK_VAL plusarg required");
        if (!$value$plusargs("CYCLES=%d",     max_cycles))      max_cycles = 200;
        if (!$value$plusargs("TEST_NAME=%s",  test_name))       test_name  = "unnamed";
        trace_enable = $test$plusargs("TRACE");
        check_so     = $test$plusargs("CHECK_SO");

        // Initialise memory with NOP fill
        for (i = 0; i < 65536; i = i + 1)
            mem[i] = 8'hEA;

        // Load ROM image
        $readmemh(rom_hex_path, mem);

        if ($test$plusargs("DUMP")) begin
            $dumpfile("mos_6502_regression_tb.vcd");
            $dumpvars(0, mos_6502_regression_tb);
        end

        // Reset pulse: hold for 4 clocks
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        // Run for the cycle budget
        repeat (max_cycles) @(posedge clk);

        // Evaluate result
        if (mem[check_addr_int] === check_val_int[7:0])
            $display("[PASS] %s: mem[%04h]=%02h",
                     test_name, check_addr_int, mem[check_addr_int]);
        else
            $display("[FAIL] %s: mem[%04h]=%02h  expected=%02h",
                     test_name, check_addr_int, mem[check_addr_int],
                     check_val_int[7:0]);

        if (check_so) begin
            @(negedge clk);
            so_n = 1'b0;
            repeat (3) @(posedge clk);          // two synchronizer flops, then the edge
            #1;
            if (dut.w_reg_p_q[6] === 1'b1)
                $display("[PASS] %s: SO check set V flag", test_name);
            else begin
                $display("[FAIL] %s: SO check did not set V flag", test_name);
                $display("       debug: so_n=%0b i_so_n=%0b so_sync=%0b w_so_fall=%0b w_we_p=%0b p=%02h p_next=%02h",
                         so_n, dut.i_so_n, dut.u_status_register.r_so_sync, dut.u_status_register.w_so_fall, dut.w_we_p,
                         dut.w_reg_p_q, dut.w_p_next);
            end
            @(negedge clk);
            so_n = 1'b1;
            @(posedge clk);
        end

        $finish;
    end

    //--------------------------------------------------------------------------
    // Watchdog: die if simulation spirals
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst_n) begin
            cycle_count <= cycle_count + 1;
            if (cycle_count > max_cycles + 10)
                $fatal(1, "regression_tb watchdog fired for test %s", test_name);
        end
    end

endmodule : mos_6502_regression_tb
`default_nettype wire
