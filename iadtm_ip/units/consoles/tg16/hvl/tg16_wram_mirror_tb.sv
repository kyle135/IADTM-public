// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module tg16_wram_mirror_tb;
    logic clk;
    logic rst_n;
    wire [20:0] physical_address;
    wire write_n;
    wire sync;
    // WRAM bytes 0 and 1 straight from the RAM: tg16_system drives o_debug_wram0/1 only
    // under an ifdef VERILATOR (zeros elsewhere), so Questa saw 00 through those ports.
    wire [7:0] debug_wram0 = dut.u_work_ram.mem[0];
    wire [7:0] debug_wram1 = dut.u_work_ram.mem[1];
    logic test_passed;
    integer cycle_count;
    integer pass_hits;

    tg16_system #(
        .ROM_HEX("../../../../iadtm_ip/units/consoles/tg16/sw/huc6280_wram_mirror.hex"),
        .TIMER_PRESCALE_CYCLES(8)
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
        .o_rd_n(),
        .o_wr_n(write_n),
        .o_sync(sync),
        .o_high_speed(),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        test_passed = 1'b0;
        pass_hits = 0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        for (cycle_count = 0; cycle_count < 6000 && !test_passed;
             cycle_count = cycle_count + 1) begin
            @(posedge clk);
            if (dut.w_cpu_ena && sync &&
                (physical_address === 21'h000034))
                pass_hits = pass_hits + 1;
            else if (dut.w_cpu_ena && sync)
                pass_hits = 0;
            if (pass_hits == 3) begin
                #1;
                if (debug_wram0 !== 8'h44)
                    $fatal(1, "WRAM aliases did not share storage: %02h",
                           debug_wram0);
                if (debug_wram1 !== 8'hFF)
                    $fatal(1, "Bank FC aliased WRAM instead of returning open bus: %02h",
                           debug_wram1);
                test_passed = 1'b1;
            end
        end

        if (!test_passed)
            $fatal(1, "WRAM mirror test timed out at physical address %05h",
                   physical_address);
        $display("[PASS] tg16_wram_mirror_tb");
        $finish;
    end
endmodule : tg16_wram_mirror_tb
`default_nettype wire
