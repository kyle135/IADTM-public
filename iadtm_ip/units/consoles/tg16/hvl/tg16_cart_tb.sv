// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module tg16_cart_tb #(
    parameter [8*256-1:0] CARTRIDGE_HEX = "../../../../iadtm_ip/units/consoles/tg16/sw/huc6280_system_smoke.hex"
) ();

    logic clk;
    logic rst_n;
    logic test_passed;

    tg16_system #(
        .CARTRIDGE_ENA(1'b1),
        .CARTRIDGE_HEX(CARTRIDGE_HEX),
        .TIMER_PRESCALE_CYCLES(8)
    ) dut (
        .i_hucard(1'b0), .i_clk(clk),
        .i_rst_n(rst_n),
        .i_ready(1'b1),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
        .i_controller(8'h3C),
        .o_gpio(),
        .o_phy_adr(),
        .o_rd_n(),
        .o_wr_n(),
        .o_sync(),
        .o_high_speed(),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        test_passed = 1'b0;

        rst_n = 1'b0;
        repeat (2) @(posedge clk);
        #1;
        if (dut.GEN_CART_ROM.u_cart_rom.mem[0] !== 8'hA9)
            $fatal(1, "TG16 cartridge byte 0 mismatch: %02h",
                   dut.GEN_CART_ROM.u_cart_rom.mem[0]);
        if (dut.GEN_CART_ROM.u_cart_rom.mem[1] !== 8'hFF)
            $fatal(1, "TG16 cartridge byte 1 mismatch: %02h",
                   dut.GEN_CART_ROM.u_cart_rom.mem[1]);
        if (dut.GEN_CART_ROM.u_cart_rom.mem[16] !== 8'h8D ||
            dut.GEN_CART_ROM.u_cart_rom.mem[17] !== 8'h00)
            $fatal(1, "TG16 cartridge mid-image bytes mismatch: %02h %02h",
                   dut.GEN_CART_ROM.u_cart_rom.mem[16],
                   dut.GEN_CART_ROM.u_cart_rom.mem[17]);

        test_passed = 1'b1;
        $display("[PASS] tg16_cart_tb");
        $finish;
    end
endmodule : tg16_cart_tb
`default_nettype wire
