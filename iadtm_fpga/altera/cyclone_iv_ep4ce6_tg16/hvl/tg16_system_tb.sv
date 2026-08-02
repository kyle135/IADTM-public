`timescale 1ns/1ps
`default_nettype none
module tg16_system_tb;
    logic clk;
    logic rstn;
    wire [7:0] gpio;
    wire [20:0] physical_address;
    wire read_n;
    wire write_n;
    wire sync;
    logic reset_vector_low_seen;
    logic reset_vector_high_seen;
    logic work_ram_write_seen;
    logic test_passed;
    integer cycle_count;
    integer pass_hits;

    tg16_system #(
        .TIMER_PRESCALE_CYCLES(8)
    ) dut (
        .i_clk(clk),
        .i_rstn(rstn),
        .i_controller(8'h3C),
        .o_gpio(gpio),
        .o_physical_address(physical_address),
        .o_read_n(read_n),
        .o_write_n(write_n),
        .o_sync(sync),
        .o_high_speed()
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!read_n && physical_address == 21'h001FFE)
            reset_vector_low_seen <= 1'b1;
        if (!read_n && physical_address == 21'h001FFF)
            reset_vector_high_seen <= 1'b1;
        if (!write_n && physical_address[20:13] == 8'hF8)
            work_ram_write_seen <= 1'b1;
    end

    initial begin : TEST_SEQUENCE
        clk = 1'b0;
        rstn = 1'b0;
        reset_vector_low_seen = 1'b0;
        reset_vector_high_seen = 1'b0;
        work_ram_write_seen = 1'b0;
        test_passed = 1'b0;
        pass_hits = 0;
        repeat (4) @(posedge clk);
        rstn = 1'b1;

           for (cycle_count = 0; cycle_count < 800 && !test_passed;
               cycle_count = cycle_count + 1) begin
            @(posedge clk);
            if (sync && physical_address == 21'h00002C)
                pass_hits = pass_hits + 1;
            else if (sync)
                pass_hits = 0;
            if (pass_hits == 4) begin
                #1;
                if (!reset_vector_low_seen || !reset_vector_high_seen)
                    $fatal(1, "TG16 reset-vector fetch was not observed");
                if (!work_ram_write_seen)
                    $fatal(1, "TG16 work-RAM write was not observed");
                if (dut.u_work_ram.mem[0] !== 8'h3C ||
                    dut.u_work_ram.mem[1] !== 8'h77)
                    $fatal(1, "TG16 work-RAM side effects failed");
                if (gpio !== 8'hA5)
                    $fatal(1, "TG16 GPIO side effect failed");
                test_passed = 1'b1;
            end
        end
        if (!test_passed)
            $fatal(1, "TG16 system timeout at physical address %05h", physical_address);
        $display("[PASS] tg16_system_tb");
        $finish;
    end
endmodule : tg16_system_tb
`default_nettype wire
