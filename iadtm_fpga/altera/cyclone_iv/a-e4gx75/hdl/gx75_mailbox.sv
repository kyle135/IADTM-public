//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        gx75_mailbox.sv
//  Module:      gx75_mailbox
//  Description:
//      64 x 32-bit dual-clock block RAM shared by the CPU (AHB-Lite data port,
//      word accesses) and the host (BAR0, PCIe core clock). The board has no
//      UART, so this is how firmware and host talk. The RAM itself is the
//      clock-domain crossing; the two sides agree on which words each one writes
//      (see sw/src/gx75.h).
//
//      CPU side: same timing as gx75_ahb_ram's data port (read on the address-
//      phase edge; a read right after a write waits one cycle). Every write
//      stores the whole word.
//      Host side: read data one cycle after the address (as gx75_bar0_regs expects).
//
//      Doorbell (2026-12-25): a host write to word DOORBELL (48) rings it. The write
//      stores the word as usual and toggles r_h_ring (host clock); the CPU side
//      synchronizes the toggle (r_ring_s, three flops, no reset, so a CPU reset never
//      makes a ring of its own) and sets o_doorbell, which stays high until a CPU
//      write to the same word. A ring in the clock of that write wins. Rings that
//      come faster than the CPU clears them merge into one; the host waits for the
//      firmware's answer before ringing again (sw/fw/src/dbell.c).
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_mailbox
#(  parameter logic [5:0] DOORBELL = 6'd48      // Word whose host writes ring the doorbell
)
(   //------------------------------------------//---------------------------------------
    // CPU side (AHB-Lite)                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        clk,                     // CPU clock
    input  wire        rst_n,                   // Active-low reset
    input  wire        HSEL,
    input  wire        HWRITE,
    input  wire [1:0]  HTRANS,
    input  wire [31:0] HADDR,
    input  wire [31:0] HWDATA,
    input  wire        HREADY,
    output reg  [31:0] HRDATA,              // (driven from the RAM)
    output wire        HREADYOUT,
    output reg         o_doorbell,              // Rung by the host, cleared by a CPU write
    //------------------------------------------//---------------------------------------
    // Host side                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        h_clk,                   // PCIe core clock
    input  wire [5:0]  h_addr,                  // Word address
    input  wire        h_we,                    // Write
    input  wire [31:0] h_wdata,                 // Write data
    output reg  [31:0] h_q                      // Read data (next cycle)
);

    reg         r_dw, r_stall;
    reg  [5:0]  r_waddr, r_raddr;
    wire        w_accept = HREADY & HSEL & HTRANS[1];
    wire [5:0]  w_addr   = r_dw ? r_waddr : r_stall ? r_raddr : HADDR[7:2];
    wire [31:0] w_q_a, w_q_b;
    reg         r_h_ring = 1'b0;                // Host clock: toggles on each ring
    reg  [2:0]  r_ring_s = 3'b000;              // CPU clock: r_h_ring synchronized
    wire        w_ring   = r_ring_s[2] ^ r_ring_s[1];
    wire        w_clear  = r_dw & (r_waddr == DOORBELL);

    always @(posedge h_clk)
        if (h_we && h_addr == DOORBELL)
            r_h_ring <= ~r_h_ring;

    always @(posedge clk)
        r_ring_s <= {r_ring_s[1:0], r_h_ring};

    assign HREADYOUT = ~r_stall;
    always @(*) begin
        HRDATA = w_q_a;
        h_q    = w_q_b;
    end

    // Quartus does not infer a dual-clock true dual-port RAM, so instantiate it.
    altsyncram
    #(  .intended_device_family             ( "Cyclone IV GX"    ),
        .lpm_type                           ( "altsyncram"       ),
        .operation_mode                     ( "BIDIR_DUAL_PORT"  ),
        .width_a                            ( 32                 ),
        .widthad_a                          ( 6                  ),
        .numwords_a                         ( 64                 ),
        .width_b                            ( 32                 ),
        .widthad_b                          ( 6                  ),
        .numwords_b                         ( 64                 ),
        .outdata_reg_a                      ( "UNREGISTERED"     ),
        .outdata_reg_b                      ( "UNREGISTERED"     ),
        .address_reg_b                      ( "CLOCK1"           ),
        .indata_reg_b                       ( "CLOCK1"           ),
        .wrcontrol_wraddress_reg_b          ( "CLOCK1"           ),
        .read_during_write_mode_mixed_ports ( "DONT_CARE"        ),
        .read_during_write_mode_port_a      ( "NEW_DATA_NO_NBE_READ" ),
        .read_during_write_mode_port_b      ( "NEW_DATA_NO_NBE_READ" ),
        .power_up_uninitialized             ( "FALSE"            ),
        .ram_block_type                     ( "M9K"              ),
        .clock_enable_input_a               ( "BYPASS"           ),
        .clock_enable_input_b               ( "BYPASS"           ),
        .clock_enable_output_a              ( "BYPASS"           ),
        .clock_enable_output_b              ( "BYPASS"           ))
    u_ram
    (   .clock0    ( clk     ), .address_a ( w_addr  ), .wren_a ( r_dw ), .data_a ( HWDATA  ), .q_a ( w_q_a ),
        .clock1    ( h_clk   ), .address_b ( h_addr  ), .wren_b ( h_we ), .data_b ( h_wdata ), .q_b ( w_q_b ),
        .aclr0 (1'b0), .aclr1 (1'b0), .addressstall_a (1'b0), .addressstall_b (1'b0),
        .byteena_a (1'b1), .byteena_b (1'b1), .clocken0 (1'b1), .clocken1 (1'b1),
        .clocken2 (1'b1), .clocken3 (1'b1), .rden_a (1'b1), .rden_b (1'b1), .eccstatus ());

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_dw    <= 1'b0;
            r_stall <= 1'b0;
            r_waddr <= 6'd0;
            r_raddr <= 6'd0;
            o_doorbell <= 1'b0;
        end
        else begin
            o_doorbell <= w_ring | (o_doorbell & ~w_clear);
            r_dw    <= 1'b0;
            r_stall <= 1'b0;
            if (w_accept) begin
                if (HWRITE) begin
                    r_dw    <= 1'b1;
                    r_waddr <= HADDR[7:2];
                end
                else begin
                    r_raddr <= HADDR[7:2];
                    r_stall <= r_dw;
                end
            end
        end
    end

endmodule : gx75_mailbox
`default_nettype wire
