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
                6'h02:   o_rdata = 32'hAD09_0004; // sw    t1, 4(t0)   OUTPUT_ENABLE
                6'h03:   o_rdata = 32'hAD09_0000; // sw    t1, 0(t0)   OUTPUT_DATA
                6'h04:   o_rdata = 32'h8D0A_0008; // lw    t2, 8(t0)   INPUT_STATUS
                6'h05:   o_rdata = 32'h0BF0_0003; // j     0x1FC0000C
                6'h06:   o_rdata = 32'h2529_0001; // addiu t1, t1, 1
                default: o_rdata = 32'h0000_0000; // nop
            endcase
        end
    end

endmodule
`default_nettype wire