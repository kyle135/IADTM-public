//---------------------------------------------------------------------------------------
// File Name: ps1_memory_card.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: A PS1 memory card, for a port of ps1_io
//      The card's end of a controller port: 128 KB in block RAM, 1024 sectors of 128
//      bytes. It shares the port with a pad: the port's data and /ACK lines are the AND of
//      both devices'. Commands and timing follow psx-spx, "Memory Card Read/Write
//      Commands", as an original Sony card. Bytes go as in ps1_digital_pad; the first is 81h:
//
//        read   81 52 00 00 MSB LSB 00 00 00  00  00 x 128  00   00
//               FF FL 5A 5D 00  pre 5C 5D MSB LSB data      sum  47
//        write  81 57 00 00 MSB LSB data x 128  sum  00 00 00
//               FF FL 5A 5D 00  pre pre         pre  5C 5D end   (47 good, 4E sum, FF sector)
//        ID     81 53 00 00 00 00 00 00 00 00 00 00
//               FF FL 5A 5D 00 pre 5C 5D 04 00 00 80
//
//      FL is the flag byte: bit 3 is set from power-up or insertion until a write succeeds.
//      "pre" is the command byte before; the sum is MSB ^ LSB ^ the data. /ACK follows every
//      byte but the last; a read's seventh byte waits READ_DELAY longer. Another command gets
//      the flag byte and no /ACK. Reading a sector above 3FFh gives FFFFh as the address and
//      ends there.
//
//      A write waits in a buffer and goes to the memory, in 128 clocks, only when its sum
//      and sector are right, so one that is cut short changes nothing. VERIFY: what a Sony
//      card keeps of a bad write, and flag bit 2 (a write error), which is always 0 here.
//
//      The board's port reads and writes the memory, to keep it elsewhere: word w is the
//      bytes at 2w (bits 15:8) and 2w + 1, its data a clock after the address. o_dirty rises
//      when the console writes and falls on i_clean, unless it writes in that same clock.
//      Reset does not clear the memory. After changing it, hold i_present low for a while:
//      the console then sees a new card.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_memory_card
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int       ACK_DELAY  = 480,   // Clocks from a byte's end to /ACK (14 us)
    parameter int       ACK_LEN    = 100,   // Clocks /ACK stays low (3 us)
    parameter int       READ_DELAY = 31000  // More clocks before a read's data (0.9 ms)
)  (//----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System clock
    input  wire         i_rst_n,        // Active-low reset
    input  wire         i_present,      // A card is plugged in
    //----------------------------------//-----------------------------------------------
    // The port (i_clk)                 // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_att_n,        // Attention (active low)
    input  wire         i_sck,          // Serial clock, high when idle
    input  wire         i_cmd,          // Command bit
    output logic        o_dat,          // Data bit (high when not answering)
    output wire         o_ack_n,        // Acknowledge (active low)
    //----------------------------------//-----------------------------------------------
    // The board (i_clk)                // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire  [15:0] i_b_adr,        // Halfword address
    input  wire         i_b_we,         // Write enable
    input  wire  [15:0] i_b_wdat,       // Write data
    output logic [15:0] o_b_rdat,       // Read data, a clock after the address
    output wire         o_dirty,        // The console has written since i_clean
    input  wire         i_clean         // The contents are being saved
);

    localparam int W = $clog2(ACK_DELAY + ACK_LEN + READ_DELAY + 1);

    localparam logic [7:0] CMD_READ  = 8'h52;
    localparam logic [7:0] CMD_WRITE = 8'h57;
    localparam logic [7:0] CMD_ID    = 8'h53;

    logic        r_clk_q;               // i_sck a clock ago
    logic        r_listen;              // Still addressed
    logic        r_new;                 // Flag bit 3: not written since it was plugged in
    logic [ 7:0] r_op;                  // The command
    logic [ 7:0] r_byte;                // Byte of the sequence
    logic [ 2:0] r_bit;
    logic [ 6:0] r_cmd;                 // Command bits so far, last one at bit 6
    logic [ 7:0] r_pre;                 // The command byte before
    logic [15:0] r_sector;
    logic [ 7:0] r_sum;
    logic [ 7:0] r_end;                 // A write's end byte
    logic [W-1:0] r_wait;               // Clocks until /ACK rises again
    logic        r_copy;                // The buffer is going to the memory
    logic [ 6:0] r_copy_n;

    wire  [ 7:0] w_cmd    = {i_cmd, r_cmd};
    wire         w_bad    = r_sector[15:10] != 6'd0;
    wire         w_rise   = r_listen && i_present && !i_att_n && !r_clk_q && i_sck;
    wire         w_end    = w_rise && r_bit == 3'd7;        // A byte is complete
    wire         w_rd_dat = r_op == CMD_READ  && r_byte >= 8'd10 && r_byte < 8'd138;
    wire         w_wr_dat = r_op == CMD_WRITE && r_byte >= 8'd6  && r_byte < 8'd134;
    wire  [ 6:0] w_rd_n   = 7'(r_byte - 8'd10);
    wire  [ 6:0] w_wr_n   = 7'(r_byte - 8'd6);

    //-----------------------------------------------------------------------------------
    // The memory, and the buffer a sector waits in
    //-----------------------------------------------------------------------------------
    (* ram_style = "block" *) logic [15:0] r_mem [0:65535];
    logic [ 7:0] r_buf [0:127];
    logic [15:0] r_rd;

    initial begin
        for (int i = 0; i < 65536; i++) r_mem[i] = 16'd0;
    end

    wire  [ 6:0] w_n   = r_copy ? r_copy_n : w_rd_n;
    wire  [15:0] w_adr = {r_sector[9:0], w_n[6:1]};
    wire  [ 7:0] w_buf = r_buf[r_copy_n];
    wire  [ 7:0] w_mem = w_rd_n[0] ? r_rd[7:0] : r_rd[15:8];

    always_ff @(posedge i_clk) begin
        if (w_end && w_wr_dat) r_buf[w_wr_n] <= w_cmd;
    end
    always_ff @(posedge i_clk) begin
        if (r_copy && !w_n[0]) r_mem[w_adr][15:8] <= w_buf;
        if (r_copy &&  w_n[0]) r_mem[w_adr][ 7:0] <= w_buf;
        r_rd <= r_mem[w_adr];
    end
    always_ff @(posedge i_clk) begin
        if (i_b_we) r_mem[i_b_adr] <= i_b_wdat;
        o_b_rdat <= r_mem[i_b_adr];
    end

    // Not reset: a write just before the console's reset is still to be saved
    logic r_dirty = 1'b0;
    always_ff @(posedge i_clk) begin
        if (r_copy)       r_dirty <= 1'b1;
        else if (i_clean) r_dirty <= 1'b0;
    end
    assign o_dirty = r_dirty;

    //-----------------------------------------------------------------------------------
    // The answer to each byte
    //-----------------------------------------------------------------------------------
    logic [ 7:0] w_reply;
    logic        w_last;                // No /ACK after this byte: the sequence ends
    always_comb begin
        w_reply = r_pre;
        w_last  = 1'b0;
        unique case (r_byte)
            8'd0: begin w_reply = 8'hFF; w_last = w_cmd != 8'h81; end
            8'd1: begin
                w_reply = {4'd0, r_new, 3'd0};
                w_last  = w_cmd != CMD_READ && w_cmd != CMD_WRITE && w_cmd != CMD_ID;
            end
            8'd2: w_reply = 8'h5A;
            8'd3: w_reply = 8'h5D;
            8'd4: w_reply = 8'h00;
            8'd5: ;
            default: begin
                unique case (r_op)
                    CMD_READ: begin
                        if (w_rd_dat) w_reply = w_mem;
                        else unique case (r_byte)
                            8'd6:    w_reply = 8'h5C;
                            8'd7:    w_reply = 8'h5D;
                            8'd8:    w_reply = w_bad ? 8'hFF : r_sector[15:8];
                            8'd9:    begin w_reply = w_bad ? 8'hFF : r_sector[7:0]; w_last = w_bad; end
                            8'd138:  w_reply = r_sum;
                            default: begin w_reply = 8'h47; w_last = 1'b1; end
                        endcase
                    end
                    CMD_WRITE: begin
                        unique case (r_byte)
                            8'd135:  w_reply = 8'h5C;
                            8'd136:  w_reply = 8'h5D;
                            8'd137:  begin w_reply = r_end; w_last = 1'b1; end
                            default: ;
                        endcase
                    end
                    default: begin                                  // The ID
                        unique case (r_byte)
                            8'd6:    w_reply = 8'h5C;
                            8'd7:    w_reply = 8'h5D;
                            8'd8:    w_reply = 8'h04;
                            8'd11:   begin w_reply = 8'h80; w_last = 1'b1; end
                            default: w_reply = 8'h00;
                        endcase
                    end
                endcase
            end
        endcase
    end

    assign o_ack_n = !(r_wait != '0 && r_wait <= W'(ACK_LEN));

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_clk_q  <= 1'b1;
            r_listen <= 1'b0;
            r_new    <= 1'b1;
            r_op     <= 8'd0;
            r_byte   <= 8'd0;
            r_bit    <= 3'd0;
            r_cmd    <= 7'd0;
            r_pre    <= 8'd0;
            r_sector <= 16'd0;
            r_sum    <= 8'd0;
            r_end    <= 8'd0;
            r_wait   <= '0;
            r_copy   <= 1'b0;
            r_copy_n <= 7'd0;
            o_dat    <= 1'b1;
        end else begin
            r_clk_q <= i_sck;
            if (r_wait != '0) r_wait <= r_wait - W'(1);
            if (r_copy) begin
                r_copy_n <= r_copy_n + 7'd1;
                if (r_copy_n == 7'd127) r_copy <= 1'b0;
            end
            if (i_att_n || !i_present) begin
                r_listen <= i_att_n && i_present;
                r_byte   <= 8'd0;
                r_bit    <= 3'd0;
                r_wait   <= '0;
                o_dat    <= 1'b1;
            end else if (r_listen) begin
                if (r_clk_q && !i_sck)                  // Falling edge: the next data bit
                    o_dat <= w_reply[r_bit];
                if (w_rise) begin                       // Rising edge: the command bit
                    r_cmd <= {i_cmd, r_cmd[6:1]};
                    r_bit <= r_bit + 3'd1;
                end
                if (w_end) begin
                    r_byte <= r_byte + 8'd1;
                    r_pre  <= w_cmd;
                    if (w_last) r_listen <= 1'b0;
                    else        r_wait   <= W'(ACK_DELAY + ACK_LEN)
                                          + ((r_op == CMD_READ && r_byte == 8'd6) ? W'(READ_DELAY) : '0);
                    if (r_byte == 8'd1) r_op <= w_cmd;
                    if (r_byte == 8'd4) r_sector[15:8] <= w_cmd;
                    if (r_byte == 8'd5) r_sector[ 7:0] <= w_cmd;
                    if (r_byte == 8'd4)                       r_sum <= w_cmd;
                    else if (r_byte == 8'd5 || w_wr_dat)      r_sum <= r_sum ^ w_cmd;
                    else if (w_rd_dat)                        r_sum <= r_sum ^ w_mem;
                    if (r_op == CMD_WRITE && r_byte == 8'd134) begin
                        r_end <= w_bad ? 8'hFF : (w_cmd != r_sum) ? 8'h4E : 8'h47;
                        if (!w_bad && w_cmd == r_sum) begin
                            r_copy   <= 1'b1;
                            r_copy_n <= 7'd0;
                            r_new    <= 1'b0;
                        end
                    end
                end
            end else if (i_sck)
                o_dat <= 1'b1;                          // Data idles high
            if (!i_present) r_new <= 1'b1;
        end
    end

endmodule : ps1_memory_card
`default_nettype wire
