`timescale 1ns/1ps
`default_nettype none
module tg16_wram_mirror_tb;
    logic clk;
    logic rstn;
    wire [20:0] physical_address;
    wire write_n;
    wire sync;
    logic [3:0] bank_write_seen;
    logic test_passed;
    integer cycle_count;
    integer pass_hits;

    tg16_system #(
        .ROM_HEX("sw/huc6280_wram_mirror.hex"),
        .TIMER_PRESCALE_CYCLES(8)
    ) dut (
        .i_clk(clk),
        .i_rstn(rstn),
        .i_controller(8'hFF),
        .o_gpio(),
        .o_physical_address(physical_address),
        .o_read_n(),
        .o_write_n(write_n),
        .o_sync(sync),
        .o_high_speed()
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!write_n && physical_address[20:13] >= 8'hF8 &&
            physical_address[20:13] <= 8'hFB)
            bank_write_seen[physical_address[14:13]] <= 1'b1;
    end

    initial begin
        clk = 1'b0;
        rstn = 1'b0;
        bank_write_seen = 4'b0000;
        test_passed = 1'b0;
        pass_hits = 0;
        repeat (4) @(posedge clk);
        rstn = 1'b1;

        for (cycle_count = 0; cycle_count < 500 && !test_passed;
             cycle_count = cycle_count + 1) begin
            @(posedge clk);
            if (sync && physical_address == 21'h000034)
                pass_hits = pass_hits + 1;
            else if (sync)
                pass_hits = 0;
            if (pass_hits == 3) begin
                #1;
                if (bank_write_seen !== 4'b1111)
                    $fatal(1, "WRAM alias writes missing: %b", bank_write_seen);
                if (dut.u_work_ram.mem[0] !== 8'h44)
                    $fatal(1, "WRAM aliases did not share storage: %02h",
                           dut.u_work_ram.mem[0]);
                if (dut.u_work_ram.mem[1] !== 8'hFF)
                    $fatal(1, "Bank FC aliased WRAM instead of returning open bus: %02h",
                           dut.u_work_ram.mem[1]);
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
