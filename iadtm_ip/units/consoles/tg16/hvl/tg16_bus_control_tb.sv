// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module tg16_bus_control_tb;
    logic clk;
    logic rst_n;
    logic ready;
    logic nmi_n;
    wire [20:0] physical_address;
    wire read_n;
    wire write_n;
    wire sync;
    logic [20:0] held_address;
    logic held_read_n;
    logic held_write_n;
    logic held_sync;
    logic vector_low_seen;
    logic vector_high_seen;
    integer cycles;

    tg16_system #(
        .TIMER_PRESCALE_CYCLES(8)
    ) dut (
        .i_hucard(1'b0), .i_clk(clk),
        .i_rst_n(rst_n),
        .i_ready(ready),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(nmi_n),
        .i_controller(8'hFF),
        .o_gpio(),
        .o_phy_adr(physical_address),
        .o_rd_n(read_n),
        .o_wr_n(write_n),
        .o_sync(sync),
        .o_high_speed(),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!read_n && (physical_address == 21'h001FFC))
            vector_low_seen <= 1'b1;
        if (!read_n && (physical_address == 21'h001FFD))
            vector_high_seen <= 1'b1;
    end

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        ready = 1'b1;
        nmi_n = 1'b1;
        vector_low_seen = 1'b0;
        vector_high_seen = 1'b0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        wait (dut.w_cpu_ena && sync && (physical_address == 21'h000008));
        @(negedge clk);
        ready = 1'b0;
        held_address = physical_address;
        held_read_n = read_n;
        held_write_n = write_n;
        held_sync = sync;
        nmi_n = 1'b0;
        @(posedge clk);
        @(negedge clk);
        nmi_n = 1'b1;

        repeat (48) begin
            @(posedge clk);
            #1;
            if ((physical_address !== held_address) ||
                (read_n !== held_read_n) ||
                (write_n !== held_write_n) ||
                (sync !== held_sync))
                $fatal(1, "RDY stall changed bus: addr=%05h expected=%05h",
                       physical_address, held_address);
        end

        ready = 1'b1;
        for (cycles = 0; cycles < 5000 &&
             !(vector_low_seen && vector_high_seen); cycles = cycles + 1)
            @(posedge clk);
        if (!(vector_low_seen && vector_high_seen))
            $fatal(1, "NMI pulse during RDY stall was not serviced");

        $display("[PASS] tg16_bus_control_tb RDY=stable NMI=retained vectors=FFFC/FFFD");
        $finish;
    end
endmodule : tg16_bus_control_tb
`default_nettype wire
