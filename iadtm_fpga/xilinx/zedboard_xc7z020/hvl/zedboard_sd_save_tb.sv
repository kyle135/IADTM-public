// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// zedboard_sd_save (and zedboard_sd_saver) with zedboard_sd_loader against
// zedboard_sd_card_model and a 16-bit save memory as md_cart's (registered read).
//   +SD=<img>        an image with a file at 0x10000000 and the save file at 0x10700000
//   +FILE=<bin>      the first file, +SAVE=<bin> the save file (what must arrive)
//   +NBLK=<n>        the save file's blocks
//   +SD_WRERR        the card refuses every write: the save must fail with code 2
//   +sd_v1           a v1 card (byte addresses)
// Checks: the first file reaches the DDR side and the save file does not; the save file is
// in the memory; console writes 1000 clocks apart do not start a save, which is written once
// they stop (2^QUIET clocks); the card then holds the memory in the save's blocks and every
// other block as it was; a write followed by a new load at once (BTNC) is saved before the
// loader starts again, which then reads the new save back; CS high at the end.
//---------------------------------------------------------------------------------------
module zedboard_sd_save_tb;
    localparam int AW = 12;                     // 8 KiB at most
    localparam int QUIET = 12;
    localparam logic [31:0] SAVE_ADR = 32'h1070_0000;

    logic clk = 0, rst_n = 0, req_n = 0;     // req_n: the board's reset of the loader
    always #5 clk = !clk;                       // 100 MHz

    wire ld_cs, ld_sclk, ld_mosi, cs, sclk, mosi, miso;
    wire ld_we, we, busy, loaded, none, wrong, err, hc, ld_rst_n;
    wire [31:0] wadr, blk;
    wire [7:0]  wdat;
    wire [2:0]  err_code, s_code;
    int  reads, bad_adr, writes;

    zedboard_sd_loader #( .TAG ( "TESTTAG " ), .HALF_SLOW ( 125 ), .HALF_FAST ( 4 ) ) u_ld (
        .i_clk ( clk ), .i_rst_n ( ld_rst_n ), .o_cs ( ld_cs ), .o_sclk ( ld_sclk ), .o_mosi ( ld_mosi ),
        .i_miso ( miso ), .o_we ( ld_we ), .o_wadr ( wadr ), .o_wdat ( wdat ), .o_busy ( busy ),
        .o_loaded ( loaded ), .o_none ( none ), .o_wrong ( wrong ), .o_err ( err ),
        .o_err_code ( err_code ), .o_len0 ( ), .o_next_blk ( ), .o_blk ( blk ), .o_hc ( hc ));

    wire [AW-1:0] madr;
    wire          mwr, clean, pend, s_busy, s_err;
    wire [15:0]   mdat;
    logic [15:0]  mrdat;
    logic         dirty = 0, cw = 0;
    wire [7:0]    nblk, count;

    zedboard_sd_save #( .SAVE_ADR ( SAVE_ADR ), .AW ( AW ), .HALF ( 4 ), .QUIET ( QUIET ) ) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_ld_req_n ( req_n ), .o_ld_rst_n ( ld_rst_n ),
        .i_ld_we ( ld_we ), .i_ld_wadr ( wadr ), .i_ld_wdat ( wdat ), .i_ld_blk ( blk ),
        .i_ld_hc ( hc ), .i_ld_busy ( busy ), .i_ld_loaded ( loaded ),
        .i_ld_cs ( ld_cs ), .i_ld_sclk ( ld_sclk ), .i_ld_mosi ( ld_mosi ), .o_we ( we ),
        .o_cs ( cs ), .o_sclk ( sclk ), .o_mosi ( mosi ), .i_miso ( miso ),
        .o_madr ( madr ), .o_mwr ( mwr ), .o_mdat ( mdat ), .i_mrdat ( mrdat ),
        .i_dirty ( dirty ), .o_clean ( clean ), .o_want ( ), .i_free ( 1'b1 ),
        .o_nblk ( nblk ), .o_pend ( pend ), .o_busy ( s_busy ), .o_err ( s_err ),
        .o_err_code ( s_code ), .o_count ( count ));

    zedboard_sd_card_model card (
        .i_cs ( cs ), .i_sclk ( sclk ), .i_mosi ( mosi ), .o_miso ( miso ),
        .o_reads ( reads ), .o_bad_adr ( bad_adr ), .o_writes ( writes ));

    // The save memory: port B of md_cart's RAM, and the console's port as a task
    logic [15:0] smem [0:2**AW-1];
    always @(posedge clk) begin
        mrdat <= smem[madr];
        if (mwr) smem[madr] <= mdat;
        if (cw) dirty <= 1'b1;                  // md_cart: the console's write wins
        else if (clean) dirty <= 1'b0;
    end
    task automatic console_write(input int w, input logic [15:0] d);
        @(posedge clk); smem[w] <= d; cw <= 1'b1;
        @(posedge clk); cw <= 1'b0;
    endtask

    // The DDR side: every byte the loader passes on
    bit [7:0] ddr [longint];
    int       ddr_bytes = 0, save_leaks = 0;
    always @(posedge clk) if (we) begin
        ddr[wadr] = wdat; ddr_bytes++;
        if (wadr >= SAVE_ADR && wadr < SAVE_ADR + 32'h1_0000) save_leaks++;
    end

    int fails = 0;
    task automatic check(string what, bit ok);
        if (!ok) begin fails++; $display("FAIL: %s", what); end
    endtask

    bit [7:0]   orig [longint];                 // The card image as it began
    longint     orig_len = 0;
    logic [15:0] want [0:2**AW-1];              // The save as it must be
    int          nwords, want_nblk;

    task automatic load_file(input string path, output bit [7:0] d [longint], output longint n);
        int fd; logic [7:0] b;
        fd = $fopen(path, "rb");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        n = 0;
        while ($fread(b, fd) == 1) begin d[n] = b; n++; end
        $fclose(fd);
    endtask

    task automatic wait_idle(string what);
        fork
            wait (!busy && !s_busy && ld_rst_n && !pend);
            begin #4s; $fatal(1, "FAIL: %s did not finish", what); end
        join_any
        disable fork;
        repeat (20) @(posedge clk);
    endtask

    // The card's save blocks hold want[], every other byte is the image's
    task automatic check_card(string what, longint blk0);
        int bad_save = 0, bad_other = 0;
        longint s0 = blk0 * 512, s1 = (blk0 + want_nblk) * 512;
        for (longint a = 0; a < orig_len; a++) begin
            logic [7:0] c = card.img.exists(a) ? card.img[a] : 8'h00;
            if (a >= s0 && a < s1) begin
                int o = int'(a - s0);
                if (c != (o[0] ? want[o / 2][7:0] : want[o / 2][15:8])) bad_save++;
            end else if (c != orig[a]) bad_other++;
        end
        $display("%s: %0d save bytes wrong, %0d other bytes changed, image %0d bytes (was %0d)", what, bad_save, bad_other, card.img_len, orig_len);
        check({what, ": nothing written past the image"}, card.img_len == orig_len);
        check({what, ": the save on the card"}, bad_save == 0);
        check({what, ": nothing else written"}, bad_other == 0);
    endtask

    task automatic check_mem(string what);
        int bad = 0;
        for (int w = 0; w < nwords; w++) if (smem[w] !== want[w]) bad++;
        $display("%s: %0d of %0d words wrong", what, bad, nwords);
        check({what, ": the save in the memory"}, bad == 0);
    endtask

    initial begin
        string sd, file_p, save_p;
        bit [7:0] f [longint], sv [longint];
        longint flen, slen, blk0;
        int bad, c0;
        bit wrerr = $test$plusargs("SD_WRERR");
        if (!$value$plusargs("SD=%s", sd) || !$value$plusargs("FILE=%s", file_p) ||
            !$value$plusargs("SAVE=%s", save_p) || !$value$plusargs("NBLK=%d", want_nblk))
            $fatal(1, "usage: +SD= +FILE= +SAVE= +NBLK=");
        load_file(sd, orig, orig_len);
        load_file(file_p, f, flen);
        load_file(save_p, sv, slen);
        nwords = int'((slen + 1) / 2);
        for (int w = 0; w < 2**AW; w++) smem[w] = 16'hDEAD;
        for (int w = 0; w < nwords; w++) want[w] = {sv[2 * w], sv.exists(2 * w + 1) ? sv[2 * w + 1] : 8'h00};

        // Power on: the card is read
        repeat (10) @(posedge clk);
        rst_n = 1; req_n = 1;
        repeat (5) @(posedge clk);
        wait_idle("the load");
        check("loaded", loaded && !err);
        bad = 0;
        for (longint i = 0; i < flen; i++) if (!ddr.exists(32'h1000_0000 + i) || ddr[32'h1000_0000 + i] != f[i]) bad++;
        $display("the first file: %0d of %0d bytes wrong; %0d save bytes reached the DDR side", bad, flen, save_leaks);
        check("the first file on the DDR side", bad == 0);
        check("no save byte on the DDR side", save_leaks == 0);
        $display("save region: %0d blocks (expected %0d), hc %0b", nblk, want_nblk, hc);
        check("the save region's length", nblk == 8'(want_nblk));
        check_mem("after the load");
        check("nothing written at load", writes == 0);
        blk0 = longint'(dut.r_blk0);

        // Console writes 1000 clocks apart: no save until they stop
        for (int k = 0; k < 40; k++) begin
            int w = $urandom_range(nwords - 1);
            logic [15:0] d = 16'($urandom);
            want[w] = d;
            console_write(w, d);
            repeat (1000) @(posedge clk);
            if (s_busy) begin check("no save while the console writes", 0); break; end
        end
        for (int w = 0; w < nwords; w++) begin   // Then all of it, quickly
            logic [15:0] d = 16'($urandom);
            want[w] = d; console_write(w, d);
        end
        check("pending", pend);
        c0 = writes;
        wait_idle("the first save");
        if (wrerr) begin
            $display("refused: err %0b code %0d, %0d saves", s_err, s_code, count);
            check("the save failed with code 2", s_err && s_code == 3'd2 && count == 0);
            for (int w = 0; w < nwords; w++) want[w] = {sv[2 * w], sv.exists(2 * w + 1) ? sv[2 * w + 1] : 8'h00};
            check_card("refused", blk0);
        end else begin
            $display("first save: %0d blocks written, %0d saves, err %0b", writes - c0, count, s_err);
            check("one save of every block", writes - c0 == want_nblk && count == 1 && !s_err);
            check_card("first save", blk0);

            // A write, then BTNC at once: saved before the loader reads the card again
            for (int k = 0; k < 8; k++) begin
                int w = $urandom_range(nwords - 1);
                logic [15:0] d = 16'($urandom);
                want[w] = d; console_write(w, d);
            end
            repeat (50) @(posedge clk);
            req_n = 0;
            repeat (100) @(posedge clk);
            req_n = 1;
            fork
                wait (s_busy);
                begin #1s; check("BTNC starts the save", 0); end
            join_any
            disable fork;
            check("the loader waits for the save", !ld_rst_n);
            wait (!s_busy);
            for (int w = 0; w < nwords; w++) smem[w] = 16'h0000;     // Must come back from the card
            wait_idle("the save and the new load");
            check("loaded again", loaded && !err);
            check("two saves", count == 2 && !s_err);
            check_card("after BTNC", blk0);
            check_mem("after BTNC");
        end
        check("aligned v1 addresses", bad_adr == 0);
        check("CS high at the end", cs);
        $display("%0d blocks read, %0d written", reads, writes);
        if (fails) $fatal(1, "FAIL: %0d checks", fails);
        $display("PASS");
        $finish;
    end
endmodule
`default_nettype wire
