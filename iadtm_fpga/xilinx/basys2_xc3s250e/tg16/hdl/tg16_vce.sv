`timescale 1ns/1ps
`default_nettype none
module tg16_vce (
    input  wire        i_clk,
    input  wire        i_pixel_clk,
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
    logic [7:0] r_control;
    logic [8:0] r_palette_address;
    logic [7:0] r_palette_low;
    logic [1:0] r_init_state;
    logic [1:0] r_dot_phase;
    logic [1:0] w_dot_terminal;
    logic [8:0] w_ram_address;
    logic [8:0] w_ram_wdata;
    logic       w_ram_write;
    wire [8:0]  w_cpu_palette_data;
    wire [8:0]  w_pixel_color;

    always_comb begin
        w_ram_address = r_palette_address;
        w_ram_wdata = {i_cpu_wdata[0], r_palette_low};
        w_ram_write = i_cpu_access && i_cpu_write && (i_cpu_addr == 3'd5);

        case (r_init_state)
            2'd0: begin
                w_ram_address = 9'h035;
                w_ram_wdata = 9'b0_001_110_00;
                w_ram_write = 1'b1;
            end
            2'd1: begin
                w_ram_address = 9'h0A2;
                w_ram_wdata = 9'b1_000_001_11;
                w_ram_write = 1'b1;
            end
            2'd2: begin
                w_ram_address = 9'h1B3;
                w_ram_wdata = 9'b0_110_000_01;
                w_ram_write = 1'b1;
            end
            default: begin
            end
        endcase
    end

    true_dual_port_memory #(
        .D(9),
        .N(512),
        .A(9),
        .REGISTERED(1'b1)
    ) u_palette_ram (
        .i_aclk(i_clk),
        .i_arstn(i_rstn),
        .i_aadr(w_ram_address),
        .i_aena(1'b1),
        .i_awena(w_ram_write),
        .i_awstrb(2'b01),
        .i_awdat(w_ram_wdata),
        .o_ardat(w_cpu_palette_data),
        .i_bclk(i_pixel_clk),
        .i_brstn(i_rstn),
        .i_badr(i_pixel),
        .i_bena(1'b1),
        .i_bwena(1'b0),
        .i_bwstrb(2'b00),
        .i_bwdat(9'h000),
        .o_brdat(w_pixel_color)
    );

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
            3'd4: o_cpu_rdata = w_cpu_palette_data[7:0];
            3'd5: o_cpu_rdata = {7'h7F, w_cpu_palette_data[8]};
            default: o_cpu_rdata = 8'hFF;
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

    always_ff @(posedge i_clk) begin
        if (!i_rstn) begin
            r_control <= 8'h00;
            r_palette_address <= 9'h000;
            r_palette_low <= 8'h00;
            r_init_state <= 2'd0;
        end
        else begin
            if (r_init_state != 2'd3)
                r_init_state <= r_init_state + 1'b1;

            if (i_cpu_access) begin
                if (i_cpu_write) begin
                    case (i_cpu_addr)
                        3'd0: r_control <= i_cpu_wdata;
                        3'd2: r_palette_address[7:0] <= i_cpu_wdata;
                        3'd3: r_palette_address[8] <= i_cpu_wdata[0];
                        3'd4: r_palette_low <= i_cpu_wdata;
                        3'd5: begin
                            r_palette_address <= r_palette_address + 1'b1;
                        end
                        default: begin
                        end
                    endcase
                end
                else if (i_cpu_addr == 3'd5)
                    r_palette_address <= r_palette_address + 1'b1;
            end
        end
    end

    always_ff @(posedge i_pixel_clk) begin
        if (!i_rstn) begin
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
endmodule : tg16_vce
`default_nettype wire
