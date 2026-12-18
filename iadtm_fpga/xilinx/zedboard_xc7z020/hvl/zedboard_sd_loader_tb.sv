// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// zedboard_sd_loader and zedboard_ddr_writer against zedboard_sd_card_model and a simple
// AXI3 write slave (random ready, response delay).
//   +SD=<img>            the card (zedboard_sd_image.py output); none: no card
//   +FILES=<list>        a text file of "path address" lines: what must arrive
//   +EXPECT=loaded|none|wrong|nocard
//   +sd_v1               a v1 card
//   +NEXT_BLK=<n>        o_next_blk once loaded (default: the image's length in blocks)
// Checks: the flags; every byte of every file in the DDR at its address; the bytes
// written are those the files' blocks hold (padding included) and nothing else (one
// 128-byte burst for each quarter block before o_next_blk, so nothing after the image, such
// as a disc, is read in); no AXI fault; CS high at the end.
//---------------------------------------------------------------------------------------
module zedboard_sd_loader_tb;
    logic clk = 0, rst_n = 0;
    always #5 clk = !clk;                       // 100 MHz

    wire cs, sclk, mosi, miso, we, busy, loaded, none, wrong, err;
    wire [31:0] wadr, len0, next_blk;
    wire [7:0]  wdat;
    wire [2:0]  err_code;
    int  reads, bad_adr;

    zedboard_sd_loader #( .TAG ( "TESTTAG " ), .HALF_SLOW ( 125 ), .HALF_FAST ( 4 ) ) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .o_cs ( cs ), .o_sclk ( sclk ), .o_mosi ( mosi ),
        .i_miso ( miso ), .o_we ( we ), .o_wadr ( wadr ), .o_wdat ( wdat ), .o_busy ( busy ),
        .o_loaded ( loaded ), .o_none ( none ), .o_wrong ( wrong ), .o_err ( err ),
        .o_err_code ( err_code ), .o_len0 ( len0 ), .o_next_blk ( next_blk ));

    zedboard_sd_card_model card (
        .i_cs ( cs ), .i_sclk ( sclk ), .i_mosi ( mosi ), .o_miso ( miso ),
        .o_reads ( reads ), .o_bad_adr ( bad_adr ));

    wire [31:0] awaddr; wire [3:0] awlen; wire awvalid, wvalid, wlast, bready, wbusy, werr;
    wire [63:0] wdata;
    logic awready = 0, wready = 0, bvalid = 0;

    zedboard_ddr_writer #( .TIMEOUT ( 4096 ) ) u_wr (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_we ( we ), .i_wadr ( wadr ), .i_wdat ( wdat ),
        .o_busy ( wbusy ), .o_err ( werr ), .o_awaddr ( awaddr ), .o_awlen ( awlen ),
        .o_awvalid ( awvalid ), .i_awready ( awready ), .o_wdata ( wdata ), .o_wlast ( wlast ),
        .o_wvalid ( wvalid ), .i_wready ( wready ), .i_bresp ( 2'b00 ), .i_bvalid ( bvalid ),
        .o_bready ( bready ));

    // The write slave: one burst at a time
    bit [7:0]   mem [longint];
    longint     w_adr;
    int         w_beat = 0, faults = 0, bursts = 0;
    bit         have_aw = 0, data_done = 0;
    always @(posedge clk) begin
        if (awready && awvalid) begin
            have_aw <= 1; w_adr = awaddr; w_beat = 0; bursts++;
            if (awlen != 15 || awaddr[6:0] != 0) faults++;
        end
        awready <= !have_aw && !awready && ($urandom_range(2) == 0);
        if (wready && wvalid) begin
            if (!have_aw && !(awready && awvalid)) faults++;
            for (int i = 0; i < 8; i++) mem[w_adr + 8 * w_beat + i] = wdata[8*i +: 8];
            if (wlast != (w_beat == 15)) faults++;
            w_beat++;
            if (wlast) data_done <= 1;
        end
        wready <= have_aw && !data_done && !(wready && wvalid && wlast) && ($urandom_range(3) != 0);
        if (bvalid && bready) begin bvalid <= 0; have_aw <= 0; data_done <= 0; end
        else if (data_done && have_aw && !bvalid && $urandom_range(4) == 0) bvalid <= 1;
    end

    int fails = 0;
    task automatic check(string what, bit ok);
        if (!ok) begin fails++; $display("FAIL: %s", what); end
    endtask

    initial begin
        string expect_s, flist, path;
        int fd, n, fdf, bad, want_next;
        longint adr;
        logic [7:0] b;
        if (!$value$plusargs("EXPECT=%s", expect_s)) expect_s = "loaded";
        repeat (10) @(posedge clk);
        rst_n = 1;
        fork
            wait (!busy && !wbusy && rst_n);
            begin #4s; $fatal(1, "FAIL: the loader did not finish"); end
        join_any
        disable fork;
        repeat (20) @(posedge clk);
        check("CS high at the end", cs);
        check("no AXI fault", faults == 0 && !werr);
        check("aligned v1 addresses", bad_adr == 0);
        case (expect_s)
            "loaded": check("loaded", loaded && !none && !err);
            "none":   check("none", none && !wrong && !loaded && !err);
            "wrong":  check("wrong tag", none && wrong && !loaded && !err);
            default:  check("no card: an error", err && !loaded && err_code == 3'd1);
        endcase
        if (expect_s != "loaded") check("nothing written", bursts == 0);
        else if ($value$plusargs("FILES=%s", flist)) begin
            fdf = $fopen(flist, "r");
            while ($fscanf(fdf, "%s %h", path, adr) == 2) begin
                fd = $fopen(path, "rb"); n = 0; bad = 0;
                while ($fread(b, fd) == 1) begin
                    if (!mem.exists(adr + n) || mem[adr + n] != b) bad++;
                    n++;
                end
                $fclose(fd);
                $display("%s: %0d bytes at %h, %0d wrong", path, n, adr, bad);
                check({path, " intact"}, bad == 0);
            end
            $fclose(fdf);
            check("file 0's length", len0 != 0);
            if (!$value$plusargs("NEXT_BLK=%d", want_next)) want_next = int'(card.img_len / 512);
            $display("o_next_blk %0d (expected %0d)", next_blk, want_next);
            check("o_next_blk", next_blk == 32'(want_next));
            check("only the image's blocks written", bursts == 4 * (want_next - 1));
        end
        $display("%0d blocks read, %0d bursts written; loaded %0b none %0b wrong %0b err %0b code %0d", reads, bursts, loaded, none, wrong, err, err_code);
        if (fails) $fatal(1, "FAIL: %0d checks", fails);
        $display("PASS");
        $finish;
    end
endmodule
`default_nettype wire
