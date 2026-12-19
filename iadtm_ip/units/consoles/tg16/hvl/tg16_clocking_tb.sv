// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module tg16_clocking_tb;
    logic clk;
    logic rst_n;
    wire [20:0] physical_address;
    wire read_n;
    wire high_speed;
    integer cycle_count;
    integer last_enable_cycle;
    integer high_speed_intervals;
    integer low_speed_intervals;
    logic high_speed_seen;
    logic low_speed_seen_after_high;
    logic test_passed;

    tg16_system #(
        .ROM_HEX("../../../../iadtm_ip/units/consoles/tg16/sw/huc6280_clocking_smoke.hex")
    ) dut (
        .i_hucard(1'b0), .i_clk(clk),
        .i_rst_n(rst_n),
        .i_ready(1'b1),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
        .i_controller(8'hFF),
        .o_gpio(),
        .o_phy_adr(physical_address),
        .o_rd_n(read_n),
        .o_wr_n(),
        .o_sync(),
        .o_high_speed(high_speed),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!rst_n) begin
            cycle_count <= 0;
            last_enable_cycle <= -1;
        end
        else begin
            cycle_count <= cycle_count + 1;

            if (high_speed && !high_speed_seen) begin
                high_speed_seen <= 1'b1;
                last_enable_cycle <= -1;
            end
            else if (high_speed_seen && !high_speed && !low_speed_seen_after_high) begin
                low_speed_seen_after_high <= 1'b1;
                last_enable_cycle <= -1;
            end

            if (dut.w_cpu_ena) begin
                if (!read_n &&
                    (dut.w_boot_rom_rdat !== dut.u_boot_rom.mem[physical_address[12:0]]))
                    $fatal(1, "registered ROM phase mismatch at %05h: got=%02h expected=%02h",
                           physical_address, dut.w_boot_rom_rdat,
                           dut.u_boot_rom.mem[physical_address[12:0]]);

                if (last_enable_cycle >= 0) begin
                    if (high_speed) begin
                        if ((cycle_count - last_enable_cycle) != 3)
                            $fatal(1, "high-speed interval was %0d master clocks, expected 3",
                                   cycle_count - last_enable_cycle);
                        high_speed_intervals <= high_speed_intervals + 1;
                    end
                    else if (low_speed_seen_after_high) begin
                        if ((cycle_count - last_enable_cycle) != 12)
                            $fatal(1, "low-speed interval was %0d master clocks, expected 12",
                                   cycle_count - last_enable_cycle);
                        low_speed_intervals <= low_speed_intervals + 1;
                    end
                end
                last_enable_cycle <= cycle_count;
            end
        end
    end

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        cycle_count = 0;
        last_enable_cycle = -1;
        high_speed_intervals = 0;
        low_speed_intervals = 0;
        high_speed_seen = 1'b0;
        low_speed_seen_after_high = 1'b0;
        test_passed = 1'b0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        while ((cycle_count < 1000) && !test_passed) begin
            @(posedge clk);
            if ((high_speed_intervals >= 4) && (low_speed_intervals >= 2)) begin
                test_passed = 1'b1;
            end
        end

        if (!test_passed)
            $fatal(1, "clocking timeout: high_seen=%0d low_seen=%0d high_intervals=%0d low_intervals=%0d address=%05h",
                   high_speed_seen, low_speed_seen_after_high,
                   high_speed_intervals, low_speed_intervals, physical_address);
        $display("[PASS] tg16_clocking_tb high=/3 low=/12 memory_phase=registered-negedge");
        $finish;
    end
endmodule : tg16_clocking_tb
`default_nettype wire
