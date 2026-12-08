//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_vce.sv
//  Module:      tg16_vce
//  Description:
//      HuC6260 video color encoder: 512 9-bit colors (GGGRRRBBB), on the master clock.
//      CPU registers (A2:A0): 0 control (bits 1:0 the dot clock, 0 /4, 1 /3, 2/3 /2;
//      given to the VDC on o_dot_div), 2/3 color address low/high, 4/5 color data low/high.
//      A data low write is held until the high write, which stores the color and steps
//      the address; a data high read steps it too. Entries $000-$0FF are the background
//      palettes, $100-$1FF the sprite palettes ($100 is also the overscan color).
//      The pixel path: o_red / o_green / o_blue are i_pixel's color, three bits widened to
//      eight, two clocks after i_pixel (black when i_active was low).
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_vce
(   //--------------------------------------//-------------------------------------------
    // Clock and reset                      // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_clk,               // Master clock
    input  wire        i_rst_n,             // Active-low synchronous reset
    //--------------------------------------//-------------------------------------------
    // CPU port                             // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_cpu_acc,           // One clock per access
    input  wire        i_cpu_wr,            // The access is a write
    input  wire [2:0]  i_cpu_adr,           // A2:A0
    input  wire [7:0]  i_cpu_wdat,          // Write data
    output logic [7:0] o_cpu_rdat,          // Read data
    //--------------------------------------//-------------------------------------------
    // Pixels                               // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire  [1:0] o_dot_div,           // Control bits 1:0
    input  wire  [8:0] i_pixel,             // Color index
    input  wire        i_active,            // Inside the picture
    output logic [7:0] o_red,               // Two clocks after i_pixel
    output logic [7:0] o_green,
    output logic [7:0] o_blue
);

    logic [7:0] r_control;
    logic [8:0] r_palette_adr;
    logic [7:0] r_palette_low;
    logic       r_active_q;
    wire        w_ram_wr = i_cpu_acc && i_cpu_wr && (i_cpu_adr == 3'd5);
    wire  [8:0] w_cpu_palette_dat;
    wire  [8:0] w_pixel_color;

    assign o_dot_div = r_control[1:0];

    always_comb begin : READ
        case (i_cpu_adr)
            3'd0:    o_cpu_rdat = r_control;
            3'd2:    o_cpu_rdat = r_palette_adr[7:0];
            3'd3:    o_cpu_rdat = {7'h7F, r_palette_adr[8]};
            3'd4:    o_cpu_rdat = w_cpu_palette_dat[7:0];
            3'd5:    o_cpu_rdat = {7'h7F, w_cpu_palette_dat[8]};
            default: o_cpu_rdat = 8'hFF;
        endcase
    end : READ

    always_ff @(posedge i_clk) begin : REGS
        if (!i_rst_n) begin
            r_control <= 8'h00; r_palette_adr <= 9'h000; r_palette_low <= 8'h00;
            r_active_q <= 1'b0;
            o_red <= 8'h00; o_green <= 8'h00; o_blue <= 8'h00;
        end else begin
            if (i_cpu_acc) begin
                if (i_cpu_wr) begin
                    case (i_cpu_adr)
                        3'd0: r_control          <= i_cpu_wdat;
                        3'd2: r_palette_adr[7:0] <= i_cpu_wdat;
                        3'd3: r_palette_adr[8]   <= i_cpu_wdat[0];
                        3'd4: r_palette_low      <= i_cpu_wdat;
                        3'd5: r_palette_adr      <= r_palette_adr + 9'd1;
                        default: ;
                    endcase
                end else if (i_cpu_adr == 3'd5)
                    r_palette_adr <= r_palette_adr + 9'd1;
            end
            r_active_q <= i_active;
            if (r_active_q) begin
                o_red   <= {w_pixel_color[5:3], w_pixel_color[5:3], w_pixel_color[5:4]};
                o_green <= {w_pixel_color[8:6], w_pixel_color[8:6], w_pixel_color[8:7]};
                o_blue  <= {w_pixel_color[2:0], w_pixel_color[2:0], w_pixel_color[2:1]};
            end else begin
                o_red <= 8'h00; o_green <= 8'h00; o_blue <= 8'h00;
            end
        end
    end : REGS

    true_dual_port_memory
    #(  .D          ( 9                 ),
        .N          ( 512               ),
        .A          ( 9                 ),
        .REGISTERED ( 1'b1              ))
    u_palette_ram
    (   .i_aclk     ( i_clk             ), .i_arst_n ( 1'b1 ),
        .i_aadr     ( r_palette_adr     ), .i_aena   ( 1'b1 ), .i_awena ( w_ram_wr ),
        .i_awstrb   ( 2'b01             ), .i_awdat  ( {i_cpu_wdat[0], r_palette_low} ),
        .o_ardat    ( w_cpu_palette_dat ),
        .i_bclk     ( i_clk             ), .i_brst_n ( 1'b1 ),
        .i_badr     ( i_pixel           ), .i_bena   ( 1'b1 ), .i_bwena ( 1'b0 ),
        .i_bwstrb   ( 2'b00             ), .i_bwdat  ( 9'h000 ), .o_brdat ( w_pixel_color ));

endmodule : tg16_vce
`default_nettype wire
