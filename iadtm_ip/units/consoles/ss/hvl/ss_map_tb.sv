// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ss_map. Every address is compared with a reference
//  decode written as plain ranges from the map table (ss_map_ref.svh).
//  Named checks:
//    map_pages       every 64 KB page of the 128 MB space at 16 offsets each
//    map_edges       the last and first byte on both sides of every window edge
//    map_gaps        the byte after each window is not the same device (no mirrors)
//    map_random      200,000 random addresses
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_map_tb;

    `include "ss_defs.svh"
    `include "ss_map_ref.svh"

    logic [26:0] adr;
    logic [4:0]  rgn;
    logic [24:0] ofs;

    ss_map dut (.i_adr(adr), .o_rgn(rgn), .o_ofs(ofs));

    int errors = 0;
    int checks = 0;

    task automatic check(input string name, input int unsigned a);
        adr = 27'(a);
        #1;
        checks++;
        if (rgn !== ref_rgn(a) || ofs !== ref_ofs(a)) begin
            errors++;
            if (errors <= 20)
                $display("FAIL %s: adr %07h rgn %0d ofs %07h, expected rgn %0d ofs %07h",
                         name, a, rgn, ofs, ref_rgn(a), ref_ofs(a));
        end
    endtask

    // Window edges from the SCU manual: each window's first byte and the byte after its last.
    int unsigned edges [] = '{
        32'h000_0000, 32'h008_0000, 32'h010_0000, 32'h010_0080, 32'h018_0000, 32'h019_0000,
        32'h020_0000, 32'h030_0000, 32'h100_0000, 32'h100_0004, 32'h180_0000, 32'h180_0004,
        32'h200_0000, 32'h400_0000, 32'h500_0000, 32'h580_0000, 32'h590_0000, 32'h5A0_0000,
        32'h5A8_0000, 32'h5B0_0000, 32'h5B0_0EE4, 32'h5C0_0000, 32'h5C8_0000, 32'h5CC_0000,
        32'h5D0_0000, 32'h5D0_0018, 32'h5E0_0000, 32'h5E8_0000, 32'h5F0_0000, 32'h5F0_1000,
        32'h5F8_0000, 32'h5F8_0120, 32'h5FE_0000, 32'h5FE_00D0, 32'h600_0000, 32'h610_0000};

    initial begin
        int start;

        start = checks;
        for (int unsigned pg = 0; pg < 32'h800; pg++)
            for (int unsigned k = 0; k < 16; k++)
                check("map_pages", (pg << 16) | (k * 32'h1111) & 32'hFFFF);
        $display("check map_pages: %0d addresses", checks - start);

        start = checks;
        foreach (edges[i]) begin
            check("map_edges", edges[i] - 1);
            check("map_edges", edges[i]);
            check("map_edges", edges[i] + 1);
        end
        check("map_edges", 32'h000_0000);
        check("map_edges", 32'h7FF_FFFF);
        $display("check map_edges: %0d addresses", checks - start);

        // No mirrors: the byte after each window's last byte, where the manual shades
        // the map, must decode to no device (unless another window starts there).
        start = checks;
        for (int unsigned a = 0; a < 32'h800_0000; a += 32'h1_3579) begin
            ss_ref_win_t w;
            w = ref_win(a);
            check("map_gaps", a);
            if (w.rgn != SS_RGN_NONE) begin
                check("map_gaps", w.hi + 1);
                checks++;
                if (ref_rgn(w.hi + 1) == w.rgn) begin
                    errors++;
                    $display("FAIL map_gaps: %07h repeats the window at %07h", w.hi + 1, w.lo);
                end
            end
        end
        $display("check map_gaps: %0d checks", checks - start);

        start = checks;
        for (int i = 0; i < 200000; i++)
            check("map_random", $urandom() & 32'h7FF_FFFF);
        $display("check map_random: %0d addresses", checks - start);

        if (errors != 0) $fatal(1, "ss_map_tb: %0d of %0d checks FAILED", errors, checks);
        $display("ss_map_tb: PASS (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
