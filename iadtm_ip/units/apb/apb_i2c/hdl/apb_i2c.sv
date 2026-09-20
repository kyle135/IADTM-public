//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_i2c.sv
//  Module:      apb_i2c
//  Description:
//      APB slave register-mapped I2C master wrapper around `i2c_master`.
//      Exposes DEV_ADDR / LEN / WDATA / RDATA / CTRL / STATUS / IRQ / ADDR_CFG.
//
//  Date:        2026-06-03
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_i2c
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D            = 32,        // APB data width in bits
    parameter integer A            = 8,         // APB address width in bits
    parameter integer O            = 1,         // APB slave-select bus width
    parameter integer I            = 0,         // Slave index in i_pselx
    parameter integer SCL_DIV      = 4,         // Default clocks per SCL half-period
    parameter integer SCL_DIV_LOW  = SCL_DIV,   // Clocks while SCL is low
    parameter integer SCL_DIV_HIGH = SCL_DIV,   // Clocks while SCL is high
    parameter integer STRETCH_TO   = 1024,      // Stretch / bus timeout in SCL ticks
    parameter integer FIFO_DEPTH   = 16         // TX/RX FIFO depth (power of 2)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_pclk,              // APB clock
    input  wire            i_presetn,           // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // APB interface                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [A-1:0]    i_paddr,             // APB address
    input  wire [2:0]      i_pprot,             // APB protection bits (unused)
    input  wire [O-1:0]    i_pselx,             // APB select bus
    input  wire            i_penable,           // APB enable (access phase)
    input  wire            i_pwrite,            // APB direction (1=write)
    input  wire [D-1:0]    i_pwdata,            // APB write data
    input  wire [(D/8)-1:0] i_pstrb,            // APB byte strobes
    output logic           o_pready,            // APB ready
    output logic [D-1:0]   o_prdata,            // APB read data
    output logic           o_pslverr,           // APB slave error
    //------------------------------------------//---------------------------------------
    // I2C bus (open-drain)                     // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire            io_scl,              // I2C SCL line
    inout  wire            io_sda,              // I2C SDA line
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_irq                // Level-sensitive IRQ
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // XST 14.7 does not support the $clog2 system function in parameter
    // expressions; this is the standard Xilinx-template recursive-shift
    // replacement (same result, portable to every toolchain in this repo).
    function integer clogb2(input integer bit_depth);
        for (clogb2 = 0; bit_depth > 0; clogb2 = clogb2 + 1)
            bit_depth = bit_depth >> 1;
    endfunction

    localparam integer FIFO_W = clogb2(FIFO_DEPTH);
    localparam integer FIFO_C = FIFO_W + 1;

    localparam logic [A-1:0] ADDR_DEV_ADDR = 'h00;
    localparam logic [A-1:0] ADDR_WDATA    = 'h04;
    localparam logic [A-1:0] ADDR_RDATA    = 'h08;
    localparam logic [A-1:0] ADDR_CTRL     = 'h0C;
    localparam logic [A-1:0] ADDR_STATUS   = 'h10;
    localparam logic [A-1:0] ADDR_IRQ      = 'h14;
    localparam logic [A-1:0] ADDR_LEN      = 'h18;
    localparam logic [A-1:0] ADDR_ADDR_CFG = 'h1C;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registers                                    //-----------------------------------
    logic              r_start_request;             // Request to start I2C transaction
    logic              r_recover_request;           // Request to recover from bus error or arbitration loss
    logic              r_irq_pending;               // IRQ pending flag
    logic              r_irq_enable;                // IRQ enable flag
    logic              r_busy_prev;                 // Previous value of busy flag for edge detection
    logic              r_addr10;                    // 10-bit addressing mode flag
    logic [9:0]        r_dev_addr;                  // 10-bit I2C device address
    logic [7:0]        r_tx_len;                    // Number of bytes to transmit
    logic [7:0]        r_rx_len;                    // Number of bytes to receive
    logic [7:0]        r_tx_last;                   // Last byte written to TX FIFO (for APB readback)
    // TX/RX FIFOs                                  //-----------------------------------
    logic [7:0]        r_tx_buf [0:FIFO_DEPTH-1];   // TX FIFO buffer
    logic [7:0]        r_rx_buf [0:FIFO_DEPTH-1];   // RX FIFO buffer
    logic [FIFO_W-1:0] r_tx_wptr;                   // TX FIFO write pointer
    logic [FIFO_W-1:0] r_tx_rptr;                   // TX FIFO read pointer
    logic [FIFO_W-1:0] r_rx_wptr;                   // RX FIFO write pointer
    logic [FIFO_W-1:0] r_rx_rptr;                   // RX FIFO read pointer
    logic [FIFO_C-1:0] r_tx_count;                  // TX FIFO count
    logic [FIFO_C-1:0] r_rx_count;                  // RX FIFO count
    // APB interface signals                        //-----------------------------------
    logic              w_selected;                  // APB slave selected
    logic              w_access_phase;              // APB access phase
    logic              w_apb_write_en;              // APB write enable
    logic              w_apb_read_en;               // APB read enable
    logic              w_addr_valid;                // APB address valid
    logic              w_addr_oor;                  // APB address out of range
    // I2C interface signals                        //-----------------------------------
    logic              w_i2c_start;                 // Start I2C transaction
    logic              w_i2c_recover;               // Recover from bus error or arbitration loss
    logic              w_i2c_done;                  // I2C transaction done
    logic              w_i2c_bus_err;               // I2C bus error detected
    logic              w_i2c_arb_lost;              // I2C arbitration lost detected
    logic              w_i2c_addr_ack;              // I2C address ACK received
    logic              w_i2c_data_ack;              // I2C data ACK received
    // TX/RX FIFO interface signals                 //-----------------------------------   
    logic              w_tx_pop;                    // Pop from TX FIFO
    logic              w_rx_push;                   // Push to RX FIFO
    logic [7:0]        w_rx_data;                   // Data to push to RX FIFO 
    logic              w_scl_oen;                   // SCL open-drain output enable
    logic              w_sda_oen;                   // SDA open-drain output enable
    logic              w_scl_in;                    // SCL input
    logic              w_sda_in;                    // SDA input
    // Miscellaneous signals                        //-----------------------------------
    logic              w_busy;                      // Busy flag from I2C master
    logic              w_tx_full;                   // TX FIFO full flag
    logic              w_tx_empty;                  // TX FIFO empty flag
    logic              w_rx_full;                   // RX FIFO full flag    
    logic              w_rx_empty;                  // RX FIFO empty flag
    logic [7:0]        w_tx_head;                   // Head of TX FIFO (for I2C master)
    // FIFO push/pop control signals                //-----------------------------------
    logic              w_tx_apb_push;               // Push to TX FIFO from APB write
    logic              w_tx_core_pop;               // Pop from TX FIFO for I2C master
    logic              w_rx_core_push;              // Push to RX FIFO from I2C master
    logic              w_rx_apb_pop;                // Pop from RX FIFO for APB read
    // Unused signals (to avoid synthesis warnings) //-----------------------------------
    logic              w_unused_pprot;
    logic              w_unused_pstrb;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_selected     = i_pselx[I];
    assign w_access_phase = w_selected & i_penable;
    assign w_apb_write_en = w_access_phase & i_pwrite;
    assign w_apb_read_en  = w_access_phase & ~i_pwrite;

    assign w_addr_valid = (i_paddr == ADDR_DEV_ADDR) ||
                          (i_paddr == ADDR_WDATA)    ||
                          (i_paddr == ADDR_RDATA)    ||
                          (i_paddr == ADDR_CTRL)     ||
                          (i_paddr == ADDR_STATUS)   ||
                          (i_paddr == ADDR_IRQ)      ||
                          (i_paddr == ADDR_LEN)      ||
                          (i_paddr == ADDR_ADDR_CFG);

    assign w_addr_oor = w_apb_write_en && (i_paddr == ADDR_DEV_ADDR) && (i_pwdata[D-1:10] != '0);

    assign w_tx_full  = (r_tx_count == FIFO_C'(FIFO_DEPTH));
    assign w_tx_empty = (r_tx_count == '0);
    assign w_rx_full  = (r_rx_count == FIFO_C'(FIFO_DEPTH));
    assign w_rx_empty = (r_rx_count == '0);

    assign w_tx_head = r_tx_buf[r_tx_rptr];

    assign w_tx_apb_push = w_apb_write_en && (i_paddr == ADDR_WDATA) && i_pstrb[0] && !w_tx_full;
    assign w_tx_core_pop = w_tx_pop && !w_tx_empty;
    assign w_rx_core_push = w_rx_push && !w_rx_full;
    assign w_rx_apb_pop = w_apb_read_en && (i_paddr == ADDR_RDATA) && !w_rx_empty;

    assign w_i2c_start   = r_start_request & w_i2c_done;
    assign w_i2c_recover = r_recover_request & w_i2c_done;
    assign w_busy        = ~w_i2c_done;

    assign io_scl = w_scl_oen ? 1'bz : 1'b0;
    assign io_sda = w_sda_oen ? 1'bz : 1'b0;
    assign w_scl_in = io_scl;
    assign w_sda_in = io_sda;

    assign o_irq = r_irq_pending & r_irq_enable;
    assign w_unused_pprot = ^i_pprot;
    assign w_unused_pstrb = ^i_pstrb[(D/8)-1:1]; // only pstrb[0] gates the WDATA push

    // Explicit sensitivity list instead of always_comb/@(*): XST 14.7 tries
    // to auto-expand a wildcard sensitivity list and errors on "unexpected
    // r_rx_buf event" because r_rx_buf is a memory array (Verilog-2001 only
    // allows scalars/vectors in a sensitivity list, not memories) read below
    // via a variable index. Listing every actual scalar/vector dependency
    // by hand - and leaving r_rx_buf out, same as any Verilog-2001 design
    // reading a memory combinationally - avoids the auto-expansion entirely.
    always @(w_selected or w_access_phase or w_addr_valid or w_addr_oor or
             i_pwrite or i_paddr or r_dev_addr or r_tx_last or w_rx_empty or
             r_rx_rptr or r_start_request or r_recover_request or w_busy or
             w_i2c_addr_ack or w_i2c_data_ack or w_i2c_bus_err or w_tx_full or
             w_tx_empty or w_rx_full or w_i2c_arb_lost or r_tx_count or
             r_rx_count or r_irq_pending or r_irq_enable or r_tx_len or
             r_rx_len or r_addr10) begin : APB_READ_MUX
        o_pready  = 1'b1;
        o_prdata  = '0;
        o_pslverr = 1'b0;

        if (w_selected && w_access_phase) begin
            if (!w_addr_valid || w_addr_oor)
                o_pslverr = 1'b1;

            if (~i_pwrite) begin
                unique case (i_paddr)
                    ADDR_DEV_ADDR: begin
                        o_prdata[9:0] = r_dev_addr;
                    end

                    ADDR_WDATA: begin
                        o_prdata[7:0] = r_tx_last;
                    end

                    ADDR_RDATA: begin
                        if (!w_rx_empty)
                            o_prdata[7:0] = r_rx_buf[r_rx_rptr];
                    end

                    ADDR_CTRL: begin
                        o_prdata[0] = r_start_request;
                        o_prdata[2] = r_recover_request;
                    end

                    ADDR_STATUS: begin
                        o_prdata[0] = w_busy;
                        o_prdata[1] = w_i2c_addr_ack;
                        o_prdata[2] = w_i2c_data_ack;
                        o_prdata[3] = w_i2c_bus_err;
                        o_prdata[4] = w_tx_full;
                        o_prdata[5] = w_tx_empty;
                        o_prdata[6] = w_rx_full;
                        o_prdata[7] = w_rx_empty;
                        o_prdata[8] = w_i2c_arb_lost;
                        o_prdata[20:16] = r_tx_count;
                        o_prdata[28:24] = r_rx_count;
                    end

                    ADDR_IRQ: begin
                        o_prdata[0] = r_irq_pending;
                        o_prdata[1] = r_irq_enable;
                    end

                    ADDR_LEN: begin
                        o_prdata[7:0] = r_tx_len;
                        o_prdata[15:8] = r_rx_len;
                    end

                    ADDR_ADDR_CFG: begin
                        o_prdata[0] = r_addr10;
                    end

                    default: begin
                    end
                endcase
            end
        end
    end : APB_READ_MUX

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_pclk or negedge i_presetn) begin : REGS
        if (!i_presetn) begin
            r_start_request  <= 1'b0;
            r_recover_request <= 1'b0;
            r_irq_pending    <= 1'b0;
            r_irq_enable     <= 1'b0;
            r_busy_prev      <= 1'b0;
            r_addr10         <= 1'b0;
            r_dev_addr       <= 10'h000;
            r_tx_len         <= 8'h00;
            r_rx_len         <= 8'h00;
            r_tx_last        <= 8'h00;

            r_tx_wptr        <= '0;
            r_tx_rptr        <= '0;
            r_rx_wptr        <= '0;
            r_rx_rptr        <= '0;
            r_tx_count       <= '0;
            r_rx_count       <= '0;
        end
        else begin
            if (w_i2c_start)
                r_start_request <= 1'b0;

            if (w_i2c_recover)
                r_recover_request <= 1'b0;

            if (r_busy_prev && !w_busy)
                r_irq_pending <= 1'b1;

            if (w_apb_write_en) begin
                unique case (i_paddr)
                    ADDR_DEV_ADDR: begin
                        if (!w_addr_oor)
                            r_dev_addr <= i_pwdata[9:0];
                    end

                    ADDR_CTRL: begin
                        if (i_pwdata[0])
                            r_start_request <= 1'b1;

                        if (i_pwdata[1]) begin
                            r_tx_wptr  <= '0;
                            r_tx_rptr  <= '0;
                            r_rx_wptr  <= '0;
                            r_rx_rptr  <= '0;
                            r_tx_count <= '0;
                            r_rx_count <= '0;
                        end

                        if (i_pwdata[2])
                            r_recover_request <= 1'b1;
                    end

                    ADDR_IRQ: begin
                        if (i_pwdata[0])
                            r_irq_pending <= 1'b0;

                        r_irq_enable <= i_pwdata[1];
                    end

                    ADDR_LEN: begin
                        r_tx_len <= i_pwdata[7:0];
                        r_rx_len <= i_pwdata[15:8];
                    end

                    ADDR_ADDR_CFG: begin
                        r_addr10 <= i_pwdata[0];
                    end

                    default: begin
                    end
                endcase
            end

            // TX FIFO: APB push and I2C pop can happen in the same cycle.
            if (w_tx_apb_push) begin
                r_tx_buf[r_tx_wptr] <= i_pwdata[7:0];
                r_tx_wptr <= r_tx_wptr + FIFO_W'(1);
                r_tx_last <= i_pwdata[7:0];
            end

            if (w_tx_core_pop)
                r_tx_rptr <= r_tx_rptr + FIFO_W'(1);

            case ({w_tx_apb_push, w_tx_core_pop})
                2'b10: r_tx_count <= r_tx_count + FIFO_C'(1);
                2'b01: r_tx_count <= r_tx_count - FIFO_C'(1);
                default: begin
                end
            endcase

            // RX FIFO: I2C push and APB pop can happen in the same cycle.
            if (w_rx_core_push) begin
                r_rx_buf[r_rx_wptr] <= w_rx_data;
                r_rx_wptr <= r_rx_wptr + FIFO_W'(1);
            end

            if (w_rx_apb_pop)
                r_rx_rptr <= r_rx_rptr + FIFO_W'(1);

            case ({w_rx_core_push, w_rx_apb_pop})
                2'b10: r_rx_count <= r_rx_count + FIFO_C'(1);
                2'b01: r_rx_count <= r_rx_count - FIFO_C'(1);
                default: begin
                end
            endcase

            r_busy_prev <= w_busy;
        end
    end : REGS

    //-----------------------------------------------------------------------------------
    // Module instance
    //-----------------------------------------------------------------------------------
    i2c_master
    #(  .SCL_DIV      ( SCL_DIV      ),
        .SCL_DIV_LOW  ( SCL_DIV_LOW  ),
        .SCL_DIV_HIGH ( SCL_DIV_HIGH ),
        .STRETCH_TO   ( STRETCH_TO   ))
    u_i2c_master
    (   .i_clk          ( i_pclk         ),
        .i_rst_n         ( i_presetn      ),
        .i_i2c_start    ( w_i2c_start    ),
        .i_i2c_recover  ( w_i2c_recover  ),
        .o_i2c_done     ( w_i2c_done     ),
        .o_i2c_bus_err  ( w_i2c_bus_err  ),
        .o_i2c_arb_lost ( w_i2c_arb_lost ),
        .o_i2c_addr_ack ( w_i2c_addr_ack ),
        .o_i2c_data_ack ( w_i2c_data_ack ),
        .i_i2c_addr10   ( r_addr10       ),
        .i_i2c_dev_addr ( r_dev_addr     ),
        .i_i2c_tx_len   ( r_tx_len       ),
        .i_i2c_rx_len   ( r_rx_len       ),
        .o_tx_pop       ( w_tx_pop       ),
        .i_tx_data      ( w_tx_head      ),
        .o_rx_push      ( w_rx_push      ),
        .o_rx_data      ( w_rx_data      ),
        .o_scl_oen      ( w_scl_oen      ),
        .i_scl_in       ( w_scl_in       ),
        .o_sda_oen      ( w_sda_oen      ),
        .i_sda_in       ( w_sda_in       ));

endmodule : apb_i2c
`default_nettype wire
