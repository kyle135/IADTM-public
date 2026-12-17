// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// tg16_cd with its drive (tg16_cd_drive), driven through the CPU port as the System Card
// drives it: select, command bytes by the REQ/ACK handshake on $1800-$1802, data by $1801
// (manual ACK) and $1808 (automatic ACK), status and message, the interrupt bits and IRQ2,
// and RST; the ADPCM unit's ports, its DMA from the drive, length, half and end, and
// playback. The disc is a synthetic image answered here (no file): tracks 1 audio at LBA 0,
// 2 data at 150, 3 audio at 400, lead-out 600; data byte k of sector L is f_byte(L, k).
module tg16_cd_tb;
    localparam int SAMPLE_CLKS = 34;
    localparam int FRAME_CLKS  = 588 * SAMPLE_CLKS;     // One sector of CD audio

    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    logic       cs = 1'b0, wr_en = 1'b0;
    logic [9:0] adr = '0;
    logic [7:0] wdat = '0;
    wire  [7:0] rdat;
    wire        irq2_n, bram_ena;
    logic       present = 1'b0;
    wire        img_req, img_hdr;
    wire [19:0] img_lba;
    logic       img_valid = 1'b0;
    logic [7:0] img_data = '0;
    wire  [1:0] play_state;
    wire [19:0] play_lba;
    wire signed [11:0] adpcm;
    wire signed [15:0] cd_left, cd_right;

    tg16_cd #(.SECTOR_CLKS(3000), .SAMPLE_CLKS(SAMPLE_CLKS)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(cs), .i_write(wr_en), .i_adr(adr), .i_wdata(wdat),
        .o_rdat(rdat), .o_irq2_n(irq2_n), .o_bram_ena(bram_ena),
        .i_img_present(present), .o_img_req(img_req), .o_img_hdr(img_hdr), .o_img_lba(img_lba),
        .i_img_valid(img_valid), .i_img_data(img_data),
        .o_play_state(play_state), .o_play_lba(play_lba), .o_adpcm(adpcm),
        .o_cd_left(cd_left), .o_cd_right(cd_right));

    //-----------------------------------------------------------------------------------
    //  The image
    //-----------------------------------------------------------------------------------
    function automatic logic [7:0] f_byte(input int lba, input int k);
        return 8'(lba * 13 + k * 7 + (k >> 8));
    endfunction
    function automatic logic [7:0] f_hdr(input int i);
        string m = "IADTMPCE";
        case (i)
            0, 1, 2, 3, 4, 5, 6, 7: return m[i];
            8: return 8'd1;                     // Version
            9: return 8'd1;                     // First track
            10: return 8'd3;                    // Last track
            12: return 8'(600);                 // Lead-out
            13: return 8'(600 >> 8);
            16: return 8'd5;
            32: return 8'd0;                    // Track 1: LBA 0, audio
            36: return 8'(150);                 // Track 2: LBA 150, data
            39: return 8'h04;
            40: return 8'(400);                 // Track 3: LBA 400, audio
            41: return 8'(400 >> 8);
            default: return 8'h00;
        endcase
    endfunction
    int img_left = 0, img_wait = 0, img_i = 0, img_l = 0;
    bit img_h = 0;
    int n_sector_req = 0;
    always @(posedge clk) begin
        img_valid <= 1'b0;
        if (img_req) begin
            img_h = img_hdr; img_l = img_lba; img_i = 0;
            img_left = img_hdr ? 512 : 2352; img_wait = 20;
            if (!img_hdr) n_sector_req++;
        end else if (img_left > 0) begin
            if (img_wait > 0) img_wait--;
            else begin
                img_valid <= 1'b1;
                img_data  <= img_h ? f_hdr(img_i) : (img_i == 15) ? 8'h01 : f_byte(img_l, img_i);
                img_i++; img_left--;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    //  CPU accesses and the SCSI host
    //-----------------------------------------------------------------------------------
    int pass_count = 0, fail_count = 0;
    task automatic check(input string name, input logic [31:0] got, input logic [31:0] exp);
        if (got === exp) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0h, expected %0h", name, got, exp);
        end
    endtask

    task automatic cpu_wr(input logic [9:0] a, input logic [7:0] d);
        @(negedge clk); cs = 1'b1; wr_en = 1'b1; adr = a; wdat = d;
        @(negedge clk); cs = 1'b0; wr_en = 1'b0;
    endtask
    task automatic cpu_rd(input logic [9:0] a, output logic [7:0] d);
        @(negedge clk); cs = 1'b1; wr_en = 1'b0; adr = a;
        #1 d = rdat;
        @(negedge clk); cs = 1'b0;
    endtask

    localparam logic [7:0] PH_CMD = 8'hD0, PH_DIN = 8'hC8, PH_STATUS = 8'hD8, PH_MSG = 8'hF8;

    // Wait for REQ; return the bus status ($1800)
    task automatic wait_req(output logic [7:0] st);
        int n = 0;
        do begin
            cpu_rd(10'h000, st);
            n++;
            if (n > 200000) begin
                $display("FAIL: no REQ (bus %02h)", st); fail_count++; return;
            end
        end while (!st[6]);
    endtask
    task automatic wait_free;
        logic [7:0] st;
        int n = 0;
        do begin cpu_rd(10'h000, st); n++; end while (st != 8'h00 && n < 100000);
        check("bus free", st, 8'h00);
    endtask
    // One byte with a manual ACK ($1802 bit 7)
    task automatic ack_cycle;
        logic [7:0] st;
        cpu_wr(10'h002, 8'h80 | port2_ie);
        do cpu_rd(10'h000, st); while (st[6]);
        cpu_wr(10'h002, port2_ie);
    endtask
    logic [7:0] port2_ie = 8'h00;               // Interrupt enables kept in $1802 writes

    task automatic send_cmd(input logic [7:0] cdb [], input string name);
        logic [7:0] st;
        cpu_wr(10'h001, 8'h81);                 // Initiator ID
        cpu_wr(10'h000, 8'h81);                 // SEL
        foreach (cdb[i]) begin
            wait_req(st);
            if (st != PH_CMD) begin
                check({name, ": command phase"}, st, PH_CMD); return;
            end
            cpu_wr(10'h001, cdb[i]);
            ack_cycle();
        end
    endtask
    // Data in by $1801 (manual ACK): n bytes
    task automatic get_bytes(input int n, output logic [7:0] b [], input string name);
        logic [7:0] st;
        b = new[n];
        for (int i = 0; i < n; i++) begin
            wait_req(st);
            if (st != PH_DIN) begin
                check({name, ": data-in phase"}, st, PH_DIN); return;
            end
            cpu_rd(10'h001, b[i]);
            ack_cycle();
        end
    endtask
    // Status and message, then bus free; returns the status byte
    task automatic get_status(output logic [7:0] s, input string name);
        logic [7:0] st, m;
        wait_req(st);
        check({name, ": status phase"}, st, PH_STATUS);
        cpu_rd(10'h001, s);
        ack_cycle();
        wait_req(st);
        check({name, ": message phase"}, st, PH_MSG);
        cpu_rd(10'h001, m);
        check({name, ": message byte"}, m, 8'h00);
        ack_cycle();
        wait_free();
    endtask

    task automatic run(input logic [7:0] cdb [], input int n, output logic [7:0] b [],
                       input logic [7:0] exp_status, input string name);
        logic [7:0] s;
        send_cmd(cdb, name);
        if (n > 0) get_bytes(n, b, name);
        get_status(s, name);
        check({name, ": status"}, s, exp_status);
    endtask
    task automatic expect_sense(input logic [3:0] key, input logic [7:0] asc, input string name);
        logic [7:0] b [];
        run('{8'h03, 8'h00, 8'h00, 8'h00, 8'd18, 8'h00}, 18, b, 8'h00, {name, ": sense"});
        if (b[0] != 8'h70) foreach (b[i]) $display("  %s sense %0d: %02h", name, i, b[i]);
        check({name, ": sense byte 0"}, b[0], 8'h70);
        check({name, ": sense key"}, b[2], {4'd0, key});
        check({name, ": sense byte 7"}, b[7], 8'h0A);
        check({name, ": sense ASC"}, b[12], asc);
    endtask
    task automatic expect_bytes(input logic [7:0] b [], input logic [7:0] e [], input string name);
        foreach (e[i]) check($sformatf("%s byte %0d", name, i), b[i], e[i]);
    endtask

    //-----------------------------------------------------------------------------------
    //  Tests
    //-----------------------------------------------------------------------------------
    initial begin
        logic [7:0] b [];
        logic [7:0] st, s, p3;
        int bad;

        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        repeat (8) @(posedge clk);

        // 1. No disc
        cpu_rd(10'h000, st); check("bus free after reset", st, 8'h00);
        run('{8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h01, "no disc: test unit ready");
        expect_sense(4'h2, 8'h0B, "no disc");
        run('{8'h12, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h01, "no disc: opcode 12");
        expect_sense(4'h5, 8'h20, "no disc: opcode 12");

        // 2. The disc goes in: the header is read
        present = 1'b1;
        repeat (2000) @(posedge clk);
        run('{8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h00, "test unit ready");
        expect_sense(4'h0, 8'h00, "after a good command");

        // 3. TOC ($DE)
        run('{8'hDE, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 2, b, 8'h00, "DE 0");
        expect_bytes(b, '{8'h01, 8'h03}, "DE 0 (tracks)");
        run('{8'hDE, 8'h01, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 3, b, 8'h00, "DE 1");
        expect_bytes(b, '{8'h00, 8'h10, 8'h00}, "DE 1 (lead-out 00:10:00)");
        run('{8'hDE, 8'h02, 8'h02, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 4, b, 8'h00, "DE 2 track 2");
        expect_bytes(b, '{8'h00, 8'h04, 8'h00, 8'h04}, "DE 2 track 2 (00:04:00 data)");
        run('{8'hDE, 8'h02, 8'h03, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 4, b, 8'h00, "DE 2 track 3");
        expect_bytes(b, '{8'h00, 8'h07, 8'h25, 8'h00}, "DE 2 track 3 (00:07:25 audio)");
        run('{8'hDE, 8'h02, 8'hAA, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 4, b, 8'h00, "DE 2 AA");
        expect_bytes(b, '{8'h00, 8'h10, 8'h00, 8'h00}, "DE 2 AA (lead-out)");

        // 4. Read(6): 2 sectors at LBA 150, with the ready and done interrupts enabled
        port2_ie = 8'h60;
        cpu_wr(10'h002, port2_ie);
        n_sector_req = 0;
        send_cmd('{8'h08, 8'h00, 8'h00, 8'd150, 8'd2, 8'h00}, "read");
        check("read: IRQ2 idle before the first sector", irq2_n, 1'b1);
        wait (!irq2_n);
        cpu_rd(10'h003, p3); check("read: ready (status bit 6)", p3 & 8'h60, 8'h40);
        // The first 4 bytes by $1801, the rest by $1808
        get_bytes(4, b, "read sector 150");
        bad = 0;
        foreach (b[i]) if (b[i] !== f_byte(150, 16 + i)) bad++;
        for (int sec = 150; sec < 152; sec++)
            for (int i = (sec == 150) ? 4 : 0; i < 2048; i++) begin
                wait_req(st);
                if (st != PH_DIN) begin check("read: data-in phase", st, PH_DIN); break; end
                cpu_rd(10'h008, s);
                if (s !== f_byte(sec, 16 + i)) begin
                    if (bad < 4) $display("  sector %0d byte %0d: %02h, expected %02h", sec, i, s, f_byte(sec, 16 + i));
                    bad++;
                end
            end
        check("read: 4096 bytes match", bad, 0);
        check("read: sectors requested", n_sector_req, 2);
        wait_req(st);
        check("read: status phase", st, PH_STATUS);
        cpu_rd(10'h003, p3); check("read: done (status bit 5)", p3[5], 1'b1);
        check("read: IRQ2 asserted", irq2_n, 1'b0);
        cpu_rd(10'h001, s); check("read: status", s, 8'h00);
        ack_cycle(); wait_req(st); ack_cycle(); wait_free();
        cpu_rd(10'h003, p3); check("read: done clear at bus free", p3[5], 1'b0);
        port2_ie = 8'h00;
        cpu_wr(10'h002, 8'h00);

        // 5. Read errors
        run('{8'h08, 8'h00, 8'h00, 8'd10, 8'd1, 8'h00}, 0, b, 8'h01, "read an audio track");
        expect_sense(4'h3, 8'h1D, "read an audio track");
        run('{8'h08, 8'h00, 8'h02, 8'h58, 8'd1, 8'h00}, 0, b, 8'h01, "read the lead-out");
        expect_sense(4'h5, 8'h25, "read the lead-out");

        // 6. A 10-byte unknown command (group 2)
        run('{8'h55, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h01, "opcode 55");
        expect_sense(4'h5, 8'h20, "opcode 55");

        // 7. Audio: pause while stopped, play from LBA 400, subchannel Q, pause
        run('{8'hDA, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h01, "pause while stopped");
        expect_sense(4'h5, 8'h2C, "pause while stopped");
        run('{8'hD8, 8'h01, 8'h00, 8'h00, 8'h01, 8'h90, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h00, "D8 play LBA 400");
        check("D8: playing", play_state, 2'd0);
        run('{8'hDD, 8'h0A, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 10, b, 8'h00, "DD");
        expect_bytes(b, '{8'h00, 8'h00, 8'h03, 8'h01, 8'h00, 8'h00}, "DD (playing, track 3, index 1)");
        check("DD: absolute 00:07", {b[7], b[8]}, 16'h0007);
        check("DD: frame near 25", (b[9] == 8'h25) || (b[9] == 8'h26), 1'b1);
        // The samples are sector 400's, then 401's: {byte 4i+1, 4i} left, {4i+3, 4i+2} right
        begin
            int found = 0, lba_seen = 0;
            logic [7:0] lo, hi;
            repeat (FRAME_CLKS / 2) @(posedge clk);
            for (int t = 0; t < 8; t++) begin
                automatic bit ok = 0;   // reset each sample (Questa: no implicit static in a loop)
                repeat (SAMPLE_CLKS) @(posedge clk);
                for (int lba = 400; lba < 403 && !ok; lba++)
                    for (int i = 0; i < 588 && !ok; i++)
                        if (cd_left  == {f_byte(lba, 4*i+1), f_byte(lba, 4*i)} &&
                            cd_right == {f_byte(lba, 4*i+3), f_byte(lba, 4*i+2)}) begin
                            ok = 1; lba_seen = lba;
                        end
                if (ok) found++;
            end
            check("CD audio: samples from the image", found, 8);
            // $1805/$1806: the left sample with register 3 bit 1 clear
            cpu_rd(10'h003, p3);
            if (!p3[1]) cpu_rd(10'h003, p3);                    // (each read toggles bit 1 after)
            @(negedge clk); cs = 1'b1; wr_en = 1'b0; adr = 10'h005; #1 lo = rdat;
            adr = 10'h006; #1 hi = rdat; @(negedge clk); cs = 1'b0;
            check("$1805/$1806: the left sample", {hi, lo}, cd_left);
            // Fader on the CD audio, fast: the volume steps down every 819 clocks
            cpu_wr(10'h00F, 8'h0C);
            repeat (819 * 10 + 5) @(posedge clk);
            check("fader: about 10 steps down", (dut.r_fvol <= 17'h10000 - 9) && (dut.r_fvol >= 17'h10000 - 11), 1'b1);
            cpu_wr(10'h00F, 8'h00);
            @(posedge clk); @(posedge clk);
            check("fader: off is full volume", dut.r_fvol, 17'h10000);
        end
        run('{8'hDA, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h00, "pause");
        check("pause: paused", play_state, 2'd2);
        repeat (2 * SAMPLE_CLKS) @(posedge clk);
        check("pause: silent", {cd_left, cd_right}, 32'd0);
        run('{8'hDD, 8'h0A, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 10, b, 8'h00, "DD paused");
        check("DD paused: state", b[0], 8'h02);

        // 8. Play LBA 401 to 404 in interrupt mode: done at the end, then stopped
        run('{8'hD8, 8'h01, 8'h00, 8'h00, 8'h01, 8'h91, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h00, "D8 play LBA 401");
        run('{8'hD9, 8'h02, 8'h00, 8'h00, 8'h01, 8'h94, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h00, "D9 to LBA 404, interrupt");
        cpu_rd(10'h003, p3); check("D9: done clear at bus free", p3[5], 1'b0);
        repeat (6 * FRAME_CLKS) @(posedge clk);
        check("interrupt mode: stopped", play_state, 2'd3);
        cpu_rd(10'h003, p3); check("interrupt mode: done set at the end", p3[5], 1'b1);
        // A track-mode start: track 2's start
        run('{8'hD8, 8'h00, 8'h02, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h80}, 0, b, 8'h00, "D8 track 2, paused");
        check("D8 track 2: paused at its start", {30'(play_lba), play_state}, {30'd150, 2'd2});
        // An MSF-mode start: 00:07:25 is LBA 400
        run('{8'hD8, 8'h00, 8'h00, 8'h07, 8'h25, 8'h00, 8'h00, 8'h00, 8'h00, 8'h40}, 0, b, 8'h00, "D8 MSF 00:07:25");
        check("D8 MSF: LBA 400", play_lba, 20'd400);

        // 9. RST in the middle of a read
        send_cmd('{8'h08, 8'h00, 8'h00, 8'd160, 8'd4, 8'h00}, "read for RST");
        wait_req(st);
        check("RST: data in", st, PH_DIN);
        cpu_wr(10'h004, 8'h02);
        cpu_rd(10'h000, st); check("RST: bus free", st, 8'h00);
        cpu_rd(10'h003, p3); check("RST: status bits 6:4 clear", p3 & 8'h70, 8'h00);
        cpu_wr(10'h004, 8'h00);
        run('{8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h00, "test unit ready after RST");

        // 10. ADPCM: CPU writes at $0100, read back by the read pointer
        cpu_wr(10'h00D, 8'h80);                                 // Reset
        cpu_wr(10'h008, 8'h00); cpu_wr(10'h009, 8'h01);
        cpu_wr(10'h00D, 8'h03);                                 // Write pointer = $0100
        cpu_wr(10'h00D, 8'h00);
        for (int i = 0; i < 4; i++) begin
            cpu_wr(10'h00A, 8'hA0 + 8'(i));
            cpu_rd(10'h00C, s); check($sformatf("ADPCM write %0d pending", i), s[2], 1'b1);
            do cpu_rd(10'h00C, s); while (s[2]);
        end
        cpu_wr(10'h00D, 8'h0C);                                 // Read pointer = $0100
        cpu_rd(10'h00A, s);                                     // (the old buffer; starts a read)
        for (int i = 0; i < 4; i++) begin
            do cpu_rd(10'h00C, s); while (s[7]);
            cpu_rd(10'h00A, s);
            check($sformatf("ADPCM read %0d", i), s, 8'hA0 + 8'(i));
        end
        // Bit 2 clear: the read pointer is the address - 1
        cpu_wr(10'h00D, 8'h00); cpu_wr(10'h008, 8'h01);
        cpu_wr(10'h00D, 8'h08);
        cpu_rd(10'h00A, s); do cpu_rd(10'h00C, s); while (s[7]);
        cpu_rd(10'h00A, s); check("ADPCM read pointer = address - 1", s, 8'hA0);

        // 11. DMA: sector 150 into the ADPCM RAM at $2000
        cpu_wr(10'h00D, 8'h80);
        cpu_wr(10'h008, 8'h00); cpu_wr(10'h009, 8'h20);
        cpu_wr(10'h00D, 8'h03); cpu_wr(10'h00D, 8'h00);
        cpu_wr(10'h00B, 8'h02);
        send_cmd('{8'h08, 8'h00, 8'h00, 8'd150, 8'd1, 8'h00}, "DMA read");
        begin                                                   // The DMA takes every byte
            int n = 0;
            do begin cpu_rd(10'h000, st); n++; end while (st != PH_STATUS && n < 400000);
        end
        check("DMA: the status phase after the sector", st, PH_STATUS);
        cpu_rd(10'h001, s); check("DMA: status", s, 8'h00);
        ack_cycle(); wait_req(st); ack_cycle(); wait_free();
        cpu_wr(10'h00B, 8'h00);
        cpu_wr(10'h00D, 8'h0C);
        cpu_rd(10'h00A, s);
        bad = 0;
        for (int i = 0; i < 2048; i++) begin
            do cpu_rd(10'h00C, s); while (s[7]);
            cpu_rd(10'h00A, s);
            if (s !== f_byte(150, 16 + i)) bad++;
        end
        check("DMA: 2048 bytes in the ADPCM RAM", bad, 0);

        // 12. Length: 4, held while bit 4 is set; reads count it down, then end
        cpu_wr(10'h00D, 8'h80);
        cpu_wr(10'h008, 8'h04); cpu_wr(10'h009, 8'h00);
        cpu_wr(10'h00D, 8'h10);                                 // Length = 4
        cpu_wr(10'h00D, 8'h0C);                                 // (bit 4 clear: it counts)
        port2_ie = 8'h08; cpu_wr(10'h002, port2_ie);
        cpu_rd(10'h003, p3); check("ADPCM: half (length 4)", p3[3:2], 2'b00);
        for (int i = 0; i < 4; i++) begin
            cpu_rd(10'h00A, s); do cpu_rd(10'h00C, s); while (s[7]);
        end
        cpu_rd(10'h003, p3); check("ADPCM: after 4 reads, half, not end", p3[3:2], 2'b01);
        check("ADPCM: IRQ2 idle before end", irq2_n, 1'b1);
        cpu_rd(10'h00A, s); do cpu_rd(10'h00C, s); while (s[7]);
        cpu_rd(10'h003, p3); check("ADPCM: the fifth read ends it", p3[3:2], 2'b10);
        cpu_rd(10'h00C, s); check("ADPCM: $180C end", s[0], 1'b1);
        check("ADPCM: IRQ2 at end", irq2_n, 1'b0);
        port2_ie = 8'h00; cpu_wr(10'h002, 8'h00);

        // 13. Playback: $77 $77 $00 at 0, length 2, 16 kHz; the nibble 7s climb
        cpu_wr(10'h00D, 8'h80);
        cpu_wr(10'h008, 8'h00); cpu_wr(10'h009, 8'h00);
        cpu_wr(10'h00D, 8'h03); cpu_wr(10'h00D, 8'h00);
        for (int i = 0; i < 3; i++) begin
            cpu_wr(10'h00A, (i < 2) ? 8'h77 : 8'h00);
            do cpu_rd(10'h00C, s); while (s[2]);
        end
        cpu_wr(10'h008, 8'h02); cpu_wr(10'h00D, 8'h10);         // Length = 2
        cpu_wr(10'h008, 8'h00); cpu_wr(10'h00D, 8'h0C);         // Read pointer = 0
        cpu_wr(10'h00E, 8'h0E);                                 // 32 kHz / 2
        check("ADPCM: silent before play", adpcm, 12'sd0);
        cpu_wr(10'h00D, 8'h2C);                                 // Play
        cpu_rd(10'h00C, s); check("ADPCM: playing", s[3], 1'b1);
        repeat (4 * 1400) @(posedge clk);
        // 16 + 18 + 21 + 24 after four 7s (step index 0, 8, 16, 24: 2+4+8+16 eighths)
        check("ADPCM: four nibble-7 samples", adpcm > 12'sd0, 1'b1);
        begin
            int n = 0;
            do begin cpu_rd(10'h00C, s); n++; end while (s[3] && n < 100000);
        end
        check("ADPCM: stops after the length", s[3], 1'b0);
        cpu_rd(10'h003, p3); check("ADPCM: end after playback", p3[3], 1'b1);

        // 14. The disc comes out
        present = 1'b0;
        repeat (4) @(posedge clk);
        run('{8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00}, 0, b, 8'h01, "disc out: test unit ready");
        expect_sense(4'h2, 8'h0B, "disc out");

        $display("tg16_cd_tb: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_cd_tb FAILED");
        $display("PASS");
        $finish;
    end

    initial begin
        #2_000_000_000;
        $fatal(1, "tg16_cd_tb: timeout");
    end
endmodule
`default_nettype wire
