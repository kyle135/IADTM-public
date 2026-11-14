// ch376_writer.v - Basys 2 (Spartan-3E) + CH376S USB host module test design
//
// Press BTN0 and the FPGA drives the CH376S over its serial port (9600 8N1)
// to create /FPGA.TXT on a FAT16/FAT32 USB flash drive containing:
//     HELLO FROM BASYS 2<CR><LF>
//
// LEDs (SW0 = 0):  LD7 = done OK, LD6 = error, LD5 = running, LD3..LD0 = stage
// LEDs (SW0 = 1):  last byte received from the CH376S (for debugging)
//
// Stages: 1 CHECK_EXIST   2 SET_USB_MODE  3 DISK_CONNECT  4 DISK_MOUNT
//         5 SET_FILE_NAME 6 FILE_CREATE   7 BYTE_WRITE    8 WR_REQ_DATA + data
//         9 BYTE_WR_GO   10 FILE_CLOSE

module ch376_writer #(
    parameter CLK_HZ = 50_000_000,
    parameter BAUD   = 9600            // CH376 serial default
)(
    input  wire       mclk,
    input  wire       btn0,            // start
    input  wire       sw0,             // LED display select
    input  wire       ch_rx,           // from CH376S TXD (3.3 V - measure to confirm)
    output wire       ch_tx,           // to   CH376S RXD
    output reg  [7:0] led = 8'h00
);
    localparam integer DIV     = CLK_HZ / BAUD;
    localparam integer TIMEOUT = CLK_HZ * 3;     // 3 s per response
    localparam integer FLUSH_T = CLK_HZ / 2;     // 0.5 s settle after mode set

    // ---------------- UARTs ----------------
    wire [7:0] rx_data;
    wire       rx_valid;
    uart_rx #(.DIV(DIV)) u_rx (.clk(mclk), .rx(ch_rx), .data(rx_data), .valid(rx_valid));

    reg  [7:0] tx_data  = 8'h00;
    reg        tx_start = 1'b0;
    wire       tx_busy;
    uart_tx #(.DIV(DIV)) u_tx (.clk(mclk), .data(tx_data), .start(tx_start),
                               .tx(ch_tx), .busy(tx_busy));

    // ---------------- Button debounce + edge detect ----------------
    reg [2:0]  b_sync  = 3'b000;
    reg [19:0] db_cnt  = 20'd0;                  // ~21 ms at 50 MHz
    reg        b_state = 1'b0;
    reg        b_prev  = 1'b0;
    always @(posedge mclk) begin
        b_sync <= {b_sync[1:0], btn0};
        if (b_sync[2] == b_state)
            db_cnt <= 20'd0;
        else begin
            db_cnt <= db_cnt + 1'b1;
            if (&db_cnt) b_state <= b_sync[2];
        end
        b_prev <= b_state;
    end
    wire go = b_state & ~b_prev;

    // ---------------- Command ROM ----------------
    // Each entry: {op[2:0], arg[7:0]}
    localparam [2:0] OP_SEND   = 3'd0,   // send arg byte
                     OP_EXPECT = 3'd1,   // wait for a byte == arg (else error)
                     OP_FLUSH  = 3'd2,   // wait FLUSH_T, ignore anything received
                     OP_STAGE  = 3'd3,   // set stage number shown on LEDs
                     OP_END    = 3'd4;   // finished OK

    function [10:0] rom;
        input [6:0] a;
        case (a)
            // 1: CHECK_EXIST (0x06) - chip returns the bitwise inverse
            7'd0:  rom = {OP_STAGE,  8'd1};
            7'd1:  rom = {OP_SEND,   8'h57};
            7'd2:  rom = {OP_SEND,   8'hAB};
            7'd3:  rom = {OP_SEND,   8'h06};
            7'd4:  rom = {OP_SEND,   8'h55};
            7'd5:  rom = {OP_EXPECT, 8'hAA};
            // 2: SET_USB_MODE (0x15) = 6, USB host with auto SOF
            7'd6:  rom = {OP_STAGE,  8'd2};
            7'd7:  rom = {OP_SEND,   8'h57};
            7'd8:  rom = {OP_SEND,   8'hAB};
            7'd9:  rom = {OP_SEND,   8'h15};
            7'd10: rom = {OP_SEND,   8'h06};
            7'd11: rom = {OP_EXPECT, 8'h51};      // CMD_RET_SUCCESS
            7'd12: rom = {OP_FLUSH,  8'h00};      // drop USB_INT_CONNECT (0x15) notice
            // 3: DISK_CONNECT (0x30)
            7'd13: rom = {OP_STAGE,  8'd3};
            7'd14: rom = {OP_SEND,   8'h57};
            7'd15: rom = {OP_SEND,   8'hAB};
            7'd16: rom = {OP_SEND,   8'h30};
            7'd17: rom = {OP_EXPECT, 8'h14};      // USB_INT_SUCCESS
            // 4: DISK_MOUNT (0x31)
            7'd18: rom = {OP_STAGE,  8'd4};
            7'd19: rom = {OP_SEND,   8'h57};
            7'd20: rom = {OP_SEND,   8'hAB};
            7'd21: rom = {OP_SEND,   8'h31};
            7'd22: rom = {OP_EXPECT, 8'h14};
            // 5: SET_FILE_NAME (0x2F) "/FPGA.TXT", NUL-terminated
            7'd23: rom = {OP_STAGE,  8'd5};
            7'd24: rom = {OP_SEND,   8'h57};
            7'd25: rom = {OP_SEND,   8'hAB};
            7'd26: rom = {OP_SEND,   8'h2F};
            7'd27: rom = {OP_SEND,   8'h2F};      // '/'
            7'd28: rom = {OP_SEND,   8'h46};      // 'F'
            7'd29: rom = {OP_SEND,   8'h50};      // 'P'
            7'd30: rom = {OP_SEND,   8'h47};      // 'G'
            7'd31: rom = {OP_SEND,   8'h41};      // 'A'
            7'd32: rom = {OP_SEND,   8'h2E};      // '.'
            7'd33: rom = {OP_SEND,   8'h54};      // 'T'
            7'd34: rom = {OP_SEND,   8'h58};      // 'X'
            7'd35: rom = {OP_SEND,   8'h54};      // 'T'
            7'd36: rom = {OP_SEND,   8'h00};
            // 6: FILE_CREATE (0x34) - creates, or overwrites if it exists
            7'd37: rom = {OP_STAGE,  8'd6};
            7'd38: rom = {OP_SEND,   8'h57};
            7'd39: rom = {OP_SEND,   8'hAB};
            7'd40: rom = {OP_SEND,   8'h34};
            7'd41: rom = {OP_EXPECT, 8'h14};
            // 7: BYTE_WRITE (0x3C), length = 20 bytes (little-endian)
            7'd42: rom = {OP_STAGE,  8'd7};
            7'd43: rom = {OP_SEND,   8'h57};
            7'd44: rom = {OP_SEND,   8'hAB};
            7'd45: rom = {OP_SEND,   8'h3C};
            7'd46: rom = {OP_SEND,   8'd20};
            7'd47: rom = {OP_SEND,   8'h00};
            7'd48: rom = {OP_EXPECT, 8'h1E};      // USB_INT_DISK_WRITE: send data
            // 8: WR_REQ_DATA (0x2D) - chip replies with how many bytes it wants
            7'd49: rom = {OP_STAGE,  8'd8};
            7'd50: rom = {OP_SEND,   8'h57};
            7'd51: rom = {OP_SEND,   8'hAB};
            7'd52: rom = {OP_SEND,   8'h2D};
            7'd53: rom = {OP_EXPECT, 8'd20};
            7'd54: rom = {OP_SEND,   8'h48};      // H
            7'd55: rom = {OP_SEND,   8'h45};      // E
            7'd56: rom = {OP_SEND,   8'h4C};      // L
            7'd57: rom = {OP_SEND,   8'h4C};      // L
            7'd58: rom = {OP_SEND,   8'h4F};      // O
            7'd59: rom = {OP_SEND,   8'h20};      // ' '
            7'd60: rom = {OP_SEND,   8'h46};      // F
            7'd61: rom = {OP_SEND,   8'h52};      // R
            7'd62: rom = {OP_SEND,   8'h4F};      // O
            7'd63: rom = {OP_SEND,   8'h4D};      // M
            7'd64: rom = {OP_SEND,   8'h20};      // ' '
            7'd65: rom = {OP_SEND,   8'h42};      // B
            7'd66: rom = {OP_SEND,   8'h41};      // A
            7'd67: rom = {OP_SEND,   8'h53};      // S
            7'd68: rom = {OP_SEND,   8'h59};      // Y
            7'd69: rom = {OP_SEND,   8'h53};      // S
            7'd70: rom = {OP_SEND,   8'h20};      // ' '
            7'd71: rom = {OP_SEND,   8'h32};      // 2
            7'd72: rom = {OP_SEND,   8'h0D};      // CR
            7'd73: rom = {OP_SEND,   8'h0A};      // LF
            // 9: BYTE_WR_GO (0x3D) - commit; SUCCESS once all bytes written
            7'd74: rom = {OP_STAGE,  8'd9};
            7'd75: rom = {OP_SEND,   8'h57};
            7'd76: rom = {OP_SEND,   8'hAB};
            7'd77: rom = {OP_SEND,   8'h3D};
            7'd78: rom = {OP_EXPECT, 8'h14};
            // 10: FILE_CLOSE (0x36), 1 = update file length
            7'd79: rom = {OP_STAGE,  8'd10};
            7'd80: rom = {OP_SEND,   8'h57};
            7'd81: rom = {OP_SEND,   8'hAB};
            7'd82: rom = {OP_SEND,   8'h36};
            7'd83: rom = {OP_SEND,   8'h01};
            7'd84: rom = {OP_EXPECT, 8'h14};
            default: rom = {OP_END,  8'h00};
        endcase
    endfunction

    // ---------------- Sequencer ----------------
    localparam [2:0] S_IDLE  = 3'd0, S_EXEC  = 3'd1, S_SEND1 = 3'd2,
                     S_SEND2 = 3'd3, S_WAIT  = 3'd4, S_FLUSH = 3'd5,
                     S_DONE  = 3'd6, S_ERROR = 3'd7;

    reg [2:0]  st      = S_IDLE;
    reg [6:0]  pc      = 7'd0;
    reg [3:0]  stage   = 4'd0;
    reg [27:0] timer   = 28'd0;
    reg [7:0]  last_rx = 8'h00;

    wire [10:0] ins = rom(pc);
    wire [2:0]  op  = ins[10:8];
    wire [7:0]  arg = ins[7:0];

    always @(posedge mclk) begin
        tx_start <= 1'b0;
        if (rx_valid) last_rx <= rx_data;

        case (st)
            S_IDLE, S_DONE, S_ERROR:
                if (go) begin pc <= 7'd0; stage <= 4'd0; st <= S_EXEC; end

            S_EXEC:
                case (op)
                    OP_SEND:   begin tx_data <= arg; tx_start <= 1'b1; st <= S_SEND1; end
                    OP_EXPECT: begin timer <= 28'd0; st <= S_WAIT;  end
                    OP_FLUSH:  begin timer <= 28'd0; st <= S_FLUSH; end
                    OP_STAGE:  begin stage <= arg[3:0]; pc <= pc + 1'b1; end
                    default:   st <= S_DONE;
                endcase

            S_SEND1: st <= S_SEND2;                  // let tx_busy assert
            S_SEND2: if (!tx_busy) begin pc <= pc + 1'b1; st <= S_EXEC; end

            S_WAIT:
                if (rx_valid) begin
                    if (rx_data == arg) begin pc <= pc + 1'b1; st <= S_EXEC; end
                    else st <= S_ERROR;
                end else if (timer == TIMEOUT)
                    st <= S_ERROR;
                else
                    timer <= timer + 1'b1;

            S_FLUSH:
                if (timer == FLUSH_T) begin pc <= pc + 1'b1; st <= S_EXEC; end
                else timer <= timer + 1'b1;

            default: st <= S_IDLE;
        endcase
    end

    // ---------------- LEDs ----------------
    wire running = (st != S_IDLE) && (st != S_DONE) && (st != S_ERROR);
    always @(posedge mclk)
        led <= sw0 ? last_rx
                   : {st == S_DONE, st == S_ERROR, running, 1'b0, stage};
endmodule
