//---------------------------------------------------------------------------------------
// File Name: cmod_a7_top.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Top-Level Module for the Digilent Cmod A7-35T Board: the shared tg16 core
//              running the 8 KB test card, its master clock from an MMCM, 2 bits a color
//              of the VGA picture on the JA Pmod. Not yet built or run (HW-025).
//---------------------------------------------------------------------------------------
`default_nettype none
module cmod_a7_top
#(  //----------------------------------//-----------------------------------------------
    // The 8 KB test card (Vivado runs in tg16/)
    parameter CARTRIDGE_HEX = "../../../../iadtm_ip/units/consoles/tg16/sw/tg16_test_card.hex"
) ( //----------------------------------//-----------------------------------------------
    input  wire       sysclk,           // 12 MHz Clock Input
    input  wire       btn0,             // Reset button (Active High)
    input  wire [1:0] ckey_n,           // External CKEY switches (Active Low, wired to GND): Run, I
    output wire [1:0] led,              // LED0 frame blink, LED1 MMCM locked
    output wire [7:0] ja                // [0]=hsync [1]=vsync [3:2]=r [5:4]=g [7:6]=b
);

    //-----------------------------------------------------------------------------------
    // 21.48 MHz master clock: 12 MHz x 64 = 768 MHz VCO, / 35.75 (0.03 % fast)
    //-----------------------------------------------------------------------------------
    wire       w_clk, w_locked, w_fb, w_clk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 83.333 ),
        .DIVCLK_DIVIDE    ( 1      ),
        .CLKFBOUT_MULT_F  ( 64.0   ),
        .CLKOUT0_DIVIDE_F ( 35.75  )
    ) u_mmcm (
        .CLKIN1   ( sysclk      ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg ( .I ( w_clk_unbuf ), .O ( w_clk ) );

    logic [3:0] r_rst_sr;
    logic [1:0][1:0] r_key_s;
    logic [5:0] r_blink_cnt;
    logic       r_blink, r_frame_q;
    wire        w_frame;
    wire [7:0]  w_r, w_g, w_b;

    always_ff @(posedge w_clk) begin
        if (btn0 || !w_locked) r_rst_sr <= '0;
        else                   r_rst_sr <= {r_rst_sr[2:0], 1'b1};
        r_key_s   <= {r_key_s[0], ~ckey_n};
        r_frame_q <= w_frame;
        if (!r_rst_sr[3]) begin
            r_blink_cnt <= '0; r_blink <= 1'b0;
        end else if (w_frame != r_frame_q) begin
            if (r_blink_cnt == 6'd29) begin r_blink_cnt <= '0; r_blink <= !r_blink; end
            else r_blink_cnt <= r_blink_cnt + 6'd1;
        end
    end

    assign led     = {w_locked, r_blink};
    assign ja[3:2] = w_r[7:6];
    assign ja[5:4] = w_g[7:6];
    assign ja[7:6] = w_b[7:6];

    tg16 #(
        .CARTRIDGE_ENA ( 1'b1           ),
        .CARTRIDGE_HEX ( CARTRIDGE_HEX  ),
        .CART_BYTES    ( 8192           )
    ) core (
        .i_clk       ( w_clk                         ),
        .i_rst_n     ( r_rst_sr[3]                   ),
        .i_pad       ( {r_key_s[1][0], 2'b00, r_key_s[1][1], 4'b0000} ),  // Run, I
        .i_cart_we   ( 1'b0                          ),
        .i_cart_wadr ( 13'd0                         ),
        .i_cart_wdat ( 8'h00                         ),
        .o_vga_hsync ( ja[0]                         ),
        .o_vga_vsync ( ja[1]                         ),
        .o_vga_de    (                               ),
        .o_vga_r     ( w_r                           ),
        .o_vga_g     ( w_g                           ),
        .o_vga_b     ( w_b                           ),
        .o_audio     (                               ),
        .o_frame     ( w_frame                       ),
        .o_gpio      (                               ));

endmodule : cmod_a7_top

`default_nettype wire
