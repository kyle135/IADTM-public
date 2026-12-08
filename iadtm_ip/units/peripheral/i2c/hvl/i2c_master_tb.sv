//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        i2c_master_tb.sv
// Module:      i2c_master_tb
// Description: Directed, self-checking testbench for the i2c_master core.
//
//              Models a 7-bit I2C slave as a clocked FSM on a wired-AND
//              open-drain bus (i_scl_in = master SCL; i_sda_in = master SDA AND
//              slave SDA). The slave detects START/STOP, matches its address,
//              ACKs, sinks written bytes, and sources read bytes MSB-first.
//              Tests: a 2-byte write, a 2-byte read, and the NACK policy (a
//              NACK on an address or written data byte ends the transaction
//              with a STOP). Runs under Verilator (`make verilator_all`).
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module i2c_master_tb;

    localparam int      SCL_DIV = 4;
    localparam [6:0]    SADDR   = 7'h50;   // slave address the model responds to

    logic        clk = 1'b0;
    logic        rst_n;
    logic        i2c_start, i2c_recover;
    wire         i2c_done;
    wire         i2c_bus_err, i2c_arb_lost, i2c_addr_ack, i2c_data_ack;
    logic        i2c_addr10;
    logic [9:0]  i2c_dev_addr;
    logic [7:0]  i2c_tx_len, i2c_rx_len;
    wire         tx_pop;
    logic [7:0]  tx_data;
    wire         rx_push;
    wire  [7:0]  rx_data;
    wire         scl_oen, sda_oen;

    int pass_count = 0, fail_count = 0;

    always #5 clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Open-drain bus: master and slave can each only pull low (wired-AND).
    //-----------------------------------------------------------------------------------
    logic slv_sda_oen = 1'b1;              // slave SDA drive (1 = release)
    wire  scl_bus = scl_oen;               // no clock stretching in this model
    wire  sda_bus = sda_oen & slv_sda_oen;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    i2c_master #(.SCL_DIV(SCL_DIV)) dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_i2c_start(i2c_start), .i_i2c_recover(i2c_recover),
        .o_i2c_done(i2c_done), .o_i2c_bus_err(i2c_bus_err),
        .o_i2c_arb_lost(i2c_arb_lost), .o_i2c_addr_ack(i2c_addr_ack),
        .o_i2c_data_ack(i2c_data_ack), .i_i2c_addr10(i2c_addr10),
        .i_i2c_dev_addr(i2c_dev_addr), .i_i2c_tx_len(i2c_tx_len),
        .i_i2c_rx_len(i2c_rx_len),
        .o_tx_pop(tx_pop), .i_tx_data(tx_data),
        .o_rx_push(rx_push), .o_rx_data(rx_data),
        .o_scl_oen(scl_oen), .i_scl_in(scl_bus),
        .o_sda_oen(sda_oen), .i_sda_in(sda_bus)
    );

    //-----------------------------------------------------------------------------------
    // TX FIFO model (master pops after each byte) and RX capture.
    //-----------------------------------------------------------------------------------
    logic [7:0] tx_mem [0:15];
    int         tx_idx = 0;
    assign tx_data = tx_mem[tx_idx];
    always @(posedge clk) if (tx_pop) tx_idx <= tx_idx + 1;

    logic [7:0] rx_mem [0:15];
    int         rx_n = 0;
    always @(posedge clk) if (rx_push) begin rx_mem[rx_n] <= rx_data; rx_n <= rx_n + 1; end

    //-----------------------------------------------------------------------------------
    // I2C slave model (7-bit). Clocked FSM sampling the wired-AND bus.
    //-----------------------------------------------------------------------------------
    localparam [3:0] SL_IDLE=0, SL_ADDR=1, SL_AACK=2, SL_AACK2=3,
                     SL_WR=4, SL_WACK=5, SL_WACK2=6,
                     SL_RD_SETUP=7, SL_RD=8, SL_RACK=9;
    reg [3:0]  sl;
    reg [7:0]  sl_sr;
    reg [3:0]  sl_bit;
    reg        sl_rw;
    reg        sl_mack;
    reg        scl_r, sda_r;
    logic [7:0] slv_wr_mem [0:15];
    int         slv_wr_n = 0;
    logic [7:0] slv_rd_mem [0:15];
    int         slv_rd_idx = 0;
    int         slv_nack_wr_at   = -1;   // NACK the written byte with this index (-1 = ACK all)
    logic       slv_nack_rd_addr = 1'b0; // 1 = ACK the W address but NACK the R address

    wire scl_rise =  scl_bus & ~scl_r;
    wire scl_fall = ~scl_bus &  scl_r;
    wire sda_fall = ~sda_bus &  sda_r & scl_bus;   // START
    wire sda_rise =  sda_bus & ~sda_r & scl_bus;   // STOP
    wire slv_hit  = (sl_sr[7:1] == SADDR) && !(sl_sr[0] && slv_nack_rd_addr);

    // START and STOP conditions seen on the bus.
    int n_start = 0, n_stop = 0;
    always @(posedge clk) begin
        if (sda_fall) n_start <= n_start + 1;
        if (sda_rise) n_stop  <= n_stop  + 1;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sl <= SL_IDLE; slv_sda_oen <= 1'b1; sl_bit <= 0; sl_sr <= 0;
            scl_r <= 1'b1; sda_r <= 1'b1; slv_wr_n <= 0; slv_rd_idx <= 0;
        end else begin
            scl_r <= scl_bus; sda_r <= sda_bus;
            if (sda_fall) begin                     // START (or repeated START)
                sl <= SL_ADDR; sl_bit <= 0; sl_sr <= 0; slv_sda_oen <= 1'b1;
            end else if (sda_rise) begin            // STOP
                sl <= SL_IDLE; slv_sda_oen <= 1'b1;
            end else begin
                case (sl)
                    SL_ADDR: if (scl_rise) begin
                        sl_sr  <= {sl_sr[6:0], sda_bus};
                        sl_bit <= sl_bit + 1;
                        if (sl_bit == 7) sl <= SL_AACK;
                    end
                    SL_AACK: if (scl_fall) begin
                        sl_rw <= sl_sr[0];
                        if (slv_hit) slv_sda_oen <= 1'b0;              // ACK
                        sl <= SL_AACK2;
                    end
                    SL_AACK2: if (scl_fall) begin
                        slv_sda_oen <= 1'b1;                           // release ACK
                        if (!slv_hit)   sl <= SL_IDLE;
                        else if (sl_rw)          sl <= SL_RD_SETUP;
                        else begin sl <= SL_WR; sl_bit <= 0; sl_sr <= 0; end
                    end
                    // ---- master write -> slave receive ----
                    SL_WR: if (scl_rise) begin
                        sl_sr  <= {sl_sr[6:0], sda_bus};
                        sl_bit <= sl_bit + 1;
                        if (sl_bit == 7) sl <= SL_WACK;
                    end
                    SL_WACK: if (scl_fall) begin
                        slv_wr_mem[slv_wr_n] <= sl_sr; slv_wr_n <= slv_wr_n + 1;
                        slv_sda_oen <= (slv_wr_n == slv_nack_wr_at);   // ACK (0) or NACK (1)
                        sl <= SL_WACK2;
                    end
                    SL_WACK2: if (scl_fall) begin
                        slv_sda_oen <= 1'b1; sl_bit <= 0; sl_sr <= 0; sl <= SL_WR;
                    end
                    // ---- master read -> slave source ----
                    SL_RD_SETUP: begin
                        sl_sr       <= slv_rd_mem[slv_rd_idx];
                        slv_sda_oen <= slv_rd_mem[slv_rd_idx][7];      // MSB first
                        sl_bit      <= 0;
                        sl          <= SL_RD;
                    end
                    SL_RD: if (scl_fall) begin
                        if (sl_bit == 7) begin
                            slv_sda_oen <= 1'b1;                       // release for M-ACK
                            sl <= SL_RACK;
                        end else begin
                            slv_sda_oen <= sl_sr[6 - sl_bit];         // next bit
                            sl_bit <= sl_bit + 1;
                        end
                    end
                    SL_RACK: begin
                        if (scl_rise) sl_mack <= sda_bus;             // capture M-ACK/NACK
                        if (scl_fall) begin                           // advance on fall so the
                            if (sl_mack == 1'b0) begin                // next byte's MSB is set up
                                slv_rd_idx <= slv_rd_idx + 1;         // during the following SCL-low
                                sl <= SL_RD_SETUP;
                            end else begin
                                sl <= SL_IDLE;                        // master NACK -> last byte
                            end
                        end
                    end
                    default: sl <= SL_IDLE;
                endcase
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    task automatic check(input string name, input logic cond);
        if (cond) begin pass_count++; $display("[PASS] %s", name); end
        else      begin fail_count++; $display("[FAIL] %s", name); end
    endtask

    task automatic run_i2c(input [9:0] dev, input [7:0] txl, input [7:0] rxl);
        @(negedge clk);
        i2c_dev_addr = dev; i2c_tx_len = txl; i2c_rx_len = rxl; i2c_addr10 = 1'b0;
        i2c_start = 1'b1;
        @(negedge clk); i2c_start = 1'b0;
        wait (i2c_done == 1'b0);
        wait (i2c_done == 1'b1);
        repeat (4) @(negedge clk);
    endtask

    initial begin
        rst_n = 1'b0; i2c_start = 1'b0; i2c_recover = 1'b0;
        i2c_dev_addr = '0; i2c_tx_len = '0; i2c_rx_len = '0; i2c_addr10 = 1'b0;
        tx_mem[0]=8'hDE; tx_mem[1]=8'hAD; tx_mem[2]=8'h00;
        slv_rd_mem[0]=8'hBE; slv_rd_mem[1]=8'hEF;
        repeat (6) @(negedge clk);
        check("T0 idle: o_i2c_done high", i2c_done === 1'b1);
        rst_n = 1'b1;
        repeat (4) @(negedge clk);

        // T1 - write 2 bytes to 0x50
        run_i2c(10'h050, 8'd2, 8'd0);
        check("T1 write: addr ACKed",            i2c_addr_ack === 1'b0);
        check("T1 write: no bus error",          i2c_bus_err  === 1'b0);
        check("T1 write: slave got 2 bytes",     slv_wr_n === 2);
        check("T1 write: byte0 == 0xDE",         slv_wr_mem[0] === 8'hDE);
        check("T1 write: byte1 == 0xAD",         slv_wr_mem[1] === 8'hAD);
        check("T1 write: back to idle",          i2c_done === 1'b1);

        // T2 - read 2 bytes from 0x50 (slave sources 0xBE, 0xEF)
        rx_n = 0;
        run_i2c(10'h050, 8'd0, 8'd2);
        check("T2 read: addr ACKed",             i2c_addr_ack === 1'b0);
        check("T2 read: master pushed 2 bytes",  rx_n === 2);
        check("T2 read: byte0 == 0xBE",          rx_mem[0] === 8'hBE);
        check("T2 read: byte1 == 0xEF",          rx_mem[1] === 8'hEF);
        check("T2 read: no bus error",           i2c_bus_err === 1'b0);

        // T3 - address an absent slave: the NACK on the address ends the
        // transaction with a STOP, before any data byte is popped
        tx_idx = 0; slv_wr_n = 0; n_start = 0; n_stop = 0;
        run_i2c(10'h055, 8'd3, 8'd0);
        check("T3 wrong addr: addr NACKed",       i2c_addr_ack === 1'b1);
        check("T3 wrong addr: no TX byte popped", tx_idx === 0);
        check("T3 wrong addr: one START, one STOP", n_start === 1 && n_stop === 1);
        check("T3 wrong addr: no bus error",      i2c_bus_err === 1'b0);
        check("T3 wrong addr: back to idle",      i2c_done === 1'b1);

        // T4 - slave NACKs the 2nd of 3 written bytes: the master stops and the
        // 3rd byte is never popped or sent; the data NACK is kept
        tx_mem[0]=8'hDE; tx_mem[1]=8'hAD; tx_mem[2]=8'hBE;
        tx_idx = 0; slv_wr_n = 0; n_start = 0; n_stop = 0; slv_nack_wr_at = 1;
        run_i2c(10'h050, 8'd3, 8'd0);
        slv_nack_wr_at = -1;
        check("T4 data NACK: addr ACKed",         i2c_addr_ack === 1'b0);
        check("T4 data NACK: data NACKed",        i2c_data_ack === 1'b1);
        check("T4 data NACK: slave got 2 bytes",  slv_wr_n === 2);
        check("T4 data NACK: 2 popped, 3rd left", tx_idx === 2);
        check("T4 data NACK: one START, one STOP", n_start === 1 && n_stop === 1);
        check("T4 data NACK: no bus error",       i2c_bus_err === 1'b0);
        check("T4 data NACK: back to idle",       i2c_done === 1'b1);

        // T5 - the next transaction starts clean: the NACK flags are cleared
        tx_idx = 0; slv_wr_n = 0; n_start = 0; n_stop = 0;
        run_i2c(10'h050, 8'd2, 8'd0);
        check("T5 after NACK: addr ACKed",        i2c_addr_ack === 1'b0);
        check("T5 after NACK: data ACKed",        i2c_data_ack === 1'b0);
        check("T5 after NACK: slave got 2 bytes", slv_wr_n === 2);
        check("T5 after NACK: byte0 == 0xDE",     slv_wr_mem[0] === 8'hDE);
        check("T5 after NACK: byte1 == 0xAD",     slv_wr_mem[1] === 8'hAD);

        // T6 - read from an absent slave: no 0xFF bytes reach the RX FIFO
        rx_n = 0; n_start = 0; n_stop = 0;
        run_i2c(10'h055, 8'd0, 8'd2);
        check("T6 absent read: addr NACKed",      i2c_addr_ack === 1'b1);
        check("T6 absent read: nothing pushed",   rx_n === 0);
        check("T6 absent read: one START, one STOP", n_start === 1 && n_stop === 1);

        // T7 - write-then-read whose written byte is NACKed: no repeated START, no read
        tx_idx = 0; slv_wr_n = 0; rx_n = 0; n_start = 0; n_stop = 0; slv_nack_wr_at = 0;
        run_i2c(10'h050, 8'd1, 8'd2);
        slv_nack_wr_at = -1;
        check("T7 W-R data NACK: addr ACKed",     i2c_addr_ack === 1'b0);
        check("T7 W-R data NACK: data NACKed",    i2c_data_ack === 1'b1);
        check("T7 W-R data NACK: nothing read",   rx_n === 0);
        check("T7 W-R data NACK: no repeated START", n_start === 1 && n_stop === 1);

        // T8 - write-then-read whose read address is NACKed after the repeated START
        tx_idx = 0; slv_wr_n = 0; rx_n = 0; n_start = 0; n_stop = 0; slv_nack_rd_addr = 1'b1;
        run_i2c(10'h050, 8'd1, 8'd2);
        slv_nack_rd_addr = 1'b0;
        check("T8 R addr NACK: read address NACKed", i2c_addr_ack === 1'b1);
        check("T8 R addr NACK: written byte ACKed",  i2c_data_ack === 1'b0);
        check("T8 R addr NACK: slave got 1 byte",    slv_wr_n === 1);
        check("T8 R addr NACK: nothing read",        rx_n === 0);
        check("T8 R addr NACK: repeated START, one STOP", n_start === 2 && n_stop === 1);
        check("T8 R addr NACK: back to idle",        i2c_done === 1'b1);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[i2c_master_tb] SIMULATION PASS");
        else                 $display("[i2c_master_tb] SIMULATION FAIL");
        if (fail_count != 0) $fatal(1, "i2c_master_tb: %0d checks failed", fail_count);
        $finish;
    end

    initial begin
        #5000000;
        $fatal(1, "i2c_master_tb: timeout (no completion)");
    end

endmodule : i2c_master_tb
`default_nettype wire
