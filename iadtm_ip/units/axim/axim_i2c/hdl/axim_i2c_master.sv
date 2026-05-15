//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_i2c_master.sv
//  Module:      axim_i2c_master
//  Description:
//      Single-byte I2C master FSM. Generates the canonical 7-bit-address +
//      single-byte data + STOP transaction:
//
//          START -> ADDR[6:0] + R/W -> ADDR_ACK -> DATA[7:0] -> DATA_ACK -> STOP
//
//      Writes drive `i_i2c_wdata` onto SDA during the DATA phase; reads
//      release SDA and capture the slave's drive into `o_i2c_rdata`, then
//      MNACK (master-NACK) the byte to terminate the read.
//
//      SDA is presented as an open-drain pair: `o_sda_oen` is the active-low
//      drive enable (0 = pull SDA low; 1 = release / high-Z via external
//      pull-up) and `i_sda_in` is the bus value sampled back. SCL is a
//      push-pull output -- no clock-stretching support.
//
//      `i_i2c_start` is a one-cycle pulse sampled in I2C_IDLE.
//      `o_i2c_done = 1` while the FSM is idle.
//      Active-low asynchronous reset.
//
//  Date:        2026-05-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_i2c_master
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int SCL_DIV = 4                   // AXI clocks per SCL half-period
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // System clock
    input  wire         i_rstn,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Controller Interface                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_i2c_start,            // One-cycle pulse to begin a transaction
    output wire         o_i2c_done,             // 1 = idle / ready
    input  wire [6:0]   i_i2c_dev_addr,         // 7-bit I2C device address
    input  wire         i_i2c_rw,               // 0 = write, 1 = read
    input  wire [7:0]   i_i2c_wdata,            // Byte to transmit on writes
    output reg  [7:0]   o_i2c_rdata,            // Captured byte on reads
    output reg          o_i2c_addr_ack,         // 0 = slave ACK'd address, 1 = NACK
    output reg          o_i2c_data_ack,         // 0 = slave ACK'd write data, 1 = NACK (writes only)
    //------------------------------------------//---------------------------------------
    // I2C Bus                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output reg          o_scl,                  // SCL (push-pull; idles high)
    output reg          o_sda_oen,              // SDA active-low drive enable
                                                //   (0 = drive low, 1 = release)
    input  wire         i_sda_in                // SDA value sampled from the bus
);

    //-----------------------------------------------------------------------------------
    //  Local parameters - state encodings
    //-----------------------------------------------------------------------------------
    localparam logic [4:0] I2C_IDLE      = 5'd0;
    localparam logic [4:0] I2C_START_SDA = 5'd1;  // SDA low; hold while SCL=1
    localparam logic [4:0] I2C_START_SCL = 5'd2;  // SCL falls, pre-load addr[6]
    localparam logic [4:0] I2C_ABIT6     = 5'd3;
    localparam logic [4:0] I2C_ABIT5     = 5'd4;
    localparam logic [4:0] I2C_ABIT4     = 5'd5;
    localparam logic [4:0] I2C_ABIT3     = 5'd6;
    localparam logic [4:0] I2C_ABIT2     = 5'd7;
    localparam logic [4:0] I2C_ABIT1     = 5'd8;
    localparam logic [4:0] I2C_ABIT0     = 5'd9;
    localparam logic [4:0] I2C_ARW       = 5'd10; // R/W bit (= r_addr_byte[0])
    localparam logic [4:0] I2C_AACK      = 5'd11; // Address-phase slave ACK
    localparam logic [4:0] I2C_DBIT7     = 5'd12;
    localparam logic [4:0] I2C_DBIT6     = 5'd13;
    localparam logic [4:0] I2C_DBIT5     = 5'd14;
    localparam logic [4:0] I2C_DBIT4     = 5'd15;
    localparam logic [4:0] I2C_DBIT3     = 5'd16;
    localparam logic [4:0] I2C_DBIT2     = 5'd17;
    localparam logic [4:0] I2C_DBIT1     = 5'd18;
    localparam logic [4:0] I2C_DBIT0     = 5'd19;
    localparam logic [4:0] I2C_DACK      = 5'd20; // Slave ACK (writes) / master MNACK (reads)
    localparam logic [4:0] I2C_STOP_SCL  = 5'd21; // SCL rises before SDA (STOP setup)
    localparam logic [4:0] I2C_STOP_SDA  = 5'd22; // SDA rises while SCL=1 (STOP)
    localparam logic [4:0] I2C_DONE      = 5'd23;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [4:0] r_state;                          // Current FSM state
    reg  [7:0] r_addr_byte;                      // {dev_addr[6:0], r/w} captured for this txn
    reg  [7:0] r_wdata;                          // Captured i_i2c_wdata for this txn
    reg        r_is_read;                        // Captured i_i2c_rw for this txn

    localparam int SCL_W = $clog2(SCL_DIV + 1);
    reg  [SCL_W-1:0] r_scl_cnt;                  // SCL half-period counter
    wire             w_scl_tick = (r_scl_cnt == SCL_W'(SCL_DIV - 1));

    // Done = idle. Combinational so the wrapper can gate i_i2c_start with it.
    assign o_i2c_done = (r_state == I2C_IDLE);

    //-----------------------------------------------------------------------------------
    // SCL divider - free-runs while the FSM is in an active state. Held at 0 while
    // the FSM is in I2C_IDLE / I2C_DONE so the first w_scl_tick after entering a
    // transaction is deterministic.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : SCL_DIVIDER
        if (!i_rstn) begin
            r_scl_cnt <= '0;
        end
        else if ((r_state != I2C_IDLE) && (r_state != I2C_DONE)) begin
            if (w_scl_tick) r_scl_cnt <= '0;
            else            r_scl_cnt <= r_scl_cnt + 1'b1;
        end
        else begin
            r_scl_cnt <= '0;
        end
    end : SCL_DIVIDER

    //-----------------------------------------------------------------------------------
    // I2C state machine.
    //
    // Bit-state invariant (writes):
    //   - At state entry: SCL=0, SDA already driven for this bit.
    //   - tick with o_scl=0  -> SCL rises (slave samples SDA).
    //   - tick with o_scl=1  -> SCL falls, load next SDA value, advance to next state.
    //
    // For reads, the master keeps SDA released (oen=1) throughout DBIT7..DBIT0 and
    // samples `i_sda_in` on the SCL rising-edge tick (when o_scl=0 just before
    // toggling). DACK on reads = MNACK (master keeps SDA released = high).
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : I2C_FSM
        if (!i_rstn) begin
            r_state        <= I2C_IDLE;
            o_scl          <= 1'b1;
            o_sda_oen      <= 1'b1;      // Release SDA
            r_addr_byte    <= 8'd0;
            r_wdata        <= 8'd0;
            r_is_read      <= 1'b0;
            o_i2c_rdata    <= 8'd0;
            o_i2c_addr_ack <= 1'b0;      // Reset to "ACK / no error"; updated by AACK
            o_i2c_data_ack <= 1'b0;
        end
        else begin
            case (r_state)
                //-------------------------------------------------------------
                // Idle: wait for one-cycle start pulse
                //-------------------------------------------------------------
                I2C_IDLE: begin
                    o_scl     <= 1'b1;
                    o_sda_oen <= 1'b1;   // Release SDA
                    if (i_i2c_start) begin
                        r_addr_byte    <= {i_i2c_dev_addr, i_i2c_rw};
                        r_wdata        <= i_i2c_wdata;
                        r_is_read      <= i_i2c_rw;
                        o_sda_oen      <= 1'b0;  // Pull SDA low (START setup)
                        o_i2c_addr_ack <= 1'b1;  // Pre-clear (NACK) until ACK observed
                        o_i2c_data_ack <= 1'b1;
                        o_i2c_rdata    <= 8'd0;
                        r_state        <= I2C_START_SDA;
                    end
                end

                //-------------------------------------------------------------
                // START condition: SDA already low; hold one half-period
                // with SCL=1, then drop SCL.
                //-------------------------------------------------------------
                I2C_START_SDA: begin
                    if (w_scl_tick) r_state <= I2C_START_SCL;
                end
                I2C_START_SCL: begin
                    if (w_scl_tick) begin
                        o_scl     <= 1'b0;                              // SCL falls
                        // Drive (or release) SDA for addr bit 6 (= dev_addr MSB)
                        // r_addr_byte = {dev_addr[6:0], rw}, so dev_addr[6] = r_addr_byte[7]
                        o_sda_oen <= r_addr_byte[7] ? 1'b1 : 1'b0;
                        r_state   <= I2C_ABIT6;
                    end
                end

                //-------------------------------------------------------------
                // Address bit phases (7 bits + R/W). Each toggles SCL once
                // per tick. On the SCL falling tick, advance to the next state
                // and pre-load the next bit on SDA.
                //-------------------------------------------------------------
                // Each ABITx state drives dev_addr[x] = r_addr_byte[x+1]; on the
                // falling SCL tick load the NEXT bit into o_sda_oen.
                I2C_ABIT6: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (o_scl) begin
                            o_sda_oen <= r_addr_byte[6] ? 1'b1 : 1'b0;
                            r_state   <= I2C_ABIT5;
                        end
                    end
                end
                I2C_ABIT5: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (o_scl) begin
                            o_sda_oen <= r_addr_byte[5] ? 1'b1 : 1'b0;
                            r_state   <= I2C_ABIT4;
                        end
                    end
                end
                I2C_ABIT4: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (o_scl) begin
                            o_sda_oen <= r_addr_byte[4] ? 1'b1 : 1'b0;
                            r_state   <= I2C_ABIT3;
                        end
                    end
                end
                I2C_ABIT3: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (o_scl) begin
                            o_sda_oen <= r_addr_byte[3] ? 1'b1 : 1'b0;
                            r_state   <= I2C_ABIT2;
                        end
                    end
                end
                I2C_ABIT2: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (o_scl) begin
                            o_sda_oen <= r_addr_byte[2] ? 1'b1 : 1'b0;
                            r_state   <= I2C_ABIT1;
                        end
                    end
                end
                I2C_ABIT1: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (o_scl) begin
                            o_sda_oen <= r_addr_byte[1] ? 1'b1 : 1'b0;
                            r_state   <= I2C_ABIT0;
                        end
                    end
                end
                I2C_ABIT0: begin
                    // Load R/W bit (= r_addr_byte[0]) for the I2C_ARW state
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (o_scl) begin
                            o_sda_oen <= r_addr_byte[0] ? 1'b1 : 1'b0;
                            r_state   <= I2C_ARW;
                        end
                    end
                end
                I2C_ARW: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (o_scl) begin
                            o_sda_oen <= 1'b1;       // Release SDA for slave ACK
                            r_state   <= I2C_AACK;
                        end
                    end
                end

                //-------------------------------------------------------------
                // Address-phase ACK: master releases SDA, pulses SCL.
                //   - On the rising tick (o_scl was 0): sample i_sda_in.
                //     0 = ACK, 1 = NACK.
                //   - On the falling tick (o_scl was 1): drive data bit 7
                //     (or keep SDA released for reads), advance.
                //-------------------------------------------------------------
                I2C_AACK: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl) begin
                            o_i2c_addr_ack <= i_sda_in;  // Capture slave ACK/NACK
                        end
                        if (o_scl) begin
                            if (r_is_read) o_sda_oen <= 1'b1;
                            else           o_sda_oen <= r_wdata[7] ? 1'b1 : 1'b0;
                            r_state   <= I2C_DBIT7;
                        end
                    end
                end

                //-------------------------------------------------------------
                // Data bit phases.
                //   Writes: master drives r_wdata[i] on SDA.
                //   Reads:  master keeps SDA released, samples i_sda_in on
                //           the SCL rising tick into o_i2c_rdata[i].
                //-------------------------------------------------------------
                I2C_DBIT7: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl && r_is_read) o_i2c_rdata[7] <= i_sda_in;
                        if (o_scl) begin
                            if (r_is_read) o_sda_oen <= 1'b1;
                            else           o_sda_oen <= r_wdata[6] ? 1'b1 : 1'b0;
                            r_state   <= I2C_DBIT6;
                        end
                    end
                end
                I2C_DBIT6: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl && r_is_read) o_i2c_rdata[6] <= i_sda_in;
                        if (o_scl) begin
                            if (r_is_read) o_sda_oen <= 1'b1;
                            else           o_sda_oen <= r_wdata[5] ? 1'b1 : 1'b0;
                            r_state   <= I2C_DBIT5;
                        end
                    end
                end
                I2C_DBIT5: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl && r_is_read) o_i2c_rdata[5] <= i_sda_in;
                        if (o_scl) begin
                            if (r_is_read) o_sda_oen <= 1'b1;
                            else           o_sda_oen <= r_wdata[4] ? 1'b1 : 1'b0;
                            r_state   <= I2C_DBIT4;
                        end
                    end
                end
                I2C_DBIT4: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl && r_is_read) o_i2c_rdata[4] <= i_sda_in;
                        if (o_scl) begin
                            if (r_is_read) o_sda_oen <= 1'b1;
                            else           o_sda_oen <= r_wdata[3] ? 1'b1 : 1'b0;
                            r_state   <= I2C_DBIT3;
                        end
                    end
                end
                I2C_DBIT3: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl && r_is_read) o_i2c_rdata[3] <= i_sda_in;
                        if (o_scl) begin
                            if (r_is_read) o_sda_oen <= 1'b1;
                            else           o_sda_oen <= r_wdata[2] ? 1'b1 : 1'b0;
                            r_state   <= I2C_DBIT2;
                        end
                    end
                end
                I2C_DBIT2: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl && r_is_read) o_i2c_rdata[2] <= i_sda_in;
                        if (o_scl) begin
                            if (r_is_read) o_sda_oen <= 1'b1;
                            else           o_sda_oen <= r_wdata[1] ? 1'b1 : 1'b0;
                            r_state   <= I2C_DBIT1;
                        end
                    end
                end
                I2C_DBIT1: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl && r_is_read) o_i2c_rdata[1] <= i_sda_in;
                        if (o_scl) begin
                            if (r_is_read) o_sda_oen <= 1'b1;
                            else           o_sda_oen <= r_wdata[0] ? 1'b1 : 1'b0;
                            r_state   <= I2C_DBIT0;
                        end
                    end
                end
                I2C_DBIT0: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl && r_is_read) o_i2c_rdata[0] <= i_sda_in;
                        if (o_scl) begin
                            // End of data byte. Release SDA so slave can ACK
                            // (writes), or so master can MNACK (reads).
                            o_sda_oen <= 1'b1;
                            r_state   <= I2C_DACK;
                        end
                    end
                end

                //-------------------------------------------------------------
                // Data-phase ACK / MNACK.
                //   Writes: slave drives SDA; master samples on rising edge.
                //   Reads:  master keeps SDA released = MNACK to terminate.
                //-------------------------------------------------------------
                I2C_DACK: begin
                    if (w_scl_tick) begin
                        o_scl <= ~o_scl;
                        if (!o_scl && !r_is_read) begin
                            o_i2c_data_ack <= i_sda_in;   // Capture slave ACK/NACK
                        end
                        if (o_scl) begin
                            o_sda_oen <= 1'b0;            // Drive SDA low (STOP setup)
                            r_state   <= I2C_STOP_SCL;
                        end
                    end
                end

                //-------------------------------------------------------------
                // STOP: SCL rises first (SDA still low), then SDA rises.
                //-------------------------------------------------------------
                I2C_STOP_SCL: begin
                    if (w_scl_tick) begin
                        o_scl   <= 1'b1;
                        r_state <= I2C_STOP_SDA;
                    end
                end
                I2C_STOP_SDA: begin
                    if (w_scl_tick) begin
                        o_sda_oen <= 1'b1;   // Release SDA -> rises via pull-up
                        r_state   <= I2C_DONE;
                    end
                end

                I2C_DONE: begin
                    o_sda_oen <= 1'b1;
                    r_state   <= I2C_IDLE;
                end

                default: r_state <= I2C_IDLE;
            endcase
        end
    end : I2C_FSM

endmodule : axim_i2c_master
`default_nettype wire
