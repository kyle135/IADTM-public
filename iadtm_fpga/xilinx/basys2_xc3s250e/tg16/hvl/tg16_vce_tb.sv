`timescale 1ns/1ps
`default_nettype none
module tg16_vce_tb;
    logic clk;
    logic rstn;
    logic cpu_access;
    logic cpu_write;
    logic [2:0] cpu_addr;
    logic [7:0] cpu_wdata;
    wire [7:0] cpu_rdata;
    logic [8:0] pixel;
    logic active;
    wire pixel_ce;
    wire [7:0] red;
    wire [7:0] green;
    wire [7:0] blue;

    tg16_vce dut (
        .i_clk(clk),
        .i_pixel_clk(clk),
        .i_rstn(rstn),
        .i_cpu_access(cpu_access),
        .i_cpu_write(cpu_write),
        .i_cpu_addr(cpu_addr),
        .i_cpu_wdata(cpu_wdata),
        .o_cpu_rdata(cpu_rdata),
        .i_pixel(pixel),
        .i_active(active),
        .o_pixel_ce(pixel_ce),
        .o_red(red),
        .o_green(green),
        .o_blue(blue)
    );

    always #5 clk = ~clk;

    task automatic cpu_write_reg(input logic [2:0] address,
                                 input logic [7:0] data);
        begin
            @(negedge clk);
            cpu_access = 1'b1;
            cpu_write = 1'b1;
            cpu_addr = address;
            cpu_wdata = data;
            @(posedge clk);
            #1;
            cpu_access = 1'b0;
        end
    endtask

    task automatic cpu_read_reg(input logic [2:0] address,
                                output logic [7:0] data);
        begin
            @(negedge clk);
            cpu_access = 1'b1;
            cpu_write = 1'b0;
            cpu_addr = address;
            @(posedge clk);
            #1;
            data = cpu_rdata;
            cpu_access = 1'b0;
        end
    endtask

    task automatic set_palette_address(input logic [8:0] address);
        begin
            cpu_write_reg(3'd2, address[7:0]);
            cpu_write_reg(3'd3, {7'h7F, address[8]});
        end
    endtask

    task automatic write_color(input logic [8:0] color);
        begin
            cpu_write_reg(3'd4, color[7:0]);
            cpu_write_reg(3'd5, {7'h00, color[8]});
        end
    endtask

    task automatic check_dot_divisor(input logic [1:0] mode,
                                     input integer expected_divisor);
        integer cycles;
        integer pulses;
        integer last_pulse;
        begin
            cpu_write_reg(3'd0, {6'd0, mode});
            cycles = 0;
            pulses = 0;
            last_pulse = -1;
            while (pulses < 4) begin
                @(posedge clk);
                #1;
                cycles = cycles + 1;
                if (pixel_ce) begin
                    if ((last_pulse >= 0) &&
                        ((cycles - last_pulse) != expected_divisor))
                        $fatal(1, "dot-clock mode %0d interval=%0d expected=%0d",
                               mode, cycles - last_pulse, expected_divisor);
                    last_pulse = cycles;
                    pulses = pulses + 1;
                end
            end
        end
    endtask

    logic [7:0] read_data;
    initial begin
        clk = 1'b0;
        rstn = 1'b0;
        cpu_access = 1'b0;
        cpu_write = 1'b0;
        cpu_addr = 3'd0;
        cpu_wdata = 8'h00;
        pixel = 9'h000;
        active = 1'b1;

        repeat (4) @(posedge clk);
        rstn = 1'b1;

        set_palette_address(9'h1FE);
        write_color(9'b101_011_110);
        write_color(9'b010_111_001);
        cpu_read_reg(3'd2, read_data);
        if (read_data !== 8'h00)
            $fatal(1, "palette address did not wrap: low=%02h", read_data);
        cpu_read_reg(3'd3, read_data);
        if (read_data[0] !== 1'b0)
            $fatal(1, "palette address did not wrap: high=%02h", read_data);

        pixel = 9'h1FE;
        @(posedge clk);
        #1;
        if ({green, red, blue} !== {8'hB6, 8'h6D, 8'hDB})
            $fatal(1, "GRB expansion failed: g=%02h r=%02h b=%02h",
                   green, red, blue);
        active = 1'b0;
        #1;
        if ({red, green, blue} !== 24'h000000)
            $fatal(1, "blanking failed");
        active = 1'b1;

        set_palette_address(9'h1FE);
        cpu_read_reg(3'd4, read_data);
        if (read_data !== 8'b0101_1110)
            $fatal(1, "palette low read failed: %02h", read_data);
        cpu_read_reg(3'd2, read_data);
        if (read_data !== 8'hFE)
            $fatal(1, "low data read incorrectly incremented address");
        cpu_read_reg(3'd5, read_data);
        if (read_data[0] !== 1'b1)
            $fatal(1, "palette high read failed: %02h", read_data);
        cpu_read_reg(3'd2, read_data);
        if (read_data !== 8'hFF)
            $fatal(1, "high data read did not increment address");

        cpu_write_reg(3'd3, 8'hFE);
        cpu_read_reg(3'd3, read_data);
        if (read_data[0] !== 1'b0)
            $fatal(1, "palette address high-byte mask failed: %02h", read_data);

        check_dot_divisor(2'b00, 4);
        check_dot_divisor(2'b01, 3);
        check_dot_divisor(2'b10, 2);
        check_dot_divisor(2'b11, 2);

        $display("[PASS] tg16_vce_tb palette=512x9 dot_clocks=/4,/3,/2,/2 rgb=GRB");
        $finish;
    end
endmodule : tg16_vce_tb
`default_nettype wire
