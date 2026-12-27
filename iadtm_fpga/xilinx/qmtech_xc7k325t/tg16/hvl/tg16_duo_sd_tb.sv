// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// The SD card's images on the ZedBoard TurboDuo and SuperGrafx board (hdl/tg16_duo_board.sv,
// FEAT-093), against the modelled DDR and SD card. One run is one card, from
// sw/tg16_duo_sd_check.sh (make duo_sd_check):
//   +SD_IMAGE=<img>      the card (without it an unformatted one)       +NO_CARD: none
//   +DDR_LOAD=<bin>      what make program had written to the DDR
//   +EXPECT=<bin>        what its first 1 MB must hold once the console starts
//   +LOADED=<0|1> +HUCARD=<0|1>   the status expected
//   +WRONG_MIN=<n> +WRONG_MAX=<n> sw/tg16_bank_test.py's wrong bytes, if it must run
//   +DISC                the disc reader must then give a header that begins "IADTMPCE"
//   +RESET_LOAD=<n>      n resets while the card is read
//   +RESET_RUN           a reset once the program has run; everything is checked again
// Always: the console is in reset until the loader has finished, the card is never
// deselected inside a block, no AXI fault, no DDR error and, with a card, no SD error.
module tg16_duo_sd_tb;
    parameter bit SGX = 1'b0;
    localparam logic [31:0] BASE = 32'h1000_0000;

    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    wire        sd_cs, sd_sclk, sd_mosi, sd_miso_c, disc, sd_err, ddr_err, ld_busy, loaded, hucard;
    wire  [2:0] sd_code;
    bit         no_card = 0;
    wire        sd_miso = no_card || sd_miso_c;
    wire [31:0] araddr, awaddr;
    wire [3:0]  arlen, awlen;
    wire [63:0] rdata, wdata;
    wire [7:0]  wstrb;
    wire [1:0]  rresp, bresp;
    wire arvalid, arready, rlast, rvalid, rready, awvalid, awready, wvalid, wready, wlast, bvalid, bready;
    int  ddr_errors, ddr_reads, ddr_writes, sd_reads, sd_bad_adr, sd_setups, sd_cuts;

    tg16_duo_board #(.BASE(BASE), .SD_HALF_SLOW(8), .CD_ENA(!SGX), .SGX_ENA(SGX)) u_board (
        .i_clk(clk), .i_rst_n(rst_n), .i_pad(8'h00), .i_sgx(1'b1), .i_pad6(4'h0), .i_pad6_ena(1'b0),
        .o_vga_hs(), .o_vga_vs(), .o_vga_de(), .o_vga_r(), .o_vga_g(), .o_vga_b(),
        .o_audio_left(), .o_audio_right(), .o_frame(), .o_gpio(),
        .o_sd_cs(sd_cs), .o_sd_sclk(sd_sclk), .o_sd_mosi(sd_mosi), .i_sd_miso(sd_miso), .i_sd_slow(1'b0),
        .o_disc(disc), .o_sd_busy(), .o_sd_err(sd_err), .o_sd_err_code(sd_code),
        .o_ddr_err(ddr_err), .o_cd_play_state(), .o_sd_v2(), .o_sd_hc(), .o_hdr_asked(), .o_hdr_done(), .o_hdr_ok(),
        .o_sectors(), .o_lba(), .o_ld_busy(ld_busy), .o_ld_loaded(loaded), .o_hucard(hucard),
        .o_araddr(araddr), .o_arvalid(arvalid), .i_arready(arready), .o_arlen(arlen),
        .i_rdata(rdata), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid), .o_rready(rready),
        .o_awaddr(awaddr), .o_awlen(awlen), .o_awvalid(awvalid), .i_awready(awready),
        .o_wdata(wdata), .o_wstrb(wstrb), .o_wlast(wlast), .o_wvalid(wvalid), .i_wready(wready),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    tg16_axi3_ddr_model #(.MEM_BYTES(4 * 1024 * 1024), .BASE(BASE)) u_ddr (
        .i_clk(clk), .i_dead(1'b0),
        .i_araddr(araddr), .i_arlen(arlen), .i_arvalid(arvalid), .o_arready(arready),
        .o_rdata(rdata), .o_rresp(rresp), .o_rlast(rlast), .o_rvalid(rvalid), .i_rready(rready),
        .i_awaddr(awaddr), .i_awlen(awlen), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wstrb(wstrb), .i_wlast(wlast), .i_wvalid(wvalid), .o_wready(wready),
        .o_bresp(bresp), .o_bvalid(bvalid), .i_bready(bready),
        .o_errors(ddr_errors), .o_reads(ddr_reads), .o_writes(ddr_writes));

    tg16_sd_card_model #(.KEEP_CUT(1'b1)) u_card (
        .cs(sd_cs || no_card), .sclk(sd_sclk), .mosi(sd_mosi), .miso(sd_miso_c), .i_replug(1'b0),
        .o_reads(sd_reads), .o_bad_adr(sd_bad_adr), .o_setups(sd_setups), .o_cuts(sd_cuts));

    int n_pass = 0, n_fail = 0;
    task automatic check(input string what, input bit ok, input string detail = "");
        if (ok) n_pass++;
        else begin n_fail++; $display("FAIL: %s %s", what, detail); end
    endtask

    // The console must not run while the loader does
    int early = 0;
    always @(posedge clk) if (u_board.w_con_rst_n && (ld_busy || !rst_n)) early++;

    // The disc reader's answer to a header request
    logic [7:0] hdr [0:511];
    int         hdr_n = 0;
    always @(posedge clk) if (u_board.w_img_valid && hdr_n < 512) begin hdr[hdr_n] = u_board.w_img_data; hdr_n++; end

    logic [7:0] expect_mem [0:1048575];
    int want_loaded = 0, want_hucard = 0, wrong_min = -1, wrong_max = 0, reset_load = 0;

    task automatic pulse_reset();
        rst_n <= 1'b0;
        repeat ($urandom_range(400, 4)) @(posedge clk);
        rst_n <= 1'b1;
    endtask

    task automatic run_and_check(input string when_);
        longint t = 0;
        while (!u_board.w_con_rst_n && t < 200_000_000) begin @(posedge clk); t++; end
        check({when_, ": the console starts"}, u_board.w_con_rst_n);
        check({when_, ": loaded"}, int'(loaded) == want_loaded, $sformatf("%0d", loaded));
        check({when_, ": plain HuCard"}, int'(hucard) == want_hucard, $sformatf("%0d", hucard));
        begin
            int bad = 0;
            for (int i = 0; i < 1048576; i++) if (u_ddr.mem[i] !== expect_mem[i]) bad++;
            check({when_, ": the HuCard in the DDR"}, bad == 0, $sformatf("%0d bytes differ", bad));
        end
        if (wrong_min >= 0) begin
            t = 0;
            while (u_board.u_tg16.u_system.u_work_ram.mem[1] != 8'hA5 && t < 4_000_000) begin @(posedge clk); t++; end
            check({when_, ": the program ends"}, u_board.u_tg16.u_system.u_work_ram.mem[1] == 8'hA5);
            begin
                int w = int'(u_board.u_tg16.u_system.u_work_ram.mem[0]);
                $display("%s: %0d wrong bytes", when_, w);
                check({when_, ": its banks"}, w >= wrong_min && w <= wrong_max, $sformatf("%0d wrong bytes", w));
            end
        end
        if ($test$plusargs("DISC")) begin
            t = 0;
            while (!disc && t < 4_000_000) begin @(posedge clk); t++; end
            check({when_, ": the disc reader is ready"}, disc);
            hdr_n = 0;
            @(negedge clk); force u_board.w_img_req = 1'b1; force u_board.w_img_hdr = 1'b1;
            @(negedge clk); release u_board.w_img_req; release u_board.w_img_hdr;
            t = 0;
            while (hdr_n < 512 && t < 1_000_000) begin @(posedge clk); t++; end
            check({when_, ": the disc header"}, hdr_n == 512 && {hdr[0], hdr[1], hdr[2], hdr[3], hdr[4], hdr[5], hdr[6], hdr[7]} == "IADTMPCE",
                  $sformatf("%0d bytes, %s", hdr_n, {hdr[0], hdr[1], hdr[2], hdr[3], hdr[4], hdr[5], hdr[6], hdr[7]}));
        end
        repeat (2000) @(posedge clk);
        check({when_, ": no DDR error"}, !ddr_err);
        check({when_, ": no SD error"}, no_card || !sd_err, $sformatf("%0d, code %0d", sd_err, sd_code));
    endtask

    initial begin
        string s;
        int fd;
        no_card = $test$plusargs("NO_CARD");
        void'($value$plusargs("LOADED=%d", want_loaded));
        void'($value$plusargs("HUCARD=%d", want_hucard));
        void'($value$plusargs("WRONG_MIN=%d", wrong_min));
        void'($value$plusargs("WRONG_MAX=%d", wrong_max));
        void'($value$plusargs("RESET_LOAD=%d", reset_load));
        if (!$value$plusargs("EXPECT=%s", s)) $fatal(1, "need +EXPECT");
        fd = $fopen(s, "rb");
        if (fd == 0 || $fread(expect_mem, fd) != 1048576) $fatal(1, "+EXPECT: 1 MB needed");
        $fclose(fd);
        repeat (10) @(posedge clk);
        rst_n <= 1'b1;
        for (int k = 0; k < reset_load; k++) begin
            int to;
            longint t = 0;
            to = sd_reads + $urandom_range(60, 2);          // Inside some block of this load
            while (!(ld_busy && sd_reads >= to) && t < 200_000_000) begin @(posedge clk); t++; end
            repeat ($urandom_range(20000)) @(posedge clk);
            check("reset during the load", ld_busy);
            pulse_reset();
        end
        run_and_check("first start");
        if ($test$plusargs("RESET_RUN")) begin
            repeat ($urandom_range(5000)) @(posedge clk);
            pulse_reset();
            repeat (10) @(posedge clk);
            check("a reset stops the console", !u_board.w_con_rst_n);
            run_and_check("after a reset");
        end
        check("the console waits for the loader", early == 0, $sformatf("%0d clocks", early));
        check("no block cut off", sd_cuts == 0, $sformatf("%0d", sd_cuts));
        check("AXI faults", ddr_errors == 0, $sformatf("%0d", ddr_errors));
        check("SD addresses", sd_bad_adr == 0);
        $display("tg16_duo_sd_tb: %0d PASS, %0d FAIL (%0d SD blocks, %0d card setups, %0d DDR writes, %0.2f s)",
                 n_pass, n_fail, sd_reads, sd_setups, ddr_writes, $realtime / 1.0e9);
        if (n_fail != 0) $fatal(1, "tg16_duo_sd_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
