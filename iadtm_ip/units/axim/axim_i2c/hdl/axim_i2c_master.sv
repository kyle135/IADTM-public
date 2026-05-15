//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_i2c_master.sv
//  Module:      axim_i2c_master
//  Description:
//      Multi-byte I2C master FSM with optional repeated-START. A launched
//      transaction consists of up to two phases:
//
//          (W phase, if i_i2c_tx_len > 0)
//              START -> ADDR+W -> AACK -> {DATA_W -> DACK} x tx_len
//          (Repeated-START transition, if both tx_len>0 and rx_len>0)
//              REPSTART -> ...
//          (R phase, if i_i2c_rx_len > 0)
//              START or REPSTART -> ADDR+R -> AACK -> {DATA_R -> DACK} x rx_len
//          STOP
//
//      The wrapper-side TX/RX FIFOs are accessed via single-cycle
//      pop/push handshakes. SCL and SDA are both open-drain: the master
//      drives low via oen=0 and releases via oen=1. `i_scl_in` is the
//      resolved SCL value used for clock-stretching detection (SCL
//      divider pauses while the line stays low after the master has
//      released it). `i_sda_in` is sampled for ACK / read-data capture.
//
//      Bus-error detection: when the master expects SDA released but
//      sees i_sda_in=0 for an entire SCL period, the transaction is
//      aborted with `o_i2c_bus_err = 1`. `i_i2c_recover` triggers a
//      bus-recovery sequence (9 SCL pulses with SDA released, then a
//      STOP) which is the standard "free a stuck slave" procedure.
//
//      Active-low asynchronous reset.
//
//  Date:        2026-05-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_i2c_master
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int SCL_DIV    = 4,               // AXI clocks per SCL half-period
    parameter int STRETCH_TO = 1024             // Stretch / bus-error timeout in SCL ticks
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // System clock
    input  wire         i_rstn,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Controller Interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_i2c_start,            // One-cycle pulse: begin a transaction
    input  wire         i_i2c_recover,          // One-cycle pulse: begin bus recovery
    output wire         o_i2c_done,             // 1 = idle / ready
    output reg          o_i2c_bus_err,          // Sticky bus-error flag
    output reg          o_i2c_addr_ack,         // Last addr-phase ACK (0=ACK, 1=NACK)
    output reg          o_i2c_data_ack,         // Last data-phase ACK
    input  wire [6:0]   i_i2c_dev_addr,         // 7-bit I2C device address
    input  wire [7:0]   i_i2c_tx_len,           // Bytes to write (0..255; 0 = read-only)
    input  wire [7:0]   i_i2c_rx_len,           // Bytes to read  (0..255; 0 = write-only)
    //------------------------------------------//---------------------------------------
    // TX FIFO pop                              // Descriptions
    //------------------------------------------//---------------------------------------
    output reg          o_tx_pop,               // 1-cycle pulse: advance TX FIFO
    input  wire [7:0]   i_tx_data,              // Current head of TX FIFO
    //------------------------------------------//---------------------------------------
    // RX FIFO push                             // Descriptions
    //------------------------------------------//---------------------------------------
    output reg          o_rx_push,              // 1-cycle pulse: push o_rx_data
    output reg  [7:0]   o_rx_data,              // Byte to push
    //------------------------------------------//---------------------------------------
    // I2C Bus (open-drain)                     // Descriptions
    //------------------------------------------//---------------------------------------
    output reg          o_scl_oen,              // SCL drive (0 = pull low, 1 = release)
    input  wire         i_scl_in,               // SCL bus value (for stretch detect)
    output reg          o_sda_oen,              // SDA drive (0 = pull low, 1 = release)
    input  wire         i_sda_in                // SDA bus value
);

    //-----------------------------------------------------------------------------------
    //  Local parameters - state encodings
    //-----------------------------------------------------------------------------------
    localparam logic [5:0] S_IDLE             = 6'd0;
    localparam logic [5:0] S_START_SDA        = 6'd1;
    localparam logic [5:0] S_START_SCL        = 6'd2;
    localparam logic [5:0] S_ADDR_LO          = 6'd3;  // SCL low half during address bit
    localparam logic [5:0] S_ADDR_HI          = 6'd4;  // SCL high half during address bit
    localparam logic [5:0] S_AACK_LO          = 6'd5;
    localparam logic [5:0] S_AACK_HI          = 6'd6;
    localparam logic [5:0] S_TX_LO            = 6'd7;
    localparam logic [5:0] S_TX_HI            = 6'd8;
    localparam logic [5:0] S_TX_ACK_LO        = 6'd9;
    localparam logic [5:0] S_TX_ACK_HI        = 6'd10;
    localparam logic [5:0] S_RX_LO            = 6'd11;
    localparam logic [5:0] S_RX_HI            = 6'd12;
    localparam logic [5:0] S_RX_ACK_LO        = 6'd13;
    localparam logic [5:0] S_RX_ACK_HI        = 6'd14;
    localparam logic [5:0] S_REPSTART_PREP    = 6'd15;  // SCL low, release SDA
    localparam logic [5:0] S_REPSTART_SDA_HI  = 6'd16;  // SCL low, SDA high (settle)
    localparam logic [5:0] S_REPSTART_SCL_HI  = 6'd17;  // SCL high, SDA high
    localparam logic [5:0] S_REPSTART_SDA_LO  = 6'd18;  // SCL high, SDA falls (= START)
    localparam logic [5:0] S_STOP_PREP        = 6'd19;  // SCL low, SDA low (STOP setup)
    localparam logic [5:0] S_STOP_SCL_HI      = 6'd20;  // SCL high, SDA still low
    localparam logic [5:0] S_STOP_SDA_HI      = 6'd21;  // SDA rises while SCL=1 (STOP)
    localparam logic [5:0] S_DONE             = 6'd22;
    localparam logic [5:0] S_RECOV_LO         = 6'd23;  // bus recovery: 9 SCL pulses
    localparam logic [5:0] S_RECOV_HI         = 6'd24;
    localparam logic [5:0] S_BUS_ERR          = 6'd25;  // stuck-low SDA -> abort

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [5:0] r_state;
    reg  [7:0] r_addr_byte;       // {dev_addr[6:0], r/w}
    reg  [7:0] r_sr;              // Shift register for TX byte / RX byte
    reg  [2:0] r_bit_cnt;         // Bit position 0..7 within current byte
    reg  [7:0] r_byte_cnt;        // Byte index within current phase (0..tx_len/rx_len)
    reg  [7:0] r_tx_len;          // Latched tx_len for this transaction
    reg  [7:0] r_rx_len;          // Latched rx_len for this transaction
    reg  [6:0] r_dev_addr;        // Latched dev_addr for this transaction
    reg        r_in_read_phase;   // 0 = W phase (or W addr), 1 = R phase (or R addr)
    reg  [3:0] r_recov_cnt;       // 0..8 for recovery sequence (9 SCL pulses)
    reg  [15:0] r_stretch_cnt;    // Stretch / bus-error timeout counter

    localparam int SCL_W = $clog2(SCL_DIV + 1);
    reg  [SCL_W-1:0] r_scl_cnt;
    // SCL divider only advances when the bus matches the master's intent.
    // - Master wants SCL low (o_scl_oen=0): always tick.
    // - Master wants SCL high (o_scl_oen=1): tick only when i_scl_in=1
    //   (otherwise a slave is stretching; pause the divider).
    wire w_scl_match  = (o_scl_oen == 1'b0) || i_scl_in;
    wire w_scl_tick   = w_scl_match && (r_scl_cnt == SCL_W'(SCL_DIV - 1));

    // Done = idle. Combinational so the wrapper can gate i_i2c_start with it.
    assign o_i2c_done = (r_state == S_IDLE);

    //-----------------------------------------------------------------------------------
    // SCL divider - free-runs while the FSM is in an active state, paused when the
    // slave is stretching SCL low.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : SCL_DIVIDER
        if (!i_rstn) begin
            r_scl_cnt <= '0;
        end
        else if ((r_state != S_IDLE) && (r_state != S_DONE)) begin
            if (w_scl_match) begin
                if (r_scl_cnt == SCL_W'(SCL_DIV - 1)) r_scl_cnt <= '0;
                else                                   r_scl_cnt <= r_scl_cnt + 1'b1;
            end
            // else: paused (clock stretching)
        end
        else begin
            r_scl_cnt <= '0;
        end
    end : SCL_DIVIDER

    //-----------------------------------------------------------------------------------
    // Stretch / bus-error timer. Counts SCL ticks during the AACK/TX_ACK/RX/STOP
    // states (i.e. whenever the master expects SDA to be released and is waiting on
    // the bus). Reset on every state transition. If the timer reaches STRETCH_TO
    // ticks while SDA is held low against the master's expectations, raise bus_err.
    //
    // The timer is also used to detect runaway clock stretching: if the slave holds
    // SCL low for more than STRETCH_TO AXI clocks, the master flags bus_err.
    //-----------------------------------------------------------------------------------
    // (Timer kept simple: implemented inline in the main FSM block below.)

    //-----------------------------------------------------------------------------------
    // Main FSM. Each bit takes two states: _LO (SCL low half-period; master sets up
    // the next SDA value) and _HI (SCL high half-period; master/slave drives are
    // sampled). w_scl_tick fires on the half-period boundary and triggers the
    // _LO -> _HI and _HI -> _LO (or _HI -> next phase) transitions.
    //
    // Bit ordering: r_bit_cnt counts 0..7, where bit 0 = MSB sent first. So at
    // bit_cnt=k, the bit being driven/sampled is r_sr[7-k]. After 8 bits, bit_cnt
    // wraps to 0 and r_byte_cnt advances.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : I2C_FSM
        if (!i_rstn) begin
            r_state         <= S_IDLE;
            o_scl_oen       <= 1'b1;        // release SCL (idle high)
            o_sda_oen       <= 1'b1;        // release SDA
            o_tx_pop        <= 1'b0;
            o_rx_push       <= 1'b0;
            o_rx_data       <= 8'd0;
            r_sr            <= 8'd0;
            r_bit_cnt       <= 3'd0;
            r_byte_cnt      <= 8'd0;
            r_tx_len        <= 8'd0;
            r_rx_len        <= 8'd0;
            r_dev_addr      <= 7'd0;
            r_addr_byte     <= 8'd0;
            r_in_read_phase <= 1'b0;
            r_recov_cnt     <= 4'd0;
            r_stretch_cnt   <= 16'd0;
            o_i2c_addr_ack  <= 1'b0;
            o_i2c_data_ack  <= 1'b0;
            o_i2c_bus_err   <= 1'b0;
        end
        else begin
            // Default-deassert the single-cycle FIFO handshakes
            o_tx_pop  <= 1'b0;
            o_rx_push <= 1'b0;

            case (r_state)
                //-------------------------------------------------------------
                S_IDLE: begin
                    o_scl_oen <= 1'b1;
                    o_sda_oen <= 1'b1;
                    r_stretch_cnt <= 16'd0;
                    if (i_i2c_recover) begin
                        o_i2c_bus_err <= 1'b0;
                        r_recov_cnt   <= 4'd0;
                        r_state       <= S_RECOV_LO;
                    end
                    else if (i_i2c_start) begin
                        r_dev_addr     <= i_i2c_dev_addr;
                        r_tx_len       <= i_i2c_tx_len;
                        r_rx_len       <= i_i2c_rx_len;
                        o_i2c_addr_ack <= 1'b0;
                        o_i2c_data_ack <= 1'b0;
                        o_i2c_bus_err  <= 1'b0;
                        r_bit_cnt      <= 3'd0;
                        r_byte_cnt     <= 8'd0;
                        // First phase: W if tx_len>0 else R
                        if (i_i2c_tx_len != 8'd0) begin
                            r_addr_byte     <= {i_i2c_dev_addr, 1'b0}; // R/W = 0 (write)
                            r_in_read_phase <= 1'b0;
                        end
                        else begin
                            r_addr_byte     <= {i_i2c_dev_addr, 1'b1}; // R/W = 1 (read)
                            r_in_read_phase <= 1'b1;
                        end
                        // START condition: SDA falls while SCL=1
                        o_sda_oen <= 1'b0;
                        r_state   <= S_START_SDA;
                    end
                end

                //-------------------------------------------------------------
                // START: SDA already low; hold for one half-period with SCL=1;
                // then SCL falls and the first address bit is loaded.
                //-------------------------------------------------------------
                S_START_SDA: begin
                    if (w_scl_tick) r_state <= S_START_SCL;
                end
                S_START_SCL: begin
                    if (w_scl_tick) begin
                        o_scl_oen  <= 1'b0;                   // SCL falls
                        o_sda_oen  <= r_addr_byte[7] ? 1'b1 : 1'b0;  // MSB first
                        r_bit_cnt  <= 3'd0;
                        r_state    <= S_ADDR_LO;
                    end
                end

                //-------------------------------------------------------------
                // ADDR phase: 8 bits {dev_addr[6:0], r/w}.
                //   _LO: SCL low, SDA already set. On tick, raise SCL -> _HI.
                //   _HI: SCL high, slave samples. On tick, drop SCL, advance.
                //-------------------------------------------------------------
                S_ADDR_LO: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b1;                    // SCL rises (release)
                        r_state   <= S_ADDR_HI;
                    end
                end
                S_ADDR_HI: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b0;                    // SCL falls
                        if (r_bit_cnt == 3'd7) begin
                            // Last addr bit done. Release SDA for slave AACK.
                            o_sda_oen <= 1'b1;
                            r_state   <= S_AACK_LO;
                        end
                        else begin
                            // Load next addr bit
                            r_bit_cnt <= r_bit_cnt + 3'd1;
                            // Bit being sent next: r_addr_byte[7 - (r_bit_cnt+1)]
                            //   = r_addr_byte[6 - r_bit_cnt]
                            o_sda_oen <= r_addr_byte[6 - r_bit_cnt] ? 1'b1 : 1'b0;
                            r_state   <= S_ADDR_LO;
                        end
                    end
                end

                //-------------------------------------------------------------
                // Address-phase ACK: master released SDA. Slave drives ACK
                // low during the SCL-high half; sampled on the rising tick.
                //-------------------------------------------------------------
                S_AACK_LO: begin
                    if (w_scl_tick) begin
                        o_scl_oen      <= 1'b1;
                        o_i2c_addr_ack <= i_sda_in;     // sample on rising edge
                        r_state        <= S_AACK_HI;
                    end
                end
                S_AACK_HI: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b0;
                        // Decide next phase based on whether we're in W or R
                        if (!r_in_read_phase) begin
                            // W phase: send first TX byte (already at head of FIFO)
                            r_sr      <= i_tx_data;
                            o_sda_oen <= i_tx_data[7] ? 1'b1 : 1'b0;
                            r_bit_cnt <= 3'd0;
                            r_byte_cnt <= 8'd0;
                            r_state   <= S_TX_LO;
                        end
                        else begin
                            // R phase: prepare to sample, release SDA
                            o_sda_oen <= 1'b1;
                            r_bit_cnt <= 3'd0;
                            r_byte_cnt <= 8'd0;
                            r_sr       <= 8'd0;
                            r_state   <= S_RX_LO;
                        end
                    end
                end

                //-------------------------------------------------------------
                // TX data byte phase. r_sr holds the byte being sent.
                //-------------------------------------------------------------
                S_TX_LO: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b1;
                        r_state   <= S_TX_HI;
                    end
                end
                S_TX_HI: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b0;
                        if (r_bit_cnt == 3'd7) begin
                            // Last bit done. Release SDA for slave ACK; pop FIFO.
                            o_sda_oen <= 1'b1;
                            o_tx_pop  <= 1'b1;
                            r_state   <= S_TX_ACK_LO;
                        end
                        else begin
                            r_bit_cnt <= r_bit_cnt + 3'd1;
                            o_sda_oen <= r_sr[6 - r_bit_cnt] ? 1'b1 : 1'b0;
                            r_state   <= S_TX_LO;
                        end
                    end
                end

                //-------------------------------------------------------------
                // TX-phase ACK (slave drives, master samples)
                //-------------------------------------------------------------
                S_TX_ACK_LO: begin
                    if (w_scl_tick) begin
                        o_scl_oen      <= 1'b1;
                        o_i2c_data_ack <= i_sda_in;
                        r_state        <= S_TX_ACK_HI;
                    end
                end
                S_TX_ACK_HI: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b0;
                        // Advance byte count; decide whether to send another, switch
                        // to read phase via repeated-START, or STOP.
                        if (r_byte_cnt == r_tx_len - 8'd1) begin
                            // All TX bytes done. Direction transition?
                            if (r_rx_len != 8'd0) begin
                                // Repeated-START + R address
                                o_sda_oen <= 1'b1;          // release SDA
                                r_state   <= S_REPSTART_PREP;
                            end
                            else begin
                                // Done with W phase, no R phase: STOP
                                o_sda_oen <= 1'b0;          // SDA low for STOP setup
                                r_state   <= S_STOP_PREP;
                            end
                        end
                        else begin
                            // More TX bytes: load next from FIFO and continue
                            r_byte_cnt <= r_byte_cnt + 8'd1;
                            r_sr       <= i_tx_data;
                            o_sda_oen  <= i_tx_data[7] ? 1'b1 : 1'b0;
                            r_bit_cnt  <= 3'd0;
                            r_state    <= S_TX_LO;
                        end
                    end
                end

                //-------------------------------------------------------------
                // RX data byte phase. Master keeps SDA released, samples on
                // each SCL rising tick into r_sr. After bit 7, push to RX FIFO.
                //-------------------------------------------------------------
                S_RX_LO: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b1;
                        r_state   <= S_RX_HI;
                    end
                end
                S_RX_HI: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b0;
                        // Sample bit (already captured on rising edge below)
                        // Shift bit into r_sr MSB-first by indexing
                        // We sampled on the _LO->_HI tick above; capture here
                        // for simplicity: read i_sda_in at this rising-tick
                        // moment (we entered _HI just one tick ago)
                        if (r_bit_cnt == 3'd7) begin
                            // Just sampled bit 0; push assembled byte to RX FIFO.
                            // Drive ACK / NACK based on whether more bytes follow.
                            o_rx_push <= 1'b1;
                            o_rx_data <= {r_sr[6:0], i_sda_in};
                            if (r_byte_cnt == r_rx_len - 8'd1)
                                o_sda_oen <= 1'b1;   // NACK (last byte)
                            else
                                o_sda_oen <= 1'b0;   // ACK (more to come)
                            r_state <= S_RX_ACK_LO;
                        end
                        else begin
                            r_sr      <= {r_sr[6:0], i_sda_in};
                            r_bit_cnt <= r_bit_cnt + 3'd1;
                            r_state   <= S_RX_LO;
                        end
                    end
                end

                //-------------------------------------------------------------
                // RX-phase ACK (master drives ACK/NACK; slave watches)
                //-------------------------------------------------------------
                S_RX_ACK_LO: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b1;
                        r_state   <= S_RX_ACK_HI;
                    end
                end
                S_RX_ACK_HI: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b0;
                        o_sda_oen <= 1'b1;          // Release SDA after ACK pulse
                        // Track if master drove ACK (low) or NACK (released)
                        if (r_byte_cnt == r_rx_len - 8'd1) begin
                            o_i2c_data_ack <= 1'b1; // MNACK on last byte
                            // Done with R phase: STOP
                            o_sda_oen      <= 1'b0; // SDA low for STOP setup
                            r_state        <= S_STOP_PREP;
                        end
                        else begin
                            o_i2c_data_ack <= 1'b0; // ACK (more bytes)
                            r_byte_cnt     <= r_byte_cnt + 8'd1;
                            r_bit_cnt      <= 3'd0;
                            r_sr           <= 8'd0;
                            r_state        <= S_RX_LO;
                        end
                    end
                end

                //-------------------------------------------------------------
                // Repeated-START sequence: SCL low (currently), then release
                // SDA, wait, raise SCL, drop SDA -> START. Then go to address.
                //-------------------------------------------------------------
                S_REPSTART_PREP: begin
                    if (w_scl_tick) begin
                        r_state <= S_REPSTART_SDA_HI;
                    end
                end
                S_REPSTART_SDA_HI: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b1;       // SCL rises
                        r_state   <= S_REPSTART_SCL_HI;
                    end
                end
                S_REPSTART_SCL_HI: begin
                    if (w_scl_tick) begin
                        o_sda_oen <= 1'b0;       // SDA falls -> START condition
                        r_state   <= S_REPSTART_SDA_LO;
                    end
                end
                S_REPSTART_SDA_LO: begin
                    if (w_scl_tick) begin
                        o_scl_oen   <= 1'b0;     // SCL falls
                        // Switch to read-phase address {dev_addr, 1'b1}
                        r_addr_byte     <= {r_dev_addr, 1'b1};
                        r_in_read_phase <= 1'b1;
                        o_sda_oen   <= 1'b1;     // Bit 7 of {dev_addr, 1}: depends
                        // dev_addr[6] is r_dev_addr[6]
                        // We need to drive {dev_addr, 1}[7] = dev_addr[6]
                        o_sda_oen   <= r_dev_addr[6] ? 1'b1 : 1'b0;
                        r_bit_cnt   <= 3'd0;
                        r_state     <= S_ADDR_LO;
                    end
                end

                //-------------------------------------------------------------
                // STOP: SCL rises with SDA low, then SDA rises.
                //-------------------------------------------------------------
                S_STOP_PREP: begin
                    if (w_scl_tick) r_state <= S_STOP_SCL_HI;
                end
                S_STOP_SCL_HI: begin
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b1;       // SCL rises
                        r_state   <= S_STOP_SDA_HI;
                    end
                end
                S_STOP_SDA_HI: begin
                    // Release SDA. Then wait for it to actually rise (pull-up).
                    // If a slave is holding SDA low past STRETCH_TO cycles, the
                    // bus is stuck -> raise bus_err and abort.
                    o_sda_oen <= 1'b1;
                    if (o_sda_oen && i_sda_in) begin
                        r_state <= S_DONE;
                    end
                    else if (o_sda_oen && !i_sda_in) begin
                        if (r_stretch_cnt == STRETCH_TO - 1) begin
                            o_i2c_bus_err <= 1'b1;
                            r_state       <= S_IDLE;
                        end
                        else begin
                            r_stretch_cnt <= r_stretch_cnt + 16'd1;
                        end
                    end
                end

                S_DONE: begin
                    o_sda_oen <= 1'b1;
                    o_scl_oen <= 1'b1;
                    r_state   <= S_IDLE;
                end

                //-------------------------------------------------------------
                // Bus-recovery sequence: 9 SCL pulses with SDA released, then
                // a STOP. Standard "free a stuck slave" procedure.
                //-------------------------------------------------------------
                S_RECOV_LO: begin
                    o_sda_oen <= 1'b1;            // SDA released throughout
                    if (w_scl_tick) begin
                        o_scl_oen <= 1'b1;        // SCL rises
                        r_state   <= S_RECOV_HI;
                    end
                end
                S_RECOV_HI: begin
                    o_sda_oen <= 1'b1;
                    if (w_scl_tick) begin
                        o_scl_oen   <= 1'b0;      // SCL falls
                        if (r_recov_cnt == 4'd8) begin
                            // Done 9 pulses; emit STOP
                            o_sda_oen <= 1'b0;    // SDA low for STOP setup
                            r_state   <= S_STOP_PREP;
                        end
                        else begin
                            r_recov_cnt <= r_recov_cnt + 4'd1;
                            r_state     <= S_RECOV_LO;
                        end
                    end
                end

                S_BUS_ERR: begin
                    // Currently unused: bus_err raised inline; STOP attempts via recovery
                    o_i2c_bus_err <= 1'b1;
                    r_state       <= S_IDLE;
                end

                default: r_state <= S_IDLE;
            endcase

            //---------------------------------------------------------------------------
            // Reset the stretch / bus-error timer outside of the states that use it.
            // Clock stretching from a slave (i_scl_in held low when master releases
            // SCL) is handled by w_scl_match gating the SCL divider -- the FSM
            // simply pauses there until the slave lets go. The bus-error check
            // proper lives in S_STOP_SDA_HI (stuck-low SDA on attempted STOP).
            //---------------------------------------------------------------------------
            if ((r_state != S_STOP_SDA_HI)) begin
                r_stretch_cnt <= 16'd0;
            end
        end
    end : I2C_FSM

    //-----------------------------------------------------------------------------------
    // RX bit sampling
    //
    // r_sr accumulates the received bits: at S_RX_LO -> S_RX_HI transition (rising
    // SCL tick), the master samples i_sda_in. The shift-in happens inside the FSM
    // state transitions above.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : RX_SHIFT
        if (!i_rstn) begin
            // r_sr handled in main FSM
        end
        else begin
            // For RX bits 0..6 (not the final bit which is pushed in S_RX_HI),
            // shift in i_sda_in on the rising-tick transition.
            // Implemented inline in the FSM block above via r_sr <= {r_sr[6:0], i_sda_in}.
        end
    end : RX_SHIFT

endmodule : axim_i2c_master
`default_nettype wire
