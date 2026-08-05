`timescale 1ns/1ps
`default_nettype none
module tg16_vce (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire        i_cpu_access,
    input  wire        i_cpu_write,
    input  wire [2:0]  i_cpu_addr,
    input  wire [7:0]  i_cpu_wdata,
    output logic [7:0] o_cpu_rdata,
    input  wire [8:0]  i_pixel,
    input  wire        i_active,
    output logic       o_pixel_ce,
    output logic [7:0] o_red,
    output logic [7:0] o_green,
    output logic [7:0] o_blue
);
    logic [8:0] palette_ram [0:511];
    logic [7:0] r_control;
    logic [8:0] r_palette_address;
    logic [1:0] r_dot_phase;
    logic [1:0] w_dot_terminal;
    logic [8:0] w_color;
    integer index;

    initial begin
        for (index = 0; index < 512; index = index + 1)
            palette_ram[index] = 9'h000;
    end

    always_comb begin
        case (r_control[1:0])
            2'b00: w_dot_terminal = 2'd3;
            2'b01: w_dot_terminal = 2'd2;
            default: w_dot_terminal = 2'd1;
        endcase

        case (i_cpu_addr)
            3'd0: o_cpu_rdata = r_control;
            3'd2: o_cpu_rdata = r_palette_address[7:0];
            3'd3: o_cpu_rdata = {7'h7F, r_palette_address[8]};
            3'd4: o_cpu_rdata = palette_ram[r_palette_address][7:0];
            3'd5: o_cpu_rdata = {7'h7F, palette_ram[r_palette_address][8]};
            default: o_cpu_rdata = 8'hFF;
        endcase

        w_color = palette_ram[i_pixel];
        if (i_active) begin
            o_red = {w_color[5:3], w_color[5:3], w_color[5:4]};
            o_green = {w_color[8:6], w_color[8:6], w_color[8:7]};
            o_blue = {w_color[2:0], w_color[2:0], w_color[2:1]};
        end
        else begin
            o_red = 8'h00;
            o_green = 8'h00;
            o_blue = 8'h00;
        end
    end

    always_ff @(posedge i_clk) begin
        if (!i_rstn) begin
            r_control <= 8'h00;
            r_palette_address <= 9'h000;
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

            if (i_cpu_access) begin
                if (i_cpu_write) begin
                    case (i_cpu_addr)
                        3'd0: begin
                            r_control <= i_cpu_wdata;
                            r_dot_phase <= 2'd0;
                        end
                        3'd2: r_palette_address[7:0] <= i_cpu_wdata;
                        3'd3: r_palette_address[8] <= i_cpu_wdata[0];
                        3'd4: palette_ram[r_palette_address][7:0] <= i_cpu_wdata;
                        3'd5: begin
                            palette_ram[r_palette_address][8] <= i_cpu_wdata[0];
                            r_palette_address <= r_palette_address + 1'b1;
                        end
                        default: begin
                        end
                    endcase
                end
                else if (i_cpu_addr == 3'd5) begin
                    r_palette_address <= r_palette_address + 1'b1;
                end
            end
        end
    end
endmodule : tg16_vce
`default_nettype wire
