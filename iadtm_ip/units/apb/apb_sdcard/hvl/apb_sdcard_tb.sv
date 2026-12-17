// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  apb_sdcard_tb.sv - APB register smoke test + protocol-level regression for apb_sdcard.
//  Section 1 exercises the APB register interface (reset, write/read-back, buffer window,
//  a no-response command) without any card attached. Section 2 attaches a minimal SD-card
//  protocol model (below) that frames real R48/R136 responses (with correctly-computed
//  CRC7) and plays both sides of a 4-bit-mode data block transfer (with CRC16). The card
//  also holds DAT0 low after R1b commands (CMD7/12/38) so the core's busy wait is
//  checked. Together these exercise command/response framing and the data engine.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module apb_sdcard_tb;
    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 8;
    localparam int I = 7;

    localparam logic [A-1:0] ADDR_ARG    = 'h00;
    localparam logic [A-1:0] ADDR_CMD    = 'h04;
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;
    localparam logic [A-1:0] ADDR_CLKDIV = 'h0C;
    localparam logic [A-1:0] ADDR_STATUS = 'h10;
    localparam logic [A-1:0] ADDR_RESP0  = 'h14;
    localparam logic [A-1:0] ADDR_RESP1  = 'h18;
    localparam logic [A-1:0] ADDR_RESP2  = 'h1C;
    localparam logic [A-1:0] ADDR_RESP3  = 'h20;
    localparam logic [A-1:0] ADDR_DATA   = 'h24;
    localparam logic [A-1:0] ADDR_BUFPTR = 'h28;
    localparam logic [A-1:0] ADDR_IRQ    = 'h2C;

    logic               pclk, presetn;
    logic [A-1:0]       paddr;
    logic [2:0]         pprot;
    logic [O-1:0]       pselx;
    logic               penable, pwrite;
    logic [D-1:0]       pwdata;
    logic [(D/8)-1:0]   pstrb;
    logic               pready;
    logic [D-1:0]       prdata;
    logic               pslverr;

    wire                sd_clk;
    tri                 sd_cmd;
    tri  [3:0]          sd_dat;
    logic               sd_cd;
    wire                irq;

    int pass_count = 0, fail_count = 0;

    apb_sdcard #(.D(D), .A(A), .O(O), .I(I)) dut (
        .i_pclk(pclk), .i_presetn(presetn),
        .i_paddr(paddr), .i_pprot(pprot), .i_pselx(pselx), .i_penable(penable),
        .i_pwrite(pwrite), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr),
        .o_sd_clk(sd_clk), .t_sd_cmd(sd_cmd), .t_sd_dat(sd_dat), .i_sd_cd(sd_cd),
        .o_irq(irq)
    );

    // 100 MHz APB clock
    initial pclk = 1'b0;
    always #5 pclk = ~pclk;

    // Idle the (released) CMD/DAT lines high, as a card / pull-ups would.
    assign sd_cmd = 1'bz;
    assign sd_dat = 4'bzzzz;
    pullup(sd_cmd);
    pullup pu_dat [3:0] (sd_dat);

    //-------------------------------------------------------------------------------
    // Minimal SD-card protocol model.
    //
    // Not a full card: only the command indices used by this regression (CMD8, CMD2,
    // CMD17, CMD24) get a canned response, decoded purely from the framed command
    // index since real SD data-presence is implied by the command itself. CRC7/CRC16
    // are real (same polynomials/bit ranges as sd_sdio_core), so this exercises the
    // DUT's actual CRC checking rather than bypassing it.
    //-------------------------------------------------------------------------------
    logic card_cmd_oe = 1'b0, card_cmd_drv = 1'b1;
    logic card_dat_oe = 1'b0;
    logic [3:0] card_dat_drv = 4'hF;
    logic card_busy = 1'b0;          // card is holding DAT0 low after an R1b command
    int   card_busy_clks = 0;        // SD_CLKs the card holds DAT0 low after CMD7/12/38
    logic card_resp_busy;
    assign sd_cmd = card_cmd_oe ? card_cmd_drv : 1'bz;
    assign sd_dat = card_dat_oe ? card_dat_drv : 4'bzzzz;

    localparam logic [119:0] CARD_CID_PATTERN = 120'h0102_0304_0506_0708_090A_0B0C_0D0E;
    localparam int CARD_BUF_WORDS = 128;
    logic [31:0] card_mem [0:CARD_BUF_WORDS-1];
    initial for (int ci = 0; ci < CARD_BUF_WORDS; ci++) card_mem[ci] = 32'hA5A5_0000 + 32'(ci);

    // Same polynomials sd_sdio_core uses, so our responses/CRC checks are bit-exact.
    function automatic logic [6:0] card_crc7_step(input logic [6:0] c, input logic d);
        logic inv;
        logic [6:0] n;
        inv = d ^ c[6];
        n = {c[5:0], 1'b0};
        n[0] = inv;
        n[3] = n[3] ^ inv;
        card_crc7_step = n;
    endfunction

    function automatic logic [15:0] card_crc16_step(input logic [15:0] c, input logic d);
        logic inv;
        logic [15:0] n;
        inv = d ^ c[15];
        n = {c[14:0], 1'b0};
        n[0]  = n[0]  ^ inv;
        n[5]  = n[5]  ^ inv;
        n[12] = n[12] ^ inv;
        card_crc16_step = n;
    endfunction

    // CRC7 over a 48-bit response frame's bits [47:8] (start+transmission+index+content).
    function automatic logic [6:0] resp_crc7_48(input logic [5:0] idx, input logic [31:0] content);
        logic [39:0] frame40;
        logic [6:0] c;
        frame40 = {1'b0, 1'b0, idx, content};   // start=0, transmission(card->host)=0
        c = 7'd0;
        for (int k = 39; k >= 0; k--) c = card_crc7_step(c, frame40[k]);
        resp_crc7_48 = c;
    endfunction

    // CRC7 over a 136-bit (R2) response's content field only (bits [127:8] = 120-bit CID).
    function automatic logic [6:0] resp_crc7_136(input logic [119:0] cid);
        logic [6:0] c;
        c = 7'd0;
        for (int k = 119; k >= 0; k--) c = card_crc7_step(c, cid[k]);
        resp_crc7_136 = c;
    endfunction

    logic [47:0]  card_cmd_frame;
    logic [5:0]   card_cmd_index;
    logic [31:0]  card_cmd_arg;
    int           card_resp_len;
    logic [31:0]  card_resp_content;
    logic         card_do_data, card_do_write;
    logic [15:0]  card_crc16    [0:3];
    logic [15:0]  card_crc16_rx [0:3];

    initial begin : CARD_MODEL
        forever begin
            card_cmd_oe = 1'b0;
            card_dat_oe = 1'b0;

            // Wait for the host to drive a start bit, then collect the remaining 47 bits.
            @(posedge sd_clk);
            while (sd_cmd !== 1'b0) @(posedge sd_clk);
            begin
                logic [46:0] rest;
                rest = 47'd0;
                for (int k = 0; k < 47; k++) begin
                    @(posedge sd_clk);
                    rest = {rest[45:0], sd_cmd};
                end
                card_cmd_frame = {1'b0, rest};
            end
            card_cmd_index = card_cmd_frame[45:40];
            card_cmd_arg   = card_cmd_frame[39:8];

            card_do_data  = 1'b0;
            card_do_write = 1'b0;
            card_resp_busy = 1'b0;
            card_resp_content = 32'h0000_0000;
            unique case (card_cmd_index)
                6'd8:  card_resp_content = card_cmd_arg;   // SEND_IF_COND: echo pattern/voltage
                6'd7, 6'd12, 6'd38: begin                  // R1b: busy follows the response
                    card_resp_content = 32'h0000_0700;
                    card_resp_busy    = 1'b1;
                end
                6'd24: begin card_do_data = 1'b1; card_do_write = 1'b1; end  // WRITE_BLOCK
                6'd17: begin card_do_data = 1'b1; card_do_write = 1'b0; end  // READ_BLOCK
                default: ;
            endcase
            card_resp_len = (card_cmd_index == 6'd2) ? 136 : 48;

            // Turnaround gap, then drive the response frame MSB-first (set up on
            // falling edges so the DUT samples correctly on the following rising edge).
            repeat (3) @(negedge sd_clk);
            card_cmd_oe = 1'b1;
            if (card_resp_len == 136) begin
                logic [6:0]   crc;
                logic [135:0] frame;
                crc   = resp_crc7_136(CARD_CID_PATTERN);
                frame = {1'b0, 1'b0, 6'h3F, CARD_CID_PATTERN, crc, 1'b1};
                for (int b = 135; b >= 0; b--) begin
                    @(negedge sd_clk);
                    card_cmd_drv = frame[b];
                end
            end else begin
                logic [6:0]  crc;
                logic [47:0] frame;
                crc   = resp_crc7_48(card_cmd_index, card_resp_content);
                frame = {1'b0, 1'b0, card_cmd_index, card_resp_content, crc, 1'b1};
                for (int b = 47; b >= 0; b--) begin
                    @(negedge sd_clk);
                    card_cmd_drv = frame[b];
                end
            end
            @(negedge sd_clk);
            card_cmd_oe = 1'b0;

            if (card_resp_busy && card_busy_clks > 0) begin
                card_dat_drv = 4'hE;                      // DAT0 low = busy
                card_dat_oe  = 1'b1;
                card_busy    = 1'b1;
                repeat (card_busy_clks) @(negedge sd_clk);
                card_dat_oe  = 1'b0;                      // released: pull-ups take DAT0 high
                card_busy    = 1'b0;
            end

            if (card_do_data && card_do_write) begin
                // WRITE_BLOCK: receive 512 bytes (1024 nibbles, 4-bit mode) + per-lane CRC16.
                logic [3:0] nib;
                int         waddr, wcnt;
                logic [31:0] wacc;
                for (int li = 0; li < 4; li++) card_crc16[li] = 16'd0;
                waddr = 0; wcnt = 0; wacc = 32'd0;

                @(posedge sd_clk);
                while (sd_dat[0] !== 1'b0) @(posedge sd_clk);   // start bit

                for (int e = 0; e < 1024; e++) begin
                    @(posedge sd_clk);
                    nib = sd_dat;
                    for (int li = 0; li < 4; li++) card_crc16[li] = card_crc16_step(card_crc16[li], nib[li]);
                    wacc = {wacc[27:0], nib};
                    if (wcnt == 7) begin card_mem[waddr] = wacc; waddr++; wcnt = 0; end
                    else wcnt++;
                end
                for (int li = 0; li < 4; li++) card_crc16_rx[li] = 16'd0;
                for (int b = 0; b < 16; b++) begin
                    @(posedge sd_clk);
                    for (int li = 0; li < 4; li++) card_crc16_rx[li] = {card_crc16_rx[li][14:0], sd_dat[li]};
                end

                // CRC-status token on DAT0 ("010" = accepted) then a real busy hold.
                card_dat_oe = 1'b1;
                @(negedge sd_clk); card_dat_drv = 4'b1110;   // token start bit
                @(negedge sd_clk); card_dat_drv = 4'b1110;   // status b2
                @(negedge sd_clk); card_dat_drv = 4'b1111;   // status b1
                @(negedge sd_clk); card_dat_drv = 4'b1110;   // status b0  -> "010"
                @(negedge sd_clk); card_dat_drv = 4'b1111;   // end bit
                repeat (10) begin @(negedge sd_clk); card_dat_drv = 4'b1110; end  // DAT0 busy
                @(negedge sd_clk);
                card_dat_oe = 1'b0;
            end
            else if (card_do_data && !card_do_write) begin
                // READ_BLOCK: transmit the 512-byte card_mem block + per-lane CRC16.
                logic [3:0]  nib;
                int          raddr, rcnt;
                logic [31:0] racc;
                for (int li = 0; li < 4; li++) card_crc16[li] = 16'd0;
                raddr = 0; rcnt = 0; racc = card_mem[0];

                repeat (3) @(negedge sd_clk);
                card_dat_drv = 4'hF;                      // idle high until the start bit
                card_dat_oe = 1'b1;
                @(negedge sd_clk); card_dat_drv = 4'h0;   // start bit

                for (int e = 0; e < 1024; e++) begin
                    @(negedge sd_clk);
                    nib = racc[31:28];
                    racc = {racc[27:0], 4'h0};
                    for (int li = 0; li < 4; li++) card_crc16[li] = card_crc16_step(card_crc16[li], nib[li]);
                    card_dat_drv = nib;
                    if (rcnt == 7) begin
                        raddr++; if (raddr < CARD_BUF_WORDS) racc = card_mem[raddr];
                        rcnt = 0;
                    end else rcnt++;
                end
                for (int b = 0; b < 16; b++) begin
                    @(negedge sd_clk);
                    for (int li = 0; li < 4; li++) begin
                        card_dat_drv[li] = card_crc16[li][15];
                        card_crc16[li]   = {card_crc16[li][14:0], 1'b0};
                    end
                end
                @(negedge sd_clk);
                card_dat_oe = 1'b0;
            end
        end
    end

    task automatic apb_write(input logic [A-1:0] a, input logic [D-1:0] d);
        begin
            @(posedge pclk);
            paddr <= a; pwdata <= d; pwrite <= 1'b1; pselx <= (O'(1) << I);
            penable <= 1'b0; pstrb <= '1;
            @(posedge pclk); penable <= 1'b1;
            @(posedge pclk); penable <= 1'b0; pselx <= '0; pwrite <= 1'b0;
        end
    endtask

    task automatic apb_read(input logic [A-1:0] a, output logic [D-1:0] d);
        begin
            @(posedge pclk);
            paddr <= a; pwrite <= 1'b0; pselx <= (O'(1) << I); penable <= 1'b0;
            @(posedge pclk); penable <= 1'b1;
            @(posedge pclk); d = prdata; penable <= 1'b0; pselx <= '0;
        end
    endtask

    task automatic check(input string name, input logic [D-1:0] got, exp);
        begin
            if (got === exp) begin pass_count++; $display("[PASS] %s = 0x%08x", name, got); end
            else begin fail_count++; $display("[FAIL] %s = 0x%08x (exp 0x%08x)", name, got, exp); end
        end
    endtask

    task automatic wait_cmd_idle;
        logic [D-1:0] s;
        begin
            s = 32'h1;
            while (s[0] === 1'b1) apb_read(ADDR_STATUS, s);
        end
    endtask

    task automatic issue_cmd(input logic [31:0] arg, input logic [5:0] index, input logic [1:0] resp_type,
                              input logic data_present, input logic data_write);
        begin
            apb_write(ADDR_ARG, arg);
            apb_write(ADDR_CMD, {22'd0, data_write, data_present, resp_type, index});
            apb_write(ADDR_CTRL, 32'h0000_0007);   // clk_en + bus_width4 + start
            wait_cmd_idle();
        end
    endtask

    // R1b command: the card holds DAT0 low for `clks` SD_CLKs after the response. The core
    // must report busy/dat0_busy for the whole hold and finish only after the release.
    task automatic r1b_cmd(input logic [5:0] index, input int clks);
        logic [D-1:0] s;
        begin
            card_busy_clks = clks;
            apb_write(ADDR_ARG, 32'h0001_0000);
            apb_write(ADDR_CMD, {22'd0, 1'b0, 1'b0, 2'd3, index});
            apb_write(ADDR_CTRL, 32'h0000_0007);   // clk_en + bus_width4 + start
            wait (card_busy === 1'b1);
            repeat (10) @(posedge sd_clk);
            apb_read(ADDR_STATUS, s);
            check($sformatf("CMD%0d busy while DAT0 held", index),      s[0], 1'b1);
            check($sformatf("CMD%0d dat0_busy while DAT0 held", index), s[4], 1'b1);
            wait_cmd_idle();
            check($sformatf("CMD%0d done only after DAT0 release", index), {31'd0, card_busy}, 32'd0);
            apb_read(ADDR_STATUS, s);
            check($sformatf("CMD%0d cmd_crc_err", index), s[1], 1'b0);
            check($sformatf("CMD%0d cmd_timeout", index), s[2], 1'b0);
            check($sformatf("CMD%0d dat0_busy cleared", index), s[4], 1'b0);
            apb_write(ADDR_IRQ, 32'h0000_0001);
        end
    endtask

    logic [D-1:0] rd;
    initial begin
        presetn = 1'b0; paddr='0; pprot='0; pselx='0; penable=0; pwrite=0; pwdata='0; pstrb='0;
        sd_cd = 1'b1;
        repeat (5) @(posedge pclk);
        presetn = 1'b1;
        repeat (2) @(posedge pclk);

        // Register read/write-back
        apb_write(ADDR_ARG, 32'hDEAD_BEEF);
        apb_read (ADDR_ARG, rd);   check("ARG", rd, 32'hDEAD_BEEF);
        apb_write(ADDR_CLKDIV, 32'h0000_0002);
        apb_read (ADDR_CLKDIV, rd); check("CLKDIV", rd, 32'h0000_0002);

        // Buffer window auto-increment
        apb_write(ADDR_BUFPTR, 32'd0);
        apb_write(ADDR_DATA, 32'h1111_0000);
        apb_write(ADDR_DATA, 32'h2222_1111);
        apb_write(ADDR_BUFPTR, 32'd0);
        apb_read (ADDR_DATA, rd);  check("DATA[0]", rd, 32'h1111_0000);
        apb_read (ADDR_DATA, rd);  check("DATA[1]", rd, 32'h2222_1111);

        // Issue a no-data command (CMD0, no response) and confirm it returns to idle.
        apb_write(ADDR_CTRL, 32'h0000_0004);          // clk_en=1
        apb_write(ADDR_CMD,  32'h0000_0000);          // index 0, resp none
        apb_write(ADDR_CTRL, 32'h0000_0005);          // clk_en + start

        // Start resets BUFPTR to zero.
        apb_read(ADDR_BUFPTR, rd);
        check("BUFPTR reset on start", rd, 32'h0000_0000);

        repeat (2000) @(posedge pclk);
        apb_read(ADDR_STATUS, rd);
        check("STATUS.busy cleared", rd[0], 1'b0);

        // Transaction completion latches IRQ pending; W1C clears it.
        apb_read(ADDR_IRQ, rd);
        check("IRQ pending set", rd[0], 1'b1);
        apb_write(ADDR_IRQ, 32'h0000_0001);
        apb_read(ADDR_IRQ, rd);
        check("IRQ pending clear", rd[0], 1'b0);

        //-----------------------------------------------------------------------
        // Protocol-level regression against the SD-card model above: real R48/R136
        // responses with CRC7, and a full 4-bit-mode data block (CRC16) each way.
        //-----------------------------------------------------------------------
        apb_write(ADDR_CLKDIV, 32'h0000_0000);   // fastest SD_CLK for sim speed

        // CMD8 (SEND_IF_COND): R48, card echoes the argument back. Expected RESP content
        // is derived with the same frame/CRC construction the card model uses to drive it,
        // so the comparison is exact (o_resp[127:0] = {80'd0, frame[47:0]} for 48-bit resp).
        issue_cmd(32'h0000_01AA, 6'd8, 2'd1, 1'b0, 1'b0);
        apb_read(ADDR_STATUS, rd);
        check("CMD8 cmd_crc_err", rd[1], 1'b0);
        check("CMD8 cmd_timeout", rd[2], 1'b0);
        begin
            logic [6:0]  exp_crc;
            logic [47:0] exp_frame;
            exp_crc   = resp_crc7_48(6'd8, 32'h0000_01AA);
            exp_frame = {1'b0, 1'b0, 6'd8, 32'h0000_01AA, exp_crc, 1'b1};
            apb_read(ADDR_RESP0, rd); check("CMD8 RESP0", rd, exp_frame[31:0]);
            apb_read(ADDR_RESP1, rd); check("CMD8 RESP1", rd, {16'd0, exp_frame[47:32]});
        end
        apb_write(ADDR_IRQ, 32'h0000_0001);

        // CMD2 (ALL_SEND_CID): R136, exercises the CRC7 fix over the 120-bit content.
        // o_resp[127:0] = {CID[119:0], crc7[6:0], stop} exactly (no zero padding needed).
        issue_cmd(32'h0000_0000, 6'd2, 2'd2, 1'b0, 1'b0);
        apb_read(ADDR_STATUS, rd);
        check("CMD2 cmd_crc_err", rd[1], 1'b0);
        begin
            logic [6:0]   exp_crc;
            logic [127:0] exp_resp;
            exp_crc  = resp_crc7_136(CARD_CID_PATTERN);
            exp_resp = {CARD_CID_PATTERN, exp_crc, 1'b1};
            apb_read(ADDR_RESP0, rd); check("CMD2 RESP0", rd, exp_resp[31:0]);
            apb_read(ADDR_RESP1, rd); check("CMD2 RESP1", rd, exp_resp[63:32]);
            apb_read(ADDR_RESP2, rd); check("CMD2 RESP2", rd, exp_resp[95:64]);
            apb_read(ADDR_RESP3, rd); check("CMD2 RESP3", rd, exp_resp[127:96]);
        end
        apb_write(ADDR_IRQ, 32'h0000_0001);

        // CMD24 (WRITE_BLOCK): fill the buffer with a known pattern, write it to the card.
        apb_write(ADDR_BUFPTR, 32'd0);
        for (int i = 0; i < CARD_BUF_WORDS; i++) apb_write(ADDR_DATA, 32'h5A5A_0000 + 32'(i));
        apb_write(ADDR_BUFPTR, 32'd0);
        issue_cmd(32'h0000_0000, 6'd24, 2'd1, 1'b1, 1'b1);
        apb_read(ADDR_STATUS, rd);
        check("CMD24 cmd_crc_err", rd[1], 1'b0);
        check("CMD24 dat_crc_err", rd[3], 1'b0);
        begin
            int mismatches;
            mismatches = 0;
            for (int i = 0; i < CARD_BUF_WORDS; i++)
                if (card_mem[i] !== (32'h5A5A_0000 + 32'(i))) mismatches++;
            check("CMD24 card_mem matches pattern", 32'(mismatches), 32'd0);
        end
        apb_write(ADDR_IRQ, 32'h0000_0001);

        // CMD17 (READ_BLOCK): card streams its (now-updated) block back; verify readback.
        apb_write(ADDR_BUFPTR, 32'd0);
        issue_cmd(32'h0000_0000, 6'd17, 2'd1, 1'b1, 1'b0);
        apb_read(ADDR_STATUS, rd);
        check("CMD17 cmd_crc_err", rd[1], 1'b0);
        check("CMD17 dat_crc_err", rd[3], 1'b0);
        apb_write(ADDR_BUFPTR, 32'd0);
        begin
            int mismatches;
            mismatches = 0;
            for (int i = 0; i < CARD_BUF_WORDS; i++) begin
                apb_read(ADDR_DATA, rd);
                if (rd !== (32'h5A5A_0000 + 32'(i))) mismatches++;
            end
            check("CMD17 readback matches pattern", 32'(mismatches), 32'd0);
        end
        apb_write(ADDR_IRQ, 32'h0000_0001);

        //-----------------------------------------------------------------------
        // R1b (resp_type = 3): CMD7 / CMD12 / CMD38 hold DAT0 low after the response.
        //-----------------------------------------------------------------------
        r1b_cmd(6'd7,  64);
        r1b_cmd(6'd12, 40);
        r1b_cmd(6'd38, 120);
        begin
            logic [6:0]  exp_crc;
            logic [47:0] exp_frame;
            exp_crc   = resp_crc7_48(6'd38, 32'h0000_0700);
            exp_frame = {1'b0, 1'b0, 6'd38, 32'h0000_0700, exp_crc, 1'b1};
            apb_read(ADDR_RESP0, rd); check("CMD38 RESP0", rd, exp_frame[31:0]);
            apb_read(ADDR_RESP1, rd); check("CMD38 RESP1", rd, {16'd0, exp_frame[47:32]});
        end

        // R1b when the card is not busy: the core still completes.
        card_busy_clks = 0;
        issue_cmd(32'h0001_0000, 6'd7, 2'd3, 1'b0, 1'b0);
        apb_read(ADDR_STATUS, rd);
        check("CMD7 idle-card cmd_timeout", rd[2], 1'b0);
        check("CMD7 idle-card cmd_crc_err", rd[1], 1'b0);
        apb_write(ADDR_IRQ, 32'h0000_0001);

        // Control: asking for a plain R48 (resp_type = 1) does not wait for the busy.
        card_busy_clks = 64;
        issue_cmd(32'h0001_0000, 6'd7, 2'd1, 1'b0, 1'b0);
        check("CMD7 as R48 completes while card busy", {31'd0, card_busy}, 32'd1);
        wait (card_busy === 1'b0);
        apb_write(ADDR_IRQ, 32'h0000_0001);

        $display("[apb_sdcard_tb] pass=%0d fail=%0d", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "apb_sdcard_tb FAILED");
        $finish;
    end

    initial begin
        #2000000 $fatal(1, "apb_sdcard_tb TIMEOUT");
    end
endmodule
`default_nettype wire
