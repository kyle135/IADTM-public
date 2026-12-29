//---------------------------------------------------------------------------------------
// File Name: ps1_memory_card_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: Bench for ps1_memory_card: ps1_io with a pad and a card on each port
//      The bus side sends each byte as a game does and waits for /ACK's interrupt. Every
//      answer is compared with a reference memory for each card: reads, writes and the ID;
//      the flag byte through power-up, a write and a card change; a bad sum, a bad sector,
//      an unknown command, writes cut short, an empty slot; when /ACK comes and how long it
//      lasts; the pad on the same wires between commands; the board's port and o_wr.
//      After each part both memories are read whole through the board's port, so a write
//      that lands anywhere else is seen. +SEED=n picks the random sectors and data.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_memory_card_tb;

    logic        clk, rst_n;
    logic        sel, we, re, ack, irq;
    logic [ 4:2] adr;
    logic [31:0] wdat, rdat;
    logic [ 3:0] be;
    logic [ 1:0] att_n, sck, cmd, pad_dat, pad_ack_n, card_dat, card_ack_n;
    logic [15:0] btn [0:1];
    logic [ 1:0] present, wr, b_we;
    logic [15:0] b_adr, b_wdat;
    logic [15:0] b_rdat [0:1];
    logic [ 9:0] wr_sector [0:1];
    logic [1023:0] wrote [0:1], ref_wrote [0:1];   // Sectors written, as o_wr said, and as they were
    int          checks, errors;

    always #5 clk = ~clk;

    ps1_io u_io (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( sel ), .i_adr ( adr ), .i_wdat ( wdat ), .i_byte_en ( be ), .i_we ( we ), .i_re ( re ),
        .o_rdat ( rdat ), .o_ack ( ack ),
        .o_ctl1_cmd ( cmd[0] ), .i_ctl1_dat ( pad_dat[0] & card_dat[0] ), .o_ctl1_att_n ( att_n[0] ),
        .o_ctl1_clk ( sck[0] ), .i_ctl1_ack_n ( pad_ack_n[0] & card_ack_n[0] ),
        .o_ctl2_cmd ( cmd[1] ), .i_ctl2_dat ( pad_dat[1] & card_dat[1] ), .o_ctl2_att_n ( att_n[1] ),
        .o_ctl2_clk ( sck[1] ), .i_ctl2_ack_n ( pad_ack_n[1] & card_ack_n[1] ),
        .o_sio1_tx ( ), .i_sio1_rx ( 1'b1 ), .o_irq_pad ( irq ), .o_irq_sio1 ( ));

    for (genvar g = 0; g < 2; g++) begin : g_port
        ps1_digital_pad u_pad (
            .i_clk ( clk ), .i_rst_n ( rst_n ), .i_present ( 1'b1 ), .i_buttons ( btn[g] ),
            .i_att_n ( att_n[g] ), .i_sck ( sck[g] ), .i_cmd ( cmd[g] ),
            .o_dat ( pad_dat[g] ), .o_ack_n ( pad_ack_n[g] ));
        ps1_memory_card u_card (
            .i_clk ( clk ), .i_rst_n ( rst_n ), .i_present ( present[g] ),
            .i_att_n ( att_n[g] ), .i_sck ( sck[g] ), .i_cmd ( cmd[g] ),
            .o_dat ( card_dat[g] ), .o_ack_n ( card_ack_n[g] ),
            .i_b_adr ( b_adr ), .i_b_we ( b_we[g] ), .i_b_wdat ( b_wdat ), .o_b_rdat ( b_rdat[g] ),
            .o_wr ( wr[g] ), .o_wr_sector ( wr_sector[g] ));
        always @(posedge clk) if (wr[g]) wrote[g][wr_sector[g]] <= 1'b1;
    end

    // The lines: when a byte's last rising edge came, when /ACK fell and how long it was low.
    // Pad and card never drive together, and a port not selected stays quiet
    int          cycle, t_rise, ack_after, ack_len, n_ack, clash;
    logic        sck_q, ack_q;
    logic [ 1:0] att_q;
    wire         w_ack_n = &{pad_ack_n, card_ack_n};
    always @(posedge clk) if (rst_n) begin
        cycle <= cycle + 1;
        sck_q <= sck[0];
        ack_q <= w_ack_n;
        if (!sck_q && sck[0]) t_rise <= cycle;
        if (ack_q && !w_ack_n) begin ack_after <= cycle - t_rise; ack_len <= 1; n_ack <= n_ack + 1; end
        else if (!w_ack_n) ack_len <= ack_len + 1;
        for (int g = 0; g < 2; g++) begin
            if ((!pad_dat[g] || !pad_ack_n[g]) && (!card_dat[g] || !card_ack_n[g])) clash <= clash + 1;
            if (att_n[g] && att_q[g] && !(card_dat[g] && card_ack_n[g])) clash <= clash + 1;
        end
        att_q <= att_n;
    end

    task automatic check(input string what, input logic [31:0] got, input logic [31:0] want);
        checks++;
        if (got !== want) begin
            errors++;
            if (errors < 40) $display("FAIL: %s: %h, expected %h", what, got, want);
        end
    endtask

    task automatic access(input logic [7:0] off, input logic w, input logic [3:0] lanes,
                          input logic [31:0] d, output logic [31:0] q);
        @(negedge clk);
        sel = 1'b1; adr = off[4:2]; be = lanes; wdat = d; we = w; re = !w;
        do @(negedge clk); while (!ack);
        q = rdat;
        sel = 1'b0; we = 1'b0; re = 1'b0;
        @(negedge clk);
    endtask
    task automatic wr16(input logic [7:0] off, input logic [15:0] d);
        logic [31:0] q;
        access(off, 1'b1, off[1] ? 4'b1100 : 4'b0011, {d, d}, q);
    endtask

    // One byte, and what /ACK did. The interrupt is looked for as long as a BIOS would wait
    // for the late one of a read
    logic [15:0] ctrl;
    task automatic xfer(input logic [7:0] d, output logic [7:0] r, output logic acked, input int limit);
        logic [31:0] q;
        access(8'h40, 1'b1, 4'b0001, {4{d}}, q);
        do access(8'h44, 1'b0, 4'hF, '0, q); while (!q[1]);
        access(8'h40, 1'b0, 4'b0001, '0, q);
        r = q[7:0];
        for (int n = 0; n < limit && !irq; n++) @(posedge clk);
        acked = irq;
        while (!w_ack_n) @(posedge clk);
        repeat (4) @(posedge clk);
        wr16(8'h4A, ctrl | 16'h0010);
    endtask

    // A byte whose answer and /ACK are known; late: the byte with a read's extra delay
    task automatic swap(input string what, input logic [7:0] d, input logic [7:0] want, input logic want_ack,
                        input logic late = 1'b0);
        logic [7:0] r;
        logic       a;
        xfer(d, r, a, late ? 40000 : 1500);
        check(what, 32'(r), 32'(want));
        check({what, ", /ACK"}, 32'(a), 32'(want_ack));
        if (want_ack && a) begin
            check({what, ", /ACK's delay"}, 32'(ack_after inside {[(late ? 31470 : 470) : (late ? 31490 : 490)]}), 32'd1);
            check({what, ", /ACK's length"}, 32'(ack_len), 32'd100);
        end
    endtask

    task automatic select(input int port);
        ctrl = port == 1 ? 16'h3003 : 16'h1003;
        wr16(8'h4A, ctrl);
        repeat (300) @(posedge clk);
    endtask
    task automatic release_port;
        ctrl = 16'h0000;
        wr16(8'h4A, 16'h0010);
        repeat ($urandom_range(20, 400)) @(posedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // The reference: each card's bytes, flag and sectors written
    //-----------------------------------------------------------------------------------
    logic [7:0] ref_mem [0:1][0:131071];
    logic       cut = 1'b0;             // A reset takes the sum's /ACK
    logic [1:0] is_new;
    logic [7:0] data [0:127];

    function automatic logic [7:0] flag(input int p);
        return is_new[p] ? 8'h08 : 8'h00;
    endfunction

    task automatic head(input int p, input logic [7:0] op, input logic [15:0] s);
        select(p);
        swap("81", 8'h81, 8'hFF, 1'b1);
        swap("flag", op, flag(p), 1'b1);
        swap("ID1", 8'h00, 8'h5A, 1'b1);
        swap("ID2", 8'h00, 8'h5D, 1'b1);
        swap("MSB", s[15:8], 8'h00, 1'b1);
        swap("LSB", s[7:0], s[15:8], 1'b1);
    endtask

    task automatic read_sector(input int p, input logic [15:0] s);
        logic [7:0] sum, d;
        head(p, 8'h52, s);
        swap("read 5C", 8'h00, 8'h5C, 1'b1, 1'b1);
        swap("read 5D", 8'h00, 8'h5D, 1'b1);
        if (s > 16'h3FF) begin
            swap("bad sector's MSB", 8'h00, 8'hFF, 1'b1);
            swap("bad sector's LSB", 8'h00, 8'hFF, 1'b0);
            swap("then silent", 8'h00, 8'hFF, 1'b0);
        end else begin
            swap("read MSB", 8'h00, s[15:8], 1'b1);
            swap("read LSB", 8'h00, s[7:0], 1'b1);
            sum = s[15:8] ^ s[7:0];
            for (int i = 0; i < 128; i++) begin
                d = ref_mem[p][{s[9:0], 7'(i)}];
                sum ^= d;
                swap("read data", 8'($urandom), d, 1'b1);
            end
            swap("read sum", 8'h00, sum, 1'b1);
            swap("read end", 8'h00, 8'h47, 1'b0);
            swap("then silent", 8'h00, 8'hFF, 1'b0);
        end
        release_port();
    endtask

    // stop: bytes sent before attention is released (138: all). sum_err: XORed into the sum
    task automatic write_sector(input int p, input logic [15:0] s, input logic [7:0] sum_err = 8'h00,
                                input int stop = 138);
        logic [7:0] sum, pre;
        logic       good;
        good = s <= 16'h3FF && sum_err == 8'h00;
        for (int i = 0; i < 128; i++) data[i] = 8'($urandom);
        head(p, 8'h57, s);
        sum = s[15:8] ^ s[7:0];
        pre = s[7:0];
        for (int i = 0; i < 128 && i + 6 < stop; i++) begin
            swap("write data", data[i], pre, 1'b1);
            pre  = data[i];
            sum ^= data[i];
        end
        if (stop > 134) begin
            swap("write sum", sum ^ sum_err, pre, !cut);
            if (good) begin
                for (int i = 0; i < 128; i++) ref_mem[p][{s[9:0], 7'(i)}] = data[i];
                is_new[p]   = 1'b0;
                ref_wrote[p][s[9:0]] = 1'b1;
            end
        end
        if (stop > 135) swap("write 5C", 8'h00, 8'h5C, 1'b1);
        if (stop > 136) swap("write 5D", 8'h00, 8'h5D, 1'b1);
        if (stop > 137) begin
            swap("write end", 8'h00, s > 16'h3FF ? 8'hFF : good ? 8'h47 : 8'h4E, 1'b0);
            swap("then silent", 8'h00, 8'hFF, 1'b0);
        end
        release_port();
    endtask

    task automatic get_id(input int p);
        head(p, 8'h53, 16'h0000);
        swap("ID 5C", 8'h00, 8'h5C, 1'b1);
        swap("ID 5D", 8'h00, 8'h5D, 1'b1);
        swap("ID 04", 8'h00, 8'h04, 1'b1);
        swap("ID 00", 8'h00, 8'h00, 1'b1);
        swap("ID 00", 8'h00, 8'h00, 1'b1);
        swap("ID 80", 8'h00, 8'h80, 1'b0);
        swap("then silent", 8'h00, 8'hFF, 1'b0);
        release_port();
    endtask

    // The pad's scan: its /ACK comes sooner than the card's, so swap's times don't apply
    task automatic scan(input int p);
        logic [7:0] b [0:4];
        logic [4:0] a;
        btn[p] = 16'($urandom);
        repeat (2) @(posedge clk);
        select(p);
        for (int i = 0; i < 5; i++) xfer(i == 0 ? 8'h01 : i == 1 ? 8'h42 : 8'h00, b[i], a[i], 1500);
        check("pad ID", {8'd0, b[0], b[2], b[1]}, 32'h00FF_5A41);
        check("pad buttons", {16'd0, ~b[4], ~b[3]}, {16'd0, btn[p]});
        check("pad /ACK", 32'(a), 32'h0F);
        release_port();
    endtask

    // Both memories through the board's port, and the sectors o_wr named since the last time
    task automatic compare(input string what);
        int bad;
        bad = 0;
        for (int w = 0; w < 65536; w++) begin
            @(negedge clk);
            b_adr = 16'(w);
            @(negedge clk);
            for (int p = 0; p < 2; p++)
                if (b_rdat[p] !== {ref_mem[p][2 * w], ref_mem[p][2 * w + 1]}) bad++;
        end
        check({what, ": words that differ"}, 32'(bad), 32'd0);
        for (int p = 0; p < 2; p++) begin
            check({what, ": the sectors o_wr names"}, 32'(wrote[p] == ref_wrote[p]), 32'd1);
            @(negedge clk); wrote[p] = '0; ref_wrote[p] = '0;
        end
    endtask

    int seed, p, n0;
    logic [7:0] x;
    logic       a0;
    initial begin
        clk = 1'b0; rst_n = 1'b0; sel = 1'b0; we = 1'b0; re = 1'b0; adr = '0; be = '0; wdat = '0;
        checks = 0; errors = 0; cycle = 0; t_rise = 0; ack_after = 0; ack_len = 0; n_ack = 0; clash = 0;
        sck_q = 1'b1; ack_q = 1'b1; att_q = 2'b11; ctrl = '0;
        btn[0] = '0; btn[1] = '0; present = 2'b11; b_we = '0; b_adr = '0; b_wdat = '0;
        is_new = 2'b11;
        for (int g = 0; g < 2; g++) begin wrote[g] = '0; ref_wrote[g] = '0; end
        if (!$value$plusargs("SEED=%d", seed)) seed = 1;
        void'($urandom(seed));
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        wr16(8'h48, 16'h000D);
        wr16(8'h4E, 16'h0088);

        // The board loads both cards
        for (int w = 0; w < 65536; w++)
            for (int g = 0; g < 2; g++) begin
                @(negedge clk);
                b_adr = 16'(w); b_wdat = 16'($urandom); b_we = 2'(1 << g);
                {ref_mem[g][2 * w], ref_mem[g][2 * w + 1]} = b_wdat;
            end
        @(negedge clk); b_we = '0;
        compare("loaded");

        // New cards: the flag stays through reads and the ID, and goes with a write
        read_sector(0, 16'h0000);
        read_sector(1, 16'h03FF);
        get_id(0);
        write_sector(0, 16'h003F);
        read_sector(0, 16'h003F);
        get_id(1);
        compare("first write");

        // Each address bit, and random sectors, with the pads scanned between
        for (int i = 0; i < 10; i++) begin
            write_sector(i % 2, 16'(1 << i));
            scan(i % 2);
            read_sector(i % 2, 16'(1 << i));
        end
        for (int i = 0; i < 12; i++) begin
            p = int'($urandom_range(1));
            if ($urandom_range(1) == 1) write_sector(p, 16'($urandom_range(1023)));
            else                        read_sector(p, 16'($urandom_range(1023)));
            scan(int'($urandom_range(1)));
        end
        compare("random sectors");

        // What must change nothing: bad sums and sectors, writes cut short
        present = 2'b00; repeat (10) @(posedge clk); present = 2'b11; is_new = 2'b11;
        repeat (10) @(posedge clk);
        write_sector(0, 16'h0123, 8'h01);
        write_sector(1, 16'h0123, 8'h80);
        write_sector(0, 16'h0400);
        write_sector(1, 16'h8001);
        write_sector(0, 16'h0155, 8'h00, 6);
        write_sector(1, 16'h0155, 8'h00, 70);
        write_sector(0, 16'h0155, 8'h00, 134);
        read_sector(0, 16'h0400);
        read_sector(1, 16'hFFFF);
        read_sector(0, 16'h0155);
        compare("refused writes");

        // A write whose port is let go right after its sum is kept
        write_sector(1, 16'h02AA, 8'h00, 135);
        read_sector(1, 16'h02AA);
        compare("let go after the sum");

        // Unknown commands: the flag, no /ACK, then silence; a pad's address is not the card's
        for (int i = 0; i < 6; i++) begin
            x = i == 0 ? 8'h42 : i == 1 ? 8'h51 : i == 2 ? 8'h54 : i == 3 ? 8'h00 : 8'($urandom);
            if (x inside {8'h52, 8'h53, 8'h57}) x = 8'hFF;
            select(i % 2);
            swap("81", 8'h81, 8'hFF, 1'b1);
            swap("unknown command", x, flag(i % 2), 1'b0);
            swap("then silent", 8'h00, 8'hFF, 1'b0);
            release_port();
        end
        select(0);
        swap("82", 8'h82, 8'hFF, 1'b0);
        swap("82 52", 8'h52, 8'hFF, 1'b0);
        release_port();

        // An empty slot next to a full one, then the card back: a new card, contents kept
        present = 2'b10; is_new[0] = 1'b1;
        select(0);
        swap("no card", 8'h81, 8'hFF, 1'b0);
        swap("no card 52", 8'h52, 8'hFF, 1'b0);
        release_port();
        scan(0);
        read_sector(1, 16'h02AA);
        present = 2'b11;
        repeat (10) @(posedge clk);
        read_sector(0, 16'h003F);

        // Pulled out in the middle of a read
        select(0);
        swap("81", 8'h81, 8'hFF, 1'b1);
        swap("flag", 8'h52, flag(0), 1'b1);
        present = 2'b10; repeat (10) @(posedge clk); present = 2'b11;
        swap("pulled out", 8'h00, 8'hFF, 1'b0);
        release_port();

        // A sector the board changes is what the console reads
        for (int i = 0; i < 64; i++) begin
            @(negedge clk);
            b_adr = {10'h2C5, 6'(i)}; b_wdat = 16'($urandom); b_we = 2'b01;
            {ref_mem[0][{b_adr, 1'b0}], ref_mem[0][{b_adr, 1'b1}]} = b_wdat;
        end
        @(negedge clk); b_we = '0;
        read_sector(0, 16'h02C5);

        // The console's reset: a new card to it, its contents kept; and one in the middle of a
        // sector's 128 clocks from the buffer to the memory does not cut it short
        n0 = n_ack;
        rst_n = 1'b0; repeat (5) @(posedge clk); rst_n = 1'b1; is_new = 2'b11;
        wr16(8'h48, 16'h000D);
        wr16(8'h4E, 16'h0088);
        read_sector(1, 16'h02AA);
        write_sector(1, 16'h0000);
        get_id(1);
        compare("after a reset");
        cut = 1'b1;
        fork
            write_sector(1, 16'h0177, 8'h00, 135);
            begin
                wait (wr[1]); repeat (20) @(negedge clk);
                force g_port[1].u_card.i_rst_n = 1'b0; repeat (3) @(negedge clk);
                release g_port[1].u_card.i_rst_n;
            end
        join
        compare("a reset inside a sector's copy");
        check("something was acknowledged", 32'(n_ack > n0), 32'd1);

        check("lines driven out of turn", 32'(clash), 32'd0);
        if (errors == 0) $display("PASS: ps1_memory_card_tb: seed %0d, %0d checks", seed, checks);
        else             $display("FAIL: ps1_memory_card_tb: seed %0d, %0d of %0d checks", seed, errors, checks);
        if (errors != 0) $fatal(1);
        $finish;
    end

    initial begin #2s; $fatal(1, "FAIL: ps1_memory_card_tb: timeout"); end

endmodule : ps1_memory_card_tb
`default_nettype wire
