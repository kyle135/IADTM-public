//---------------------------------------------------------------------------------------
// File Name: tg16_vce.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Video Color Encoder (VCE) Module
//
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_vce
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_clk,               // Clock
    input  wire        i_pixel_clk,         // Pixel Clock
    input  wire        i_rst_n,              // Asynchronous Reset (Active Low)
    //--------------------------------------//-------------------------------------------
    // VCE Signals                          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_cpu_acc,        // CPU Access Enable
    input  wire        i_cpu_wr,         // CPU Write Enable
    input  wire [2:0]  i_cpu_adr,          // CPU Address
    input  wire [7:0]  i_cpu_wdat,         // CPU Write Data
    output logic [7:0] o_cpu_rdat,         // CPU Read Data
    input  wire [8:0]  i_pixel,             // Pixel Index
    input  wire        i_active,            // Active Video Signal
    output logic       o_pixel_ce,          // Pixel Clock Enable   
    output logic [7:0] o_red,               // Red Color Component
    output logic [7:0] o_green,             // Green Color Component
    output logic [7:0] o_blue               // Blue Color Component
);

    //--------------------------------------------------------------------------------
    // Local Parameters
    //--------------------------------------------------------------------------------

    //--------------------------------------------------------------------------------
    // Internal Signals
    //--------------------------------------------------------------------------------
    logic [7:0] r_control;                      // VCE Control Register
    logic [8:0] r_palette_adr;                  // VCE Palette Address Register
    logic [7:0] r_palette_low;                  // VCE Palette Low Register
    logic [1:0] r_init_state;                   // VCE Palette Initialization State
    logic [1:0] r_dot_phase;                    // VCE Dot Phase Counter
    logic [1:0] w_dot_terminal;                 // VCE Dot Phase Terminal Value
    logic [8:0] w_ram_adr;                      // VCE Palette RAM Address
    logic [8:0] w_ram_wdat;                     // VCE Palette RAM Write Data
    logic       w_ram_wr;                       // VCE Palette RAM Write Enable
    wire [8:0]  w_cpu_palette_dat;              // VCE Palette RAM Read Data
    wire [8:0]  w_pixel_color;                  // VCE Palette RAM Read Data for the Current Pixel

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always_comb begin
        w_ram_adr = r_palette_adr;
        w_ram_wdat = {i_cpu_wdat[0], r_palette_low};
        w_ram_wr = i_cpu_acc && i_cpu_wr && (i_cpu_adr == 3'd5);

        case (r_init_state)
            2'd0: begin
                w_ram_adr = 9'h035;
                w_ram_wdat = 9'b0_001_110_00;
                w_ram_wr = 1'b1;
            end
            2'd1: begin
                w_ram_adr = 9'h0A2;
                w_ram_wdat = 9'b1_000_001_11;
                w_ram_wr = 1'b1;
            end
            2'd2: begin
                w_ram_adr = 9'h1B3;
                w_ram_wdat = 9'b0_110_000_01;
                w_ram_wr = 1'b1;
            end
            default: begin
            end
        endcase
    end

    always_comb begin
        case (r_control[1:0])
            2'b00: w_dot_terminal = 2'd3;
            2'b01: w_dot_terminal = 2'd2;
            default: w_dot_terminal = 2'd1;
        endcase

        case (i_cpu_adr)
            3'd0: o_cpu_rdat = r_control;
            3'd2: o_cpu_rdat = r_palette_adr[7:0];
            3'd3: o_cpu_rdat = {7'h7F, r_palette_adr[8]};
            3'd4: o_cpu_rdat = w_cpu_palette_dat[7:0];
            3'd5: o_cpu_rdat = {7'h7F, w_cpu_palette_dat[8]};
            default: o_cpu_rdat = 8'hFF;
        endcase

        if (i_active) begin
            o_red = {w_pixel_color[5:3], w_pixel_color[5:3], w_pixel_color[5:4]};
            o_green = {w_pixel_color[8:6], w_pixel_color[8:6], w_pixel_color[8:7]};
            o_blue = {w_pixel_color[2:0], w_pixel_color[2:0], w_pixel_color[2:1]};
        end
        else begin
            o_red = 8'h00;
            o_green = 8'h00;
            o_blue = 8'h00;
        end
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_control <= 8'h00;
            r_palette_adr <= 9'h000;
            r_palette_low <= 8'h00;
            r_init_state <= 2'd0;
        end
        else begin
            if (r_init_state != 2'd3)
                r_init_state <= r_init_state + 1'b1;

            if (i_cpu_acc) begin
                if (i_cpu_wr) begin
                    case (i_cpu_adr)
                        3'd0: r_control <= i_cpu_wdat;
                        3'd2: r_palette_adr[7:0] <= i_cpu_wdat;
                        3'd3: r_palette_adr[8] <= i_cpu_wdat[0];
                        3'd4: r_palette_low <= i_cpu_wdat;
                        3'd5: begin
                            r_palette_adr <= r_palette_adr + 1'b1;
                        end
                        default: begin
                        end
                    endcase
                end
                else if (i_cpu_adr == 3'd5)
                    r_palette_adr <= r_palette_adr + 1'b1;
            end
        end
    end

    always_ff @(posedge i_pixel_clk) begin
        if (!i_rst_n) begin
            r_dot_phase <= 2'd0;
            o_pixel_ce <= 1'b0;
        end
        else begin
            o_pixel_ce <= 1'b0;
            if (r_dot_phase == w_dot_terminal) begin
                r_dot_phase <= 2'd0;
                o_pixel_ce <= 1'b1;
            end
            else begin
                r_dot_phase <= r_dot_phase + 1'b1;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .D          ( 9                 ), // Data Width
        .N          ( 512               ), // Number of Entries
        .A          ( 9                 ), // Address Width
        .REGISTERED( 1'b1               )) // Registered Output
    u_palette_ram                          //-------------------------------------------
    (   //---------------------------------//-------------------------------------------
        // Port A: CPU Access              // Size & Descriptions
        //---------------------------------//-------------------------------------------
        .i_aclk     ( i_clk             ), // [ 1] Clock
        .i_arst_n    ( i_rst_n            ), // [ 1] Asynchronous Reset (Active Low)
        .i_aadr     ( w_ram_adr     ), // [ 9] Address
        .i_aena     ( 1'b1              ), // [ 1] Enable
        .i_awena    ( w_ram_wr       ), // [ 1] Write Enable
        .i_awstrb   ( 2'b01             ), // [ 2] Write Strobe
        .i_awdat    ( w_ram_wdat       ), // [ 9] Write Data
        .o_ardat    ( w_cpu_palette_dat), // [ 9] Read Data
        //---------------------------------//--------------------------------------------
        // Port B: Pixel Access            // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_bclk     ( i_pixel_clk       ), // [ 1] Clock
        .i_brst_n    ( i_rst_n            ), // [ 1] Asynchronous Reset (Active Low)
        .i_badr     ( i_pixel           ), // [ 9] Address
        .i_bena     ( 1'b1              ), // [ 1] Enable
        .i_bwena    ( 1'b0              ), // [ 1] Write Enable
        .i_bwstrb   ( 2'b00             ), // [ 2] Write Strobe
        .i_bwdat    ( 9'h000            ), // [ 9] Write Data
        .o_brdat    ( w_pixel_color     ));// [ 9] Read Data

endmodule : tg16_vce
`default_nettype wire
