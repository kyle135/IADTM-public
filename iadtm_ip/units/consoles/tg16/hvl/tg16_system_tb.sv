// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module tg16_system_tb;
    logic clk;
    logic rst_n;
    int strict_checks;
    int trace_enable;
    int trace_sync_count;
    int trace_wr_count;
    int trace_rd_count;
    wire [7:0] gpio;
    wire [20:0] physical_address;
    wire read_n;
    wire write_n;
    wire sync;
    logic execution_progress_seen;
    logic sync_seen_after_reset;
    logic reset_vector_low_seen;
    logic reset_vector_high_seen;
    logic work_ram_write_seen;
    logic test_passed;
    integer cycle_count;

    tg16_system #(
        .TIMER_PRESCALE_CYCLES(8)
    ) dut (
        .i_hucard(1'b0), .i_clk(clk),
        .i_rst_n(rst_n),
        .i_ready(1'b1),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
        .i_controller(8'h3C),
        .o_gpio(gpio),
        .o_phy_adr(physical_address),
        .o_rd_n(read_n),
        .o_wr_n(write_n),
        .o_sync(sync),
        .o_high_speed(),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    // WRAM bytes 0 and 1 straight from the RAM: tg16_system drives o_debug_wram0/1 only
    // under an ifdef VERILATOR (zeros elsewhere), so Questa saw 00 through those ports.
    wire [7:0] w_wram0 = dut.u_work_ram.mem[0];
    wire [7:0] w_wram1 = dut.u_work_ram.mem[1];

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!read_n && (physical_address === 21'h001FFE))
            reset_vector_low_seen <= 1'b1;
        if (!read_n && (physical_address === 21'h001FFF))
            reset_vector_high_seen <= 1'b1;
        if (sync && (physical_address === 21'h000008))
            execution_progress_seen <= 1'b1;
        if (!write_n && (physical_address[20:13] === 8'hF8))
            work_ram_write_seen <= 1'b1;

        if (trace_enable != 0) begin
            if (sync && trace_sync_count < 64) begin
                $display("[TRACE] cycle=%0d sync pc_phys=%05h rd_n=%0b wr_n=%0b dat=%02h",
                         cycle_count, physical_address, read_n, write_n, dut.w_dat_bus);
                trace_sync_count <= trace_sync_count + 1;
            end
            if (!write_n && trace_wr_count < 32) begin
                $display("[TRACE] cycle=%0d write phys=%05h dat=%02h",
                         cycle_count, physical_address, dut.w_dat_bus);
                trace_wr_count <= trace_wr_count + 1;
            end
            if (!read_n && trace_rd_count < 128) begin
                $display("[TRACE] cycle=%0d read  phys=%05h dat=%02h sync=%0b",
                         cycle_count, physical_address, dut.w_dat_bus, sync);
                trace_rd_count <= trace_rd_count + 1;
            end
        end
    end

    initial begin : TEST_SEQUENCE
        clk = 1'b0;
        rst_n = 1'b0;
        strict_checks = 1;
        trace_enable = 0;
        trace_sync_count = 0;
        trace_wr_count = 0;
        trace_rd_count = 0;
        void'($value$plusargs("STRICT_CHECKS=%d", strict_checks));
        void'($value$plusargs("TRACE=%d", trace_enable));
        reset_vector_low_seen = 1'b0;
        reset_vector_high_seen = 1'b0;
        work_ram_write_seen = 1'b0;
        execution_progress_seen = 1'b0;
        sync_seen_after_reset = 1'b0;
        test_passed = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

           for (cycle_count = 0; cycle_count < 10000 && !test_passed;
               cycle_count = cycle_count + 1) begin
            @(posedge clk);
            if (sync && reset_vector_low_seen && reset_vector_high_seen)
                sync_seen_after_reset = 1'b1;
            if ((strict_checks != 0 &&
                 (w_wram0 === 8'h3C) &&
                 (w_wram1 === 8'h77) &&
                 (gpio === 8'hA5)) ||
                (strict_checks == 0 && sync_seen_after_reset)) begin
                #1;
                if (strict_checks != 0) begin
                    if (w_wram0 !== 8'h3C ||
                        w_wram1 !== 8'h77)
                        $fatal(1, "TG16 work-RAM side effects failed");
                    if (gpio !== 8'hA5)
                        $fatal(1, "TG16 GPIO side effect failed");
                end
                test_passed = 1'b1;
            end
        end
        if (!test_passed)
            $fatal(1, "TG16 system timeout at physical address %05h rv_lo=%0d rv_hi=%0d exec=%0d wram_seen=%0d wram0=%02h wram1=%02h gpio=%02h",
                   physical_address,
                   reset_vector_low_seen,
                   reset_vector_high_seen,
                   execution_progress_seen,
                   work_ram_write_seen,
                   w_wram0,
                   w_wram1,
                   gpio);
        $display("[PASS] tg16_system_tb");
        $finish;
    end
endmodule : tg16_system_tb
`default_nettype wire
