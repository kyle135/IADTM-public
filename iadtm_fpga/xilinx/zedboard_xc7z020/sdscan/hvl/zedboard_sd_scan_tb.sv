// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// zedboard_sd_scan against zedboard_sd_card_model (+CRC16), at 100 MHz with a fast half
// period of +HALF=n clocks (9 by default). The model changes MISO +MISO_DLY ns after SCLK
// falls or +MISO_RISE ns after it rises; the bench works out which passes must read every
// block and which none, and checks each (+sd_v1: a v1 card with byte addresses). The
// pin is registered at each clock edge with no pad delays here, so pass p sees MISO as it
// was 10 p ns after SCLK fell. Prints PASS or FAIL.
//---------------------------------------------------------------------------------------
module zedboard_sd_scan_tb;
    localparam int NBLK = 4;
    logic        clk = 1'b0, rst_n = 1'b0;
    logic        cs, sclk, mosi;
    wire         miso;
    logic [4:0]  sel = '0;
    wire  [31:0] status, counts;
    wire  [7:0]  led;
    int          reads, bad_adr, half = 9, dly = 2, rise = -1, errors = 0;

    always #5 clk = ~clk;

    zedboard_sd_scan #(.HALF_SLOW(20), .NBLK(NBLK), .TOKEN_MAX(64), .RECOVER(600)) u_dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_start ( 1'b0 ), .i_half ( 5'(half) ),
        .i_sel ( sel ), .o_cs ( cs ), .o_sclk ( sclk ), .o_mosi ( mosi ), .i_miso ( miso ),
        .o_status ( status ), .o_counts ( counts ), .o_led ( led ));

    zedboard_sd_card_model u_card (
        .i_cs ( cs ), .i_sclk ( sclk ), .i_mosi ( mosi ), .o_miso ( miso ),
        .o_reads ( reads ), .o_bad_adr ( bad_adr ));

    initial begin
        void'($value$plusargs("HALF=%d", half));
        void'($value$plusargs("MISO_DLY=%d", dly));
        void'($value$plusargs("MISO_RISE=%d", rise));
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        fork
            wait (status[1] || status[2]);
            begin #200ms; $display("FAIL: timeout, status %08h", status); $finish; end
        join_any
        if (status[2]) begin $display("FAIL: setup error %0d", status[5:3]); $finish; end
        for (int p = 0; p < 2 * half; p++) begin
            // When the bit is steady: from the change after the fall (or the rise before)
            // to the next change; a pass within 2 ns of a change is not checked
            int t, lo, hi, want;
            t  = 10 * p;
            lo = (rise >= 0) ? 10 * half + rise - 20 * half : dly;
            hi = lo + 20 * half;
            sel = 5'(p);
            #1;
            if (t > lo + 2 && t < hi - 2)       want = NBLK;
            else if (t < lo - 2 || t > hi + 2)  want = 0;
            else                                want = -1;
            $display("pass %2d (%3d ns): good %0d, CRC bad %0d, R1 bad %0d, token bad %0d%s", p, t,
                     counts[7:0], counts[15:8], counts[23:16], counts[31:24],
                     want < 0 ? "  (at a change: not checked)" : "");
            if (want >= 0 && int'(counts[7:0]) != want) begin
                errors++;
                $display("  expected %0d good", want);
            end
        end
        if (bad_adr != 0) begin errors++; $display("  %0d misaligned v1 addresses", bad_adr); end
        $display("%s: half %0d, %s %0d ns, %0d errors", errors == 0 ? "PASS" : "FAIL", half,
                 rise >= 0 ? "MISO after the rise" : "MISO after the fall", rise >= 0 ? rise : dly, errors);
        $finish;
    end
endmodule
`default_nettype wire
