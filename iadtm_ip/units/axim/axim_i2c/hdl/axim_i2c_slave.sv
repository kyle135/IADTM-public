//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_i2c_slave.sv
//  Module:      axim_i2c_slave
//  Description:
//      Minimal 7-bit I2C slave. Listens on a shared open-drain SCL / SDA
//      bus, matches a compile-time 7-bit address, ACKs the address
//      phase, and supports both directions of the data phase:
//
//        WRITE (master -> slave): each received byte appears on
//        `o_rx_data` accompanied by a one-cycle `o_rx_valid` pulse.
//
//        READ (slave -> master): on entry to each TX byte the slave
//        pulses `o_tx_pop` and latches the current `i_tx_data` head
//        into its shift register. The byte is shifted out MSB-first on
//        SDA across the eight SCL low half-periods. After the eighth
//        bit, SDA is released and the master's ACK / NACK is sampled
//        on the ACK SCL rising edge; an M-ACK loads another byte, an
//        M-NACK parks the FSM until STOP.
//
//      STOP detection returns the FSM to idle from any state.
//
//      Still out of scope (tracked in axim_i2c/README.md \xa710):
//      clock-stretching (pulling SCL low while the host catches up)
//      and the AXI-Lite register-file front end that would let a CPU
//      see the captured / outgoing bytes through a memory map.
//
//      The slave samples SDA on SCL rising edges (data bits) and
//      drives SDA between SCL falling and the next rising edge (ACK).
//      START / STOP are detected by SDA edges that occur while SCL is
//      high. The slave coexists with other bus participants because it
//      only ever drives SDA low when it has matched its address.
//
//      Active-low asynchronous reset.
//
//  Date:        2026-05-18
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_i2c_slave
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [6:0] DEV_ADDR = 7'h55      // 7-bit slave address to match
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // System clock
    input  wire         i_rstn,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // I2C Bus (open-drain) - the wrapper or top-level provides pull-ups
    //------------------------------------------//---------------------------------------
    input  wire         i_scl,                  // SCL bus value
    input  wire         i_sda,                  // SDA bus value
    output reg          o_sda_oen,              // SDA drive (0 = pull low, 1 = release)
    //------------------------------------------//---------------------------------------
    // Received-byte interface (master -> slave / WRITE direction)
    //------------------------------------------//
    output reg          o_rx_valid,             // 1-cycle pulse: o_rx_data is valid
    output reg  [7:0]   o_rx_data,              // Last received byte
    //------------------------------------------//---------------------------------------
    // Transmit-byte interface (slave -> master / READ direction)
    //------------------------------------------//
    output reg          o_tx_pop,               // 1-cycle pulse: latched i_tx_data; please present next byte
    input  wire [7:0]   i_tx_data,              // Current head of host's TX buffer
    //------------------------------------------//---------------------------------------
    // Status                                   //
    //------------------------------------------//
    output reg          o_addr_match            // 1 = current transaction targeted us
);

    //-----------------------------------------------------------------------------------
    //  Local parameters - state encodings
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] S_IDLE       = 4'd0;
    localparam logic [3:0] S_ADDR_BITS  = 4'd1;  // sampling 8 address bits
    localparam logic [3:0] S_ADDR_ACK   = 4'd2;  // driving / releasing ACK
    localparam logic [3:0] S_RX_BITS    = 4'd3;  // sampling 8 data bits
    localparam logic [3:0] S_RX_ACK     = 4'd4;  // driving / releasing data ACK
    localparam logic [3:0] S_TX_BITS    = 4'd5;  // shifting 8 data bits onto SDA (MSB first)
    localparam logic [3:0] S_TX_ACK     = 4'd6;  // sampling master's M-ACK / M-NACK
    localparam logic [3:0] S_TX_RESUME  = 4'd7;  // M-ACK seen; waiting for next SCL fall to drive bit 7
    localparam logic [3:0] S_DONE       = 4'd8;  // wait for STOP (NACK / done)

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [3:0] r_state;
    reg  [2:0] r_bit_cnt;       // index of bit currently on SDA (7..0) for both directions
    reg  [7:0] r_addr_byte;
    reg  [7:0] r_data_byte;
    reg  [7:0] r_tx_byte;       // byte being shifted out during a master-issued read
    reg        r_scl_d, r_sda_d;

    wire w_scl_rise =  !r_scl_d &&  i_scl;
    wire w_scl_fall =   r_scl_d && !i_scl;
    wire w_start    =   r_sda_d && !i_sda && i_scl;  // SDA falling while SCL=1
    wire w_stop     =  !r_sda_d &&  i_sda && i_scl;  // SDA rising  while SCL=1

    //-----------------------------------------------------------------------------------
    // FSM
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : SLAVE_FSM
        if (!i_rstn) begin
            r_state      <= S_IDLE;
            r_bit_cnt    <= 3'd0;
            r_addr_byte  <= 8'd0;
            r_data_byte  <= 8'd0;
            r_tx_byte    <= 8'd0;
            r_scl_d      <= 1'b1;
            r_sda_d      <= 1'b1;
            o_sda_oen    <= 1'b1;
            o_rx_valid   <= 1'b0;
            o_rx_data    <= 8'd0;
            o_tx_pop     <= 1'b0;
            o_addr_match <= 1'b0;
        end
        else begin
            r_scl_d    <= i_scl;
            r_sda_d    <= i_sda;
            o_rx_valid <= 1'b0;     // default-deassert 1-cycle pulse
            o_tx_pop   <= 1'b0;     // default-deassert 1-cycle pulse

            if (w_start) begin
                // START (or repeated-START): re-arm to receive the address byte.
                r_state      <= S_ADDR_BITS;
                r_bit_cnt    <= 3'd0;
                r_addr_byte  <= 8'd0;
                o_sda_oen    <= 1'b1;
                o_addr_match <= 1'b0;
            end
            else if (w_stop) begin
                r_state      <= S_IDLE;
                o_sda_oen    <= 1'b1;
                o_addr_match <= 1'b0;
            end
            else begin
                case (r_state)
                    S_IDLE: begin
                        o_sda_oen <= 1'b1;
                    end

                    S_ADDR_BITS: begin
                        // Sample address bits on each SCL rising edge (MSB-first).
                        if (w_scl_rise) begin
                            r_addr_byte <= {r_addr_byte[6:0], i_sda};
                            if (r_bit_cnt == 3'd7) begin
                                r_state   <= S_ADDR_ACK;
                                r_bit_cnt <= 3'd0;
                            end
                            else begin
                                r_bit_cnt <= r_bit_cnt + 3'd1;
                            end
                        end
                    end

                    S_ADDR_ACK: begin
                        // Two SCL falling edges happen in this state:
                        //   1st fall: master is about to release SDA for the ACK
                        //             window. We decide match and drive ACK low.
                        //   2nd fall: ACK pulse done. We release SDA and move on.
                        if (w_scl_fall) begin
                            if (o_sda_oen == 1'b1 && !o_addr_match) begin
                                // 1st fall after the 8 address bits.
                                if (r_addr_byte[7:1] == DEV_ADDR) begin
                                    o_addr_match <= 1'b1;
                                    o_sda_oen    <= 1'b0;  // drive ACK
                                end
                                else begin
                                    o_addr_match <= 1'b0;
                                    o_sda_oen    <= 1'b1;  // NACK (release)
                                    r_state      <= S_DONE;
                                end
                            end
                            else begin
                                // 2nd fall (ACK done). For the WRITE direction we
                                // release SDA so the master can drive the next data
                                // byte. For the READ direction we replace the ACK
                                // drive with bit 7 of the first TX byte on this same
                                // edge (SDA is still owned by us, just changing the
                                // value we drive).
                                if (r_addr_byte[0]) begin
                                    o_tx_pop  <= 1'b1;
                                    r_tx_byte <= i_tx_data;
                                    r_bit_cnt <= 3'd7;
                                    o_sda_oen <= i_tx_data[7];  // 0=pull low, 1=release
                                    r_state   <= S_TX_BITS;
                                end
                                else begin
                                    o_sda_oen   <= 1'b1;
                                    r_state     <= S_RX_BITS;
                                    r_bit_cnt   <= 3'd0;
                                    r_data_byte <= 8'd0;
                                end
                            end
                        end
                    end

                    S_RX_BITS: begin
                        if (w_scl_rise) begin
                            r_data_byte <= {r_data_byte[6:0], i_sda};
                            if (r_bit_cnt == 3'd7) begin
                                r_state    <= S_RX_ACK;
                                r_bit_cnt  <= 3'd0;
                                o_rx_data  <= {r_data_byte[6:0], i_sda};
                                o_rx_valid <= 1'b1;
                            end
                            else begin
                                r_bit_cnt <= r_bit_cnt + 3'd1;
                            end
                        end
                    end

                    S_RX_ACK: begin
                        // Same two-fall pattern as S_ADDR_ACK.
                        if (w_scl_fall) begin
                            if (o_sda_oen == 1'b1) begin
                                o_sda_oen <= 1'b0;             // drive ACK
                            end
                            else begin
                                o_sda_oen   <= 1'b1;
                                r_state     <= S_RX_BITS;       // next byte
                                r_bit_cnt   <= 3'd0;
                                r_data_byte <= 8'd0;
                            end
                        end
                    end

                    S_TX_BITS: begin
                        // Drive each remaining bit (bit_cnt-1 ... 0) on every SCL
                        // falling edge. After bit 0 has been on the wire for its
                        // SCL high half-period, release SDA so the master can
                        // drive its ACK / NACK.
                        if (w_scl_fall) begin
                            if (r_bit_cnt == 3'd0) begin
                                o_sda_oen <= 1'b1;          // release for master's ACK
                                r_state   <= S_TX_ACK;
                            end
                            else begin
                                r_bit_cnt <= r_bit_cnt - 3'd1;
                                o_sda_oen <= r_tx_byte[r_bit_cnt - 3'd1];
                            end
                        end
                    end

                    S_TX_ACK: begin
                        // Master drives SDA during the ACK SCL high half-period.
                        // Sample on the rising edge: 0 = M-ACK (load next byte),
                        // 1 = M-NACK (master is done; park until STOP).
                        if (w_scl_rise) begin
                            if (!i_sda) begin
                                o_tx_pop  <= 1'b1;
                                r_tx_byte <= i_tx_data;
                                r_state   <= S_TX_RESUME;
                            end
                            else begin
                                r_state   <= S_DONE;
                            end
                        end
                    end

                    S_TX_RESUME: begin
                        // Master pulled SCL low to start the next byte. Drive bit 7
                        // of the freshly-latched TX byte and resume the shift.
                        if (w_scl_fall) begin
                            r_bit_cnt <= 3'd7;
                            o_sda_oen <= r_tx_byte[7];
                            r_state   <= S_TX_BITS;
                        end
                    end

                    S_DONE: begin
                        o_sda_oen <= 1'b1;
                    end

                    default: r_state <= S_IDLE;
                endcase
            end
        end
    end : SLAVE_FSM

endmodule : axim_i2c_slave
`default_nettype wire
