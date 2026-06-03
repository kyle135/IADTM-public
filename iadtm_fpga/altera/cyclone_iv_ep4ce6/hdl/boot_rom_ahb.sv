`default_nettype none
module boot_rom_ahb (
    input  wire [31:0] i_addr,
    output logic [31:0] o_rdata
);

    always_comb begin
        o_rdata = 32'h0000_0000;
        if (i_addr[31:8] == 24'h1FC000) begin
            unique case (i_addr[7:2])
                6'h00:   o_rdata = 32'h3C08_1000; // lui   t0, 16'h1000
                6'h01:   o_rdata = 32'h3409_0001; // ori   t1, zero, 16'h0001
                6'h02:   o_rdata = 32'h3C0C_2000; // lui   t4, 16'h2000 (Status.CU1)
                6'h03:   o_rdata = 32'h408C_6000; // mtc0  t4, $12 (enable CP1 usable)
                6'h04:   o_rdata = 32'h0000_0000; // nop   (CP0 write hazard spacer)

                // Loop body starts at 0x1FC0_0014.
                // Do CP1 work first, then touch all APB peripheral slots.
                6'h05:   o_rdata = 32'h4489_0000; // mtc1  t1, f0
                6'h06:   o_rdata = 32'h4680_0020; // cvt.s.w f0, f0
                6'h07:   o_rdata = 32'h4600_1080; // add.s f2, f2, f0
                6'h08:   o_rdata = 32'h440B_1000; // mfc1  t3, f2

                6'h09:   o_rdata = 32'hAD09_0008; // sw    t1, 0x0008(t0)  VGA CONTROL
                6'h0A:   o_rdata = 32'hAD0B_000C; // sw    t3, 0x000C(t0)  VGA BGCOLOR (FP-driven)
                6'h0B:   o_rdata = 32'hAD09_1000; // sw    t1, 0x1000(t0)  VGA FB[0]
                6'h0C:   o_rdata = 32'h8D0A_0004; // lw    t2, 0x0004(t0)  VGA STATUS

                6'h0D:   o_rdata = 32'hAD09_0048; // sw    t1, 0x0048(t0)  PS2 CONTROL
                6'h0E:   o_rdata = 32'h8D0A_0044; // lw    t2, 0x0044(t0)  PS2 STATUS

                6'h0F:   o_rdata = 32'hAD09_0080; // sw    t1, 0x0080(t0)  UART TXDATA
                6'h10:   o_rdata = 32'hAD09_0088; // sw    t1, 0x0088(t0)  UART CTRL
                6'h11:   o_rdata = 32'h8D0A_008C; // lw    t2, 0x008C(t0)  UART STATUS

                6'h12:   o_rdata = 32'hAD09_00C0; // sw    t1, 0x00C0(t0)  I2C0 DEV_ADDR
                6'h13:   o_rdata = 32'hAD09_00D8; // sw    t1, 0x00D8(t0)  I2C0 LEN
                6'h14:   o_rdata = 32'hAD09_00CC; // sw    t1, 0x00CC(t0)  I2C0 CTRL
                6'h15:   o_rdata = 32'h8D0A_00D0; // lw    t2, 0x00D0(t0)  I2C0 STATUS

                6'h16:   o_rdata = 32'hAD09_0100; // sw    t1, 0x0100(t0)  I2C1 DEV_ADDR
                6'h17:   o_rdata = 32'hAD09_0118; // sw    t1, 0x0118(t0)  I2C1 LEN
                6'h18:   o_rdata = 32'hAD09_010C; // sw    t1, 0x010C(t0)  I2C1 CTRL
                6'h19:   o_rdata = 32'h8D0A_0110; // lw    t2, 0x0110(t0)  I2C1 STATUS

                6'h1A:   o_rdata = 32'h0BF0_0005; // j     0x1FC0_0014
                6'h1B:   o_rdata = 32'h2529_0001; // addiu t1, t1, 1 (branch delay slot)
                default: o_rdata = 32'h0000_0000; // nop
            endcase
        end
    end

endmodule
`default_nettype wire