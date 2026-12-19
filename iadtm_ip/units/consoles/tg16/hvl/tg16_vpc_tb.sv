// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// tg16_vpc alone (FEAT-050), against a model written here from the register and mixing
// rules in tg16_vpc.sv's header. Checks: the reset values and register read-back; then
// 400 random configurations (both priority registers, both window widths, the dot clock),
// each over two lines of 682 clocks with a horizontal sync at the start and random pixels
// from both VDCs (sprites, background, transparent and overscan, both palettes' edges);
// every clock's output is compared with the model's. With i_sgx low the output must be
// VDC 1's pixel whatever the registers hold.
module tg16_vpc_tb;
    logic        clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic        sgx = 1'b1, cs = 1'b0, wr = 1'b0, hs = 1'b1;
    logic [2:0]  adr = '0;
    logic [7:0]  wdat = '0;
    logic [1:0]  div = '0;
    logic [8:0]  p1 = '0, p2 = '0;
    wire  [7:0]  rdat;
    wire  [8:0]  pix;
    wire         st2;

    tg16_vpc dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_sgx(sgx), .i_cs(cs), .i_write(wr), .i_adr(adr),
        .i_wdata(wdat), .o_rdat(rdat), .o_st_vdc2(st2), .i_dot_div(div), .i_hsync(hs),
        .i_pix1(p1), .i_pix2(p2), .o_pixel(pix));

    int checks = 0, errors = 0;
    task automatic fail(string what);
        errors++;
        if (errors <= 20) $display("FAIL %s", what);
    endtask

    // ---------------------------------------------------------------- model
    logic [7:0] m_reg [8];

    function automatic bit m_win(int w, int h, int d);
        real dot_clocks = (d == 0) ? 2.0 : (d == 1) ? 1.5 : 1.0;
        return (w >= 'h40) && (real'(h) < real'(w) * dot_clocks);
    endfunction

    function automatic logic [8:0] m_mix(int h, logic [8:0] a, logic [8:0] b, int d);
        int w1 = {m_reg[3][1:0], m_reg[2]}, w2 = {m_reg[5][1:0], m_reg[4]};
        bit i1 = m_win(w1, h, d), i2 = m_win(w2, h, d);
        logic [3:0] n;
        bit e1, e2;
        // the layers: 0 VDC 1 background, 1 VDC 1 sprite, 2 VDC 2 background, 3 VDC 2 sprite
        bit [3:0] have;
        int order [4];
        if (i1 && i2) n = m_reg[0][3:0];
        else if (i2)  n = m_reg[0][7:4];
        else if (i1)  n = m_reg[1][3:0];
        else          n = m_reg[1][7:4];
        e1 = n[0]; e2 = n[1];
        have[0] = e1 && a[3:0] != 0 && !a[8];
        have[1] = e1 && a[3:0] != 0 &&  a[8];
        have[2] = e2 && b[3:0] != 0 && !b[8];
        have[3] = e2 && b[3:0] != 0 &&  b[8];
        case (n[3:2])
            2'b01:   order = '{1, 3, 0, 2};    // sprites in front (1941)
            2'b10:   order = '{0, 2, 1, 3};
            default: order = '{1, 0, 3, 2};    // VDC 1 (either), then VDC 2
        endcase
        foreach (order[k])
            if (have[order[k]]) return (order[k] < 2) ? a : b;
        return ((e1 && a == 9'h100) || (e2 && b == 9'h100)) ? 9'h100 : 9'h000;
    endfunction

    function automatic logic [8:0] rand_pix();
        case ($urandom_range(0, 9))
            0, 1:    return 9'h000 | 9'($urandom_range(0, 15) << 4);        // transparent background
            2:       return 9'h100;                                         // overscan
            3, 4, 5: return {1'b0, 8'($urandom())} | 9'h001;                // background, opaque
            6:       return 9'h1FF;                                         // sprite, palette 15 colour 15
            default: return {1'b1, 8'($urandom())} | 9'h001;                // sprite, opaque
        endcase
    endfunction

    task automatic wreg(int a, logic [7:0] d);
        @(negedge clk); cs = 1; wr = 1; adr = 3'(a); wdat = d;
        @(negedge clk); cs = 0; wr = 0;
        m_reg[a] = (a == 3 || a == 5) ? {6'd0, d[1:0]} : d;
        if (a == 6) m_reg[6] = {7'd0, d[0]};
    endtask

    task automatic rreg(int a, logic [7:0] expect_v, string what);
        @(negedge clk); adr = 3'(a);
        #1; checks++;
        if (rdat !== expect_v) fail($sformatf("%s: $%02h = %02h, expected %02h", what, 8 + a, rdat, expect_v));
    endtask

    initial begin
        foreach (m_reg[i]) m_reg[i] = 0;
        m_reg[0] = 8'h11; m_reg[1] = 8'h11;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;

        // Reset values and read-back
        rreg(0, 8'h11, "reset $08"); rreg(1, 8'h11, "reset $09");
        for (int a = 2; a < 8; a++) rreg(a, 8'h00, "reset");
        checks++; if (st2 !== 1'b0) fail("ST to VDC 2 after reset");
        wreg(2, 8'hA5); wreg(3, 8'hFF); wreg(4, 8'h5A); wreg(5, 8'hFE); wreg(6, 8'hFF);
        rreg(2, 8'hA5, "$0A"); rreg(3, 8'h03, "$0B keeps bits 1:0"); rreg(4, 8'h5A, "$0C");
        rreg(5, 8'h02, "$0D keeps bits 1:0"); rreg(6, 8'h00, "$0E reads 0"); rreg(7, 8'h00, "$0F");
        checks++; if (st2 !== 1'b1) fail("ST to VDC 2 after $0E bit 0");
        wreg(6, 8'hFE);
        checks++; if (st2 !== 1'b0) fail("ST back to VDC 1");
        $display("check vpc_registers: %0d checks", checks);

        // Random configurations, two lines each
        for (int cfg = 0; cfg < 400; cfg++) begin
            bit pce = (cfg % 10) == 9;
            wreg(0, 8'($urandom())); wreg(1, 8'($urandom()));
            wreg(2, 8'($urandom())); wreg(3, 8'($urandom()));
            wreg(4, 8'($urandom())); wreg(5, 8'($urandom()));
            if (cfg % 7 == 0) begin wreg(2, 8'h3F); wreg(3, 8'h00); end   // just below $40: no window
            if (cfg % 7 == 1) begin wreg(4, 8'hFF); wreg(5, 8'h03); end   // the whole line
            div = 2'($urandom_range(0, 3));
            sgx = !pce;
            for (int line = 0; line < 2; line++) begin
                // sync falls; the line's first position is the clock after
                @(negedge clk); hs = 1'b0;
                for (int h = 0; h < 682; h++) begin
                    @(negedge clk);
                    if (h == 100) hs = 1'b1;
                    p1 = rand_pix(); p2 = rand_pix();
                    #1; checks++;
                    if (pce) begin
                        if (pix !== p1) fail($sformatf("PC Engine mode: %03h, expected VDC 1's %03h", pix, p1));
                    end
                    else if (pix !== m_mix(h, p1, p2, div))
                        fail($sformatf("cfg %0d h %0d div %0d regs %02h %02h w %03h %03h: %03h + %03h -> %03h, expected %03h",
                                       cfg, h, div, m_reg[0], m_reg[1], {m_reg[3][1:0], m_reg[2]},
                                       {m_reg[5][1:0], m_reg[4]}, p1, p2, pix, m_mix(h, p1, p2, div)));
                end
            end
        end
        $display("check vpc_mix: %0d checks in all", checks);
        $display("tg16_vpc_tb: %0d checks, %0d errors", checks, errors);
        if (errors != 0) $fatal(1, "tg16_vpc_tb failed");
        $display("[PASS] tg16_vpc_tb");
        $finish;
    end
endmodule
`default_nettype wire
