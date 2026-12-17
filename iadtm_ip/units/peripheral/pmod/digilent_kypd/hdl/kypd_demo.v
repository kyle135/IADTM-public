// Author: Kyle D. Gilsdorf
// kypd_demo.v - Basys 2 (Spartan-3E) + Digilent PmodKYPD (16-key hex keypad)
//
// Scans the 4 x 4 key matrix, debounces it, and types each key you press into
// the 7-segment display from the right, like a calculator.
//
// Keypad layout (labels as printed):     1 2 3 A
//                                        4 5 6 B
//                                        7 8 9 C
//                                        0 F E D
//
// BTN0      clear the display
// 7-segment the last four keys typed ("-" until a digit has been typed);
//           the rightmost decimal point lights while any key is held
// LD3..LD0  value of the last key typed
// LD6       more than one key held (the press is ignored)
// LD7       any key held
//
// Scanning: one column is driven low for 1 ms while the others are released
// (high-impedance, pulled up), and the rows are read at the end of that 1 ms.
// A full scan takes 4 ms. A new key state is accepted after five identical scans
// in a row (20 ms), which removes contact bounce. Only a single key pressed from
// "no keys held" is typed.
//
// The PmodKYPD is a 12-pin Pmod and the Basys 2 has 6-pin headers, so the top
// row (pins 1-4: COL4..COL1) goes to JA and the bottom row (pins 7-10:
// ROW4..ROW1) goes to JB.

module kypd_demo #(
    parameter COL_CLKS = 50_000      // clocks per column: 1 ms at 50 MHz (at most 65,536)
)(
    input  wire       mclk,          // 50 MHz
    input  wire       btn0,          // press: clear the display
    // PmodKYPD: kp_col[0] = COL1 (left column) .. kp_col[3] = COL4 (right column)
    //           kp_row[0] = ROW1 (top row)     .. kp_row[3] = ROW4 (bottom row)
    output wire [3:0] kp_col,
    input  wire [3:0] kp_row,
    // board outputs
    output reg  [7:0] led = 8'h00,
    output reg  [6:0] seg = 7'h7F,   // {g,f,e,d,c,b,a}, active low
    output reg        dp  = 1'b1,    // active low
    output reg  [3:0] an  = 4'hF
);
    // ---------------- Column drive ----------------
    // Only the active column is driven, and only low. Released columns float
    // (the UCF pulls them up), so pressing two keys in one row cannot short a
    // high output to a low one through the keypad.
    reg [1:0] col = 2'd0;
    assign kp_col[0] = (col == 2'd0) ? 1'b0 : 1'bz;
    assign kp_col[1] = (col == 2'd1) ? 1'b0 : 1'bz;
    assign kp_col[2] = (col == 2'd2) ? 1'b0 : 1'bz;
    assign kp_col[3] = (col == 2'd3) ? 1'b0 : 1'bz;

    // ---------------- Input sync ----------------
    reg [3:0] row1 = 4'hF, row2 = 4'hF;
    reg [1:0] b0s  = 2'b00;
    always @(posedge mclk) begin
        row1 <= kp_row;
        row2 <= row1;
        b0s  <= {b0s[0], btn0};
    end

    // ---------------- Scan: one column per COL_CLKS clocks ----------------
    // raw bit (row * 4 + col) = 1 while that key is pressed
    reg [15:0] tick      = 16'd0;
    reg [15:0] raw       = 16'd0;
    reg        scan_done = 1'b0;

    always @(posedge mclk) begin
        scan_done <= 1'b0;
        if (tick == COL_CLKS - 1) begin
            tick <= 16'd0;
            raw[{2'd0, col}] <= ~row2[0];     // a low row is a pressed key
            raw[{2'd1, col}] <= ~row2[1];
            raw[{2'd2, col}] <= ~row2[2];
            raw[{2'd3, col}] <= ~row2[3];
            col <= col + 1'b1;
            if (col == 2'd3) scan_done <= 1'b1;
        end else
            tick <= tick + 1'b1;
    end

    // ---------------- Debounce: five identical scans in a row ----------------
    reg [15:0] last = 16'd0;
    reg [15:0] keys = 16'd0;                  // debounced key state
    reg [2:0]  same = 3'd0;

    always @(posedge mclk) begin
        if (scan_done) begin
            if (raw == last) begin
                if (same == 3'd4) keys <= raw;
                else              same <= same + 1'b1;
            end else
                same <= 3'd0;
            last <= raw;
        end
    end

    // ---------------- Decode ----------------
    function [3:0] label;                     // matrix position -> printed label
        input [3:0] i;
        begin
            case (i)
            4'd0:  label = 4'h1;  4'd1:  label = 4'h2;  4'd2:  label = 4'h3;  4'd3:  label = 4'hA;
            4'd4:  label = 4'h4;  4'd5:  label = 4'h5;  4'd6:  label = 4'h6;  4'd7:  label = 4'hB;
            4'd8:  label = 4'h7;  4'd9:  label = 4'h8;  4'd10: label = 4'h9;  4'd11: label = 4'hC;
            4'd12: label = 4'h0;  4'd13: label = 4'hF;  4'd14: label = 4'hE;  default: label = 4'hD;
            endcase
        end
    endfunction

    reg [4:0] nkeys;                          // keys held
    reg [3:0] kidx;                           // position of a held key
    integer   i;
    always @(*) begin
        nkeys = 5'd0;
        kidx  = 4'd0;
        for (i = 0; i < 16; i = i + 1)
            if (keys[i]) begin
                nkeys = nkeys + 1'b1;
                kidx  = i[3:0];
            end
    end

    // ---------------- Typed entry ----------------
    reg [15:0] keys_q   = 16'd0;
    reg [15:0] entry    = 16'd0;              // last four keys, newest in [3:0]
    reg [2:0]  nd       = 3'd0;               // digits typed so far, up to 4
    reg [3:0]  last_key = 4'd0;

    always @(posedge mclk) begin
        keys_q <= keys;
        if (b0s[1]) begin
            entry <= 16'd0;
            nd    <= 3'd0;
        end else if (keys != keys_q && keys_q == 16'd0 && nkeys == 5'd1) begin
            entry    <= {entry[11:0], label(kidx)};
            last_key <= label(kidx);
            if (nd != 3'd4) nd <= nd + 1'b1;
        end
    end

    wire any   = (keys != 16'd0);
    wire multi = (nkeys > 5'd1);

    // ---------------- LEDs ----------------
    always @(posedge mclk) led <= {any, multi, 2'b00, last_key};

    // ---------------- 7-segment ----------------
    localparam [6:0] L_DASH = 7'h3F;

    function [6:0] hex7;
        input [3:0] d;
        begin
            case (d)
            4'h0: hex7 = 7'h40;  4'h1: hex7 = 7'h79;  4'h2: hex7 = 7'h24;  4'h3: hex7 = 7'h30;
            4'h4: hex7 = 7'h19;  4'h5: hex7 = 7'h12;  4'h6: hex7 = 7'h02;  4'h7: hex7 = 7'h78;
            4'h8: hex7 = 7'h00;  4'h9: hex7 = 7'h10;  4'hA: hex7 = 7'h08;  4'hB: hex7 = 7'h03;
            4'hC: hex7 = 7'h46;  4'hD: hex7 = 7'h21;  4'hE: hex7 = 7'h06;  default: hex7 = 7'h0E;
            endcase
        end
    endfunction

    reg [17:0] refresh = 18'd0;
    always @(posedge mclk) refresh <= refresh + 1'b1;
    wire [1:0] digit = refresh[17:16];       // 0 = rightmost

    always @(posedge mclk) begin
        an <= ~(4'b0001 << digit);
        case (digit)
            2'd0:    seg <= (nd > 3'd0) ? hex7(entry[3:0])   : L_DASH;
            2'd1:    seg <= (nd > 3'd1) ? hex7(entry[7:4])   : L_DASH;
            2'd2:    seg <= (nd > 3'd2) ? hex7(entry[11:8])  : L_DASH;
            default: seg <= (nd > 3'd3) ? hex7(entry[15:12]) : L_DASH;
        endcase
        dp <= !(digit == 2'd0 && any);
    end
endmodule
