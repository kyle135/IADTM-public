// Author: Kyle D. Gilsdorf
//--------------------------------------------------------------------------------------
// File:        nes_2c02_rgb.svh
// Description: 2C02 colour functions, included inside nes_2c02_background and
//              nes_2c02_framebuffer (no include guard: each module needs its own copy).
//              A pixel's colour is 9 bits, {emphasis[2:0], index[5:0]}: the PPUMASK
//              emphasis bits (7:5) and the palette index after greyscale (bit 0).
//              f_rgb_color converts it to 24-bit RGB.
//--------------------------------------------------------------------------------------

    function automatic [23:0] f_rgb(input [5:0] index);
        begin
            case (index)
                6'h00: f_rgb = 24'h757575;
                6'h01: f_rgb = 24'h271B8F;
                6'h02: f_rgb = 24'h0000AB;
                6'h03: f_rgb = 24'h47009F;
                6'h04: f_rgb = 24'h8F0077;
                6'h05: f_rgb = 24'hAB0013;
                6'h06: f_rgb = 24'hA70000;
                6'h07: f_rgb = 24'h7F0B00;
                6'h08: f_rgb = 24'h432F00;
                6'h09: f_rgb = 24'h004700;
                6'h0A: f_rgb = 24'h005100;
                6'h0B: f_rgb = 24'h003F17;
                6'h0C: f_rgb = 24'h1B3F5F;
                6'h0D, 6'h0E, 6'h0F: f_rgb = 24'h000000;
                6'h10: f_rgb = 24'hBCBCBC;
                6'h11: f_rgb = 24'h0073EF;
                6'h12: f_rgb = 24'h233BEF;
                6'h13: f_rgb = 24'h8300F3;
                6'h14: f_rgb = 24'hBF00BF;
                6'h15: f_rgb = 24'hE7005B;
                6'h16: f_rgb = 24'hDB2B00;
                6'h17: f_rgb = 24'hCB4F0F;
                6'h18: f_rgb = 24'h8B7300;
                6'h19: f_rgb = 24'h009700;
                6'h1A: f_rgb = 24'h00AB00;
                6'h1B: f_rgb = 24'h00933B;
                6'h1C: f_rgb = 24'h00838B;
                6'h1D, 6'h1E, 6'h1F: f_rgb = 24'h000000;
                6'h20: f_rgb = 24'hFFFFFF;
                6'h21: f_rgb = 24'h3FBFFF;
                6'h22: f_rgb = 24'h5F97FF;
                6'h23: f_rgb = 24'hA78BFD;
                6'h24: f_rgb = 24'hF77BFF;
                6'h25: f_rgb = 24'hFF77B7;
                6'h26: f_rgb = 24'hFF7763;
                6'h27: f_rgb = 24'hFF9B3B;
                6'h28: f_rgb = 24'hF3BF3F;
                6'h29: f_rgb = 24'h83D313;
                6'h2A: f_rgb = 24'h4FDF4B;
                6'h2B: f_rgb = 24'h58F898;
                6'h2C: f_rgb = 24'h00EBDB;
                6'h2D, 6'h2E, 6'h2F: f_rgb = 24'h000000;
                6'h30: f_rgb = 24'hFFFFFF;
                6'h31: f_rgb = 24'hABE7FF;
                6'h32: f_rgb = 24'hC7D7FF;
                6'h33: f_rgb = 24'hD7CBFF;
                6'h34: f_rgb = 24'hFFC7FF;
                6'h35: f_rgb = 24'hFFC7DB;
                6'h36: f_rgb = 24'hFFBFB3;
                6'h37: f_rgb = 24'hFFDBAB;
                6'h38: f_rgb = 24'hFFE7A3;
                6'h39: f_rgb = 24'hE3FFA3;
                6'h3A: f_rgb = 24'hABF3BF;
                6'h3B: f_rgb = 24'hB3FFCF;
                6'h3C: f_rgb = 24'h9FFFF3;
                default: f_rgb = 24'h000000;
            endcase
        end
    endfunction

    function automatic [8:0] f_color(input [5:0] index, input [7:0] mask);
        begin
            // Greyscale (PPUMASK bit 0) keeps only the index's row: AND $30.
            f_color = {mask[7:5], mask[0] ? {index[5:4], 4'b0000} : index};
        end
    endfunction

    function automatic [23:0] f_rgb_color(input [8:0] color);
        reg [23:0] rgb;
        reg [7:0] red;
        reg [7:0] green;
        reg [7:0] blue;
        begin
            rgb = f_rgb(color[5:0]);
            red = rgb[23:16];
            green = rgb[15:8];
            blue = rgb[7:0];
            if (color[6]) begin
                green = 8'((green * 10'd3) >> 2);
                blue = 8'((blue * 10'd3) >> 2);
            end
            if (color[7]) begin
                red = 8'((red * 10'd3) >> 2);
                blue = 8'((blue * 10'd3) >> 2);
            end
            if (color[8]) begin
                red = 8'((red * 10'd3) >> 2);
                green = 8'((green * 10'd3) >> 2);
            end
            f_rgb_color = {red, green, blue};
        end
    endfunction
