// Author: Kyle D. Gilsdorf
// sd_reader.v - Basys 2 (Spartan-3E) + iCESugar PMOD-SDCARD (SPI mode)
//
// Press BTN0: the FPGA initializes the SD card in SPI mode and reads
// block 0 (the first 512 bytes) into block RAM. READ ONLY - nothing is
// ever written to the card.
//
// 7-segment (after a successful read):
//   SW7..SW0 pick a 2-byte word: bytes 2*SW and 2*SW+1, shown as 4 hex digits.
//   SW = 0xFF (all up) shows bytes 510-511, which are "55AA" on any card
//   with a normal partition table / boot sector.
// 7-segment while idle/busy: "----"     on error: "Err" + error code
//
// LEDs: LD7 done  LD6 error  LD5 busy  LD4 SDHC/SDXC  LD3 SD v2 card
//       LD2..LD0 current step (1..6)
//
// Error / step codes: 1 CMD0   2 CMD8   3 ACMD41   4 CMD58/CMD16
//                     5 CMD17  6 data token
//
// SPI clock: 250 kHz (SD cards must start at 100-400 kHz).

module sd_reader (
    input  wire       mclk,          // 50 MHz
    input  wire       btn0,          // start
    input  wire [7:0] sw,            // word select
    // SD card (SPI mode)
    output wire       sd_cs,         // card DAT3/CS
    output wire       sd_sclk,       // card CLK
    output wire       sd_mosi,       // card CMD
    input  wire       sd_miso,       // card DAT0
    // board outputs
    output reg  [7:0] led = 8'h00,
    output reg  [6:0] seg = 7'h7F,   // {g,f,e,d,c,b,a}, active low
    output reg        dp  = 1'b1,
    output reg  [3:0] an  = 4'hF
);
    // ---------------- SPI byte engine ----------------
    reg  [7:0] tx        = 8'hFF;
    reg        spi_start = 1'b0;
    wire [7:0] rx;
    wire       spi_done;
    spi_byte #(.HALF(100)) u_spi (           // 50 MHz / 200 = 250 kHz
        .clk(mclk), .start(spi_start), .din(tx), .dout(rx), .done(spi_done),
        .sclk(sd_sclk), .mosi(sd_mosi), .miso(sd_miso));

    reg cs = 1'b1;
    assign sd_cs = cs;

    // ---------------- Button debounce + edge detect ----------------
    reg [2:0]  b_sync = 3'b000;
    reg [19:0] db_cnt = 20'd0;
    reg        b_state = 1'b0, b_prev = 1'b0;
    always @(posedge mclk) begin
        b_sync <= {b_sync[1:0], btn0};
        if (b_sync[2] == b_state) db_cnt <= 20'd0;
        else begin
            db_cnt <= db_cnt + 1'b1;
            if (&db_cnt) b_state <= b_sync[2];
        end
        b_prev <= b_state;
    end
    wire go = b_state & ~b_prev;

    // ---------------- Sector buffer (block RAM) ----------------
    reg [7:0] mem [0:511];
    reg       we    = 1'b0;
    reg [8:0] waddr = 9'd0;
    reg [7:0] wdata = 8'd0;
    reg [8:0] raddr = 9'd0;
    reg [7:0] rdata = 8'd0;
    always @(posedge mclk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end

    // ---------------- Main state machine ----------------
    localparam [4:0]
        S_IDLE   = 5'd0,  S_X1     = 5'd1,  S_X2     = 5'd2,
        S_CMD    = 5'd3,  S_CMD_A  = 5'd4,  S_CMD_B  = 5'd5,  S_CMD_R  = 5'd6,
        S_PWR    = 5'd7,
        S_CMD0   = 5'd8,  S_CMD0_R = 5'd9,
        S_CMD8   = 5'd10, S_CMD8_R = 5'd11, S_CMD8_X = 5'd12,
        S_ACMD   = 5'd13, S_ACMD55 = 5'd14, S_ACMD41 = 5'd15,
        S_CMD58  = 5'd16, S_CMD58R = 5'd17, S_CMD58X = 5'd18,
        S_CMD16  = 5'd19, S_CMD16R = 5'd20,
        S_READ   = 5'd21, S_READ_R = 5'd22, S_TOKEN  = 5'd23,
        S_DATA   = 5'd24, S_CRC    = 5'd25, S_FIN    = 5'd26,
        S_DONE   = 5'd27, S_ERR    = 5'd28;

    reg [4:0]  st   = S_IDLE;
    reg [4:0]  ret  = S_IDLE;   // return state after one byte transfer
    reg [4:0]  cret = S_IDLE;   // return state after a whole command
    reg [47:0] cmd  = 48'd0;
    reg [2:0]  bi   = 3'd0;     // command byte index
    reg [3:0]  tries = 4'd0;    // R1 polling
    reg [7:0]  r1   = 8'hFF;
    reg [3:0]  cnt  = 4'd0;     // small byte counter
    reg [3:0]  rcnt = 4'd0;     // CMD0 retries
    reg [11:0] acnt = 12'd0;    // ACMD41 retries (~2.5 s)
    reg [13:0] wcnt = 14'd0;    // data token wait
    reg [8:0]  idx  = 9'd0;     // data byte index
    reg        v2   = 1'b0;     // SD v2 card
    reg        hc   = 1'b0;     // high capacity (block addressed)
    reg [2:0]  step = 3'd0;
    reg [3:0]  err_code = 4'd0;

    always @(posedge mclk) begin
        spi_start <= 1'b0;
        we        <= 1'b0;

        case (st)
            // ---- idle / finished: wait for button ----
            S_IDLE, S_DONE, S_ERR:
                if (go) begin
                    cs <= 1'b1; cnt <= 4'd0; rcnt <= 4'd0; acnt <= 12'd0;
                    v2 <= 1'b0; hc <= 1'b0; step <= 3'd0; err_code <= 4'd0;
                    st <= S_PWR;
                end

            // ---- one-byte transfer subroutine ----
            S_X1: begin spi_start <= 1'b1; st <= S_X2; end
            S_X2: if (spi_done) st <= ret;

            // ---- command subroutine: deselect, select, 6 bytes, poll R1 ----
            S_CMD:   begin cs <= 1'b1; tx <= 8'hFF; ret <= S_CMD_A; st <= S_X1; end
            S_CMD_A: begin cs <= 1'b0; bi <= 3'd0; tx <= 8'hFF; ret <= S_CMD_B; st <= S_X1; end
            S_CMD_B:
                if (bi == 3'd6) begin
                    tries <= 4'd0; tx <= 8'hFF; ret <= S_CMD_R; st <= S_X1;
                end else begin
                    tx <= cmd[47:40]; cmd <= {cmd[39:0], 8'h00};
                    bi <= bi + 1'b1; ret <= S_CMD_B; st <= S_X1;
                end
            S_CMD_R:
                if (!rx[7])               begin r1 <= rx;    st <= cret; end
                else if (tries == 4'd15)  begin r1 <= 8'hFF; st <= cret; end
                else begin tries <= tries + 1'b1; tx <= 8'hFF; ret <= S_CMD_R; st <= S_X1; end

            // ---- power-up: >= 74 clocks with CS and MOSI high ----
            S_PWR:
                if (cnt == 4'd10) st <= S_CMD0;
                else begin cnt <= cnt + 1'b1; tx <= 8'hFF; ret <= S_PWR; st <= S_X1; end

            // ---- CMD0: GO_IDLE_STATE ----
            S_CMD0: begin step <= 3'd1; cmd <= 48'h40_0000_0000_95; cret <= S_CMD0_R; st <= S_CMD; end
            S_CMD0_R:
                if (r1 == 8'h01) st <= S_CMD8;
                else if (rcnt == 4'd9) begin err_code <= 4'd1; cs <= 1'b1; st <= S_ERR; end
                else begin rcnt <= rcnt + 1'b1; st <= S_CMD0; end

            // ---- CMD8: SEND_IF_COND (2.7-3.6 V, check pattern 0xAA) ----
            S_CMD8: begin step <= 3'd2; cmd <= 48'h48_0000_01AA_87; cret <= S_CMD8_R; st <= S_CMD; end
            S_CMD8_R:
                if (r1 == 8'h01) begin                       // v2 card: read R7 (4 bytes)
                    v2 <= 1'b1; cnt <= 4'd0; tx <= 8'hFF; ret <= S_CMD8_X; st <= S_X1;
                end else if (r1[2]) begin                    // illegal command: v1 card
                    v2 <= 1'b0; st <= S_ACMD;
                end else begin err_code <= 4'd2; cs <= 1'b1; st <= S_ERR; end
            S_CMD8_X:                                        // rx = R7 byte cnt+1
                if (cnt == 4'd3) begin
                    if (rx == 8'hAA) st <= S_ACMD;
                    else begin err_code <= 4'd2; cs <= 1'b1; st <= S_ERR; end
                end else begin cnt <= cnt + 1'b1; tx <= 8'hFF; ret <= S_CMD8_X; st <= S_X1; end

            // ---- CMD55 + ACMD41: SD_SEND_OP_COND until card leaves idle ----
            S_ACMD: begin step <= 3'd3; cmd <= 48'h77_0000_0000_01; cret <= S_ACMD55; st <= S_CMD; end
            S_ACMD55:
                if (r1 > 8'h01) begin err_code <= 4'd3; cs <= 1'b1; st <= S_ERR; end
                else begin
                    cmd  <= v2 ? 48'h69_4000_0000_01 : 48'h69_0000_0000_01;   // HCS for v2
                    cret <= S_ACMD41; st <= S_CMD;
                end
            S_ACMD41:
                if (r1 == 8'h00) st <= v2 ? S_CMD58 : S_CMD16;
                else if (r1 == 8'h01 && acnt != 12'hFFF) begin acnt <= acnt + 1'b1; st <= S_ACMD; end
                else begin err_code <= 4'd3; cs <= 1'b1; st <= S_ERR; end

            // ---- CMD58: READ_OCR (v2 cards) - CCS bit says SDHC/SDXC ----
            S_CMD58: begin step <= 3'd4; cmd <= 48'h7A_0000_0000_01; cret <= S_CMD58R; st <= S_CMD; end
            S_CMD58R:
                if (r1 != 8'h00) begin err_code <= 4'd4; cs <= 1'b1; st <= S_ERR; end
                else begin cnt <= 4'd0; tx <= 8'hFF; ret <= S_CMD58X; st <= S_X1; end
            S_CMD58X: begin                                  // rx = OCR byte cnt+1
                if (cnt == 4'd0) hc <= rx[6];                // OCR bit 30 = CCS
                if (cnt == 4'd3) st <= S_READ;
                else begin cnt <= cnt + 1'b1; tx <= 8'hFF; ret <= S_CMD58X; st <= S_X1; end
            end

            // ---- CMD16: SET_BLOCKLEN 512 (v1 cards) ----
            S_CMD16: begin step <= 3'd4; cmd <= 48'h50_0000_0200_01; cret <= S_CMD16R; st <= S_CMD; end
            S_CMD16R:
                if (r1 == 8'h00) st <= S_READ;
                else begin err_code <= 4'd4; cs <= 1'b1; st <= S_ERR; end

            // ---- CMD17: READ_SINGLE_BLOCK, block 0 ----
            // Address 0 is the same for byte- and block-addressed cards.
            S_READ: begin step <= 3'd5; cmd <= 48'h51_0000_0000_01; cret <= S_READ_R; st <= S_CMD; end
            S_READ_R:
                if (r1 != 8'h00) begin err_code <= 4'd5; cs <= 1'b1; st <= S_ERR; end
                else begin step <= 3'd6; wcnt <= 14'd0; tx <= 8'hFF; ret <= S_TOKEN; st <= S_X1; end
            S_TOKEN:
                if (rx == 8'hFE) begin                       // start block token
                    idx <= 9'd0; tx <= 8'hFF; ret <= S_DATA; st <= S_X1;
                end else if (rx != 8'hFF || wcnt == 14'h3FFF) begin
                    err_code <= 4'd6; cs <= 1'b1; st <= S_ERR;
                end else begin wcnt <= wcnt + 1'b1; tx <= 8'hFF; ret <= S_TOKEN; st <= S_X1; end
            S_DATA: begin                                    // rx = data byte idx
                we <= 1'b1; waddr <= idx; wdata <= rx;
                if (idx == 9'd511) begin cnt <= 4'd0; tx <= 8'hFF; ret <= S_CRC; st <= S_X1; end
                else begin idx <= idx + 1'b1; tx <= 8'hFF; ret <= S_DATA; st <= S_X1; end
            end
            S_CRC:                                           // skip 2 CRC bytes
                if (cnt == 4'd1) st <= S_FIN;
                else begin cnt <= cnt + 1'b1; tx <= 8'hFF; ret <= S_CRC; st <= S_X1; end
            S_FIN: begin cs <= 1'b1; tx <= 8'hFF; ret <= S_DONE; st <= S_X1; end

            default: st <= S_IDLE;
        endcase
    end

    // ---------------- Read 2 bytes for the display ----------------
    // raddr alternates between {sw,0} and {sw,1}; t1/t2 track which byte
    // is coming out of the 2-cycle RAM read pipeline.
    reg       tog = 1'b0, t1 = 1'b0, t2 = 1'b0;
    reg [7:0] b_even = 8'h00, b_odd = 8'h00;
    always @(posedge mclk) begin
        tog   <= ~tog;
        raddr <= {sw, tog};
        t1    <= tog;
        t2    <= t1;
        if (t2) b_odd  <= rdata;
        else    b_even <= rdata;
    end

    // ---------------- LEDs ----------------
    wire busy = (st != S_IDLE) && (st != S_DONE) && (st != S_ERR);
    always @(posedge mclk)
        led <= {st == S_DONE, st == S_ERR, busy, hc, v2, step};

    // ---------------- 7-segment display ----------------
    reg [17:0] refresh = 18'd0;
    always @(posedge mclk) refresh <= refresh + 1'b1;
    wire [1:0] digit = refresh[17:16];

    reg [3:0] nib;
    always @(*) begin
        case (digit)
            2'd3:    nib = b_even[7:4];      // leftmost
            2'd2:    nib = b_even[3:0];
            2'd1:    nib = b_odd[7:4];
            default: nib = b_odd[3:0];       // rightmost
        endcase
    end

    function [6:0] hex7;                     // {g,f,e,d,c,b,a}, active low
        input [3:0] h;
        case (h)
            4'h0: hex7 = 7'h40;  4'h1: hex7 = 7'h79;
            4'h2: hex7 = 7'h24;  4'h3: hex7 = 7'h30;
            4'h4: hex7 = 7'h19;  4'h5: hex7 = 7'h12;
            4'h6: hex7 = 7'h02;  4'h7: hex7 = 7'h78;
            4'h8: hex7 = 7'h00;  4'h9: hex7 = 7'h10;
            4'hA: hex7 = 7'h08;  4'hB: hex7 = 7'h03;
            4'hC: hex7 = 7'h46;  4'hD: hex7 = 7'h21;
            4'hE: hex7 = 7'h06;  default: hex7 = 7'h0E;
        endcase
    endfunction

    always @(posedge mclk) begin
        an <= ~(4'b0001 << digit);
        dp <= 1'b1;
        if (st == S_DONE)
            seg <= hex7(nib);
        else if (st == S_ERR)
            case (digit)
                2'd3:       seg <= 7'h06;    // E
                2'd2, 2'd1: seg <= 7'h2F;    // r
                default:    seg <= hex7(err_code);
            endcase
        else
            seg <= 7'h3F;                    // -
    end
endmodule
