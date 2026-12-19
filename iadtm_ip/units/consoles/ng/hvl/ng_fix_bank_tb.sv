// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Unit bench for ng_fix_bank (FEAT-092). The bench writes VRAM at any time, as the 68000
//  does, keeps the whole VRAM itself, and works out each line's S ROM bank the way MAME
//  0.242 does (neogeo_spr.cpp, draw_fixed_layer, bank type 1): a table of 32 rows built
//  from the 32 list entries, then the entry for the line's map row less 2. The raster is
//  264 lines of 384 pixels, 4 clocks a pixel. Named checks:
//    fb_bank      o_bank on every clock of pixels 22-383 of the active lines, with lists
//                 that set few, many, all or no banks, near misses of both key words, and
//                 random words
//    fb_writes    writes to other VRAM, the odd words of the list included, change nothing
//                 (they are part of the traffic; the model ignores them as MAME does)
//    fb_off       with i_ena low o_bank is 0
//  Writes stop from pixel 0 to 21, so that the model and the walk see the same list.
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_fix_bank_tb;

    localparam int FRAMES = 24;

    logic        clk = 1'b0, rst_n = 1'b0, ena = 1'b1, ce = 1'b0;
    logic [ 8:0] hcnt = 9'd0, line = 9'h0F8;
    logic        wr = 1'b0;
    logic [14:0] adr = '0;
    logic [15:0] dat = '0;
    wire  [ 1:0] bank;

    always #5 clk = ~clk;

    ng_fix_bank dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ena ( ena ), .i_ce_pix ( ce ),
        .i_hcnt ( hcnt ), .i_line ( line ),
        .i_vw_wr ( wr ), .i_vw_adr ( adr ), .i_vw_dat ( dat ), .o_bank ( bank ));

    logic [15:0] vram [0:32767];
    int          failures = 0, n_checked = 0, n_writes = 0, n_rows [0:3];
    logic [ 1:0] want;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_fix_bank_tb] FAIL %s: %s (line %03h, pixel %0d)", name, msg, line, hcnt);
        end
    endtask

    // MAME's table, then this line's S ROM bank
    function automatic logic [1:0] model(input logic [8:0] l);
        int tab [0:33];
        int num = 0, k = 0, y = 0;
        while (y < 32) begin
            if (vram['h7500 + k] == 16'h0200 && (vram['h7580 + k] & 16'hFF00) == 16'hFF00) begin
                num = int'(vram['h7580 + k] & 16'h0003);
                tab[y++] = num;
            end
            tab[y++] = num;
            k += 2;
        end
        return 2'(tab[(int'(l[7:3]) - 2) & 31] ^ 3);
    endfunction

    // One write of the frame's kind: density is the share of entries that set a bank
    task automatic pick(input int density);
        int k = $urandom_range(0, 31) * 2;
        int low = $urandom_range(0, 255);
        bit sets = ($urandom_range(0, 99) < density);
        bit second = ($urandom_range(0, 1) == 1);       // The list's second word
        adr = second ? 15'('h7580 + k) : 15'('h7500 + k);
        if (!sets)       dat = 16'h0020;
        else if (second) dat = 16'('hFF00 + low);
        else             dat = 16'h0200;
        case ($urandom_range(0, 9))
            0: begin adr = 15'($urandom); dat = 16'($urandom); end      // Anywhere
            1: begin adr = adr | 15'd1;   dat = 16'h0200;      end      // Odd words
            2: begin adr = adr ^ 15'h0040;                              // Beside the list
                     if (low[0]) dat = 16'h0200; else dat = 16'hFF02; end
            3: if (second) dat = 16'('hFE00 + low); else dat = 16'h0201;    // Near misses
            default: ;
        endcase
        if ($isunknown({adr, dat})) $fatal(1, "[ng_fix_bank_tb] FAIL: the bench drives an X");
    endtask

    initial begin : RUN
        int density;
        void'($urandom(32'h4E47_F1B0));
        for (int i = 0; i < 32768; i++) vram[i] = 16'h0000;
        for (int i = 0; i < 4; i++) n_rows[i] = 0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        for (int f = 0; f < FRAMES; f++) begin
            case (f % 6)
                0: density = 100;
                1: density = 0;
                2: density = 10;
                3: density = 50;
                4: density = 90;
                default: density = 30;
            endcase
            ena = (f % 10 != 9);
            for (int l = 0; l < 264; l++) begin
                line = 9'(9'h0F8 + l);
                want = ena ? model(line) : 2'd0;
                if (line >= 9'h110 && line <= 9'h1EF) n_rows[want]++;
                for (int c = 0; c < 384 * 4; c++) begin
                    hcnt = 9'(c / 4);
                    ce   = (c % 4 == 3);
                    wr   = 1'b0;
                    if (hcnt >= 9'd22 && $urandom_range(0, 15) == 0) begin
                        pick(density);
                        wr = 1'b1;
                        n_writes++;
                        vram[adr] = dat;
                    end
                    @(posedge clk);
                    if (hcnt >= 9'd22 && line >= 9'h110 && line <= 9'h1EF) begin
                        n_checked++;
                        check(bank == want, ena ? "fb_bank" : "fb_off", $sformatf("bank %0d, want %0d", bank, want));
                    end
                    @(negedge clk);
                end
            end
        end
        $display("[ng_fix_bank_tb] check fb_bank: %0d clocks, %0d writes, lines by bank %0d %0d %0d %0d",
                 n_checked, n_writes, n_rows[0], n_rows[1], n_rows[2], n_rows[3]);
        for (int i = 0; i < 4; i++) check(n_rows[i] > 500, "fb_bank", "a bank was hardly used");
        if (failures != 0) $fatal(1, "[ng_fix_bank_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_fix_bank_tb] PASS: fb_bank, fb_writes, fb_off");
        $finish;
    end : RUN

endmodule : ng_fix_bank_tb
`default_nettype wire
