// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module tg16_external_cart_tb;
    logic clk;
    logic rst_n;
    wire [20:0] physical_address;
    wire read_n;
    wire write_n;
    wire [20:0] cart_address;
    wire cart_cs_n;
    wire cart_rd_n;
    wire cart_wr_n;
    wire [7:0] cart_write_data;
    logic [7:0] cart_read_data;
    logic cart_ready;
    logic [20:0] last_cart_address;
    logic cart_address_seen;
    logic [7:0] cart_mem [0:2097151];
    integer cycles;
    integer init_idx;
    string cartridge_hex;
    logic passed;
    logic saw_cart_read;
    logic saw_cart_vector_read;

    tg16_system #(
        .CARTRIDGE_ENA(1'b1),
        .EXTERNAL_CART_ENA(1'b1)
    ) dut (
        .i_hucard(1'b0), .i_clk(clk),
        .i_rst_n(rst_n),
        .i_ready(1'b1),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
        .i_controller(8'hFF),
        .i_video_rdat(8'hEA),
        .o_gpio(),
        .o_phy_adr(physical_address),
        .o_rd_n(read_n),
        .o_wr_n(write_n),
        .o_video_acc(),
        .o_video_vdc_sel(),
        .o_video_wr(),
        .o_video_adr(),
        .o_video_wdat(),
        .o_cart_adr(cart_address),
        .o_cart_cs_n(cart_cs_n),
        .o_cart_rd_n(cart_rd_n),
        .o_cart_wr_n(cart_wr_n),
        .o_cart_wdat(cart_write_data),
        .i_cart_rdat(cart_read_data),
        .i_cart_ready(cart_ready),
        .o_cart_ena(),
        .o_cart_ac(),
        .o_sync(),
        .o_high_speed(),
        .o_audio(),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    assign cart_read_data = cart_mem[cart_address];

    always #5 clk = ~clk;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            cart_ready <= 1'b0;
            last_cart_address <= 21'h000000;
            cart_address_seen <= 1'b0;
        end else if (!cart_cs_n && !cart_rd_n) begin
            if (!cart_address_seen || (last_cart_address != cart_address)) begin
                last_cart_address <= cart_address;
                cart_address_seen <= 1'b1;
                cart_ready <= 1'b0;
            end else begin
                cart_ready <= 1'b1;
            end
        end else begin
            cart_ready <= 1'b1;
            cart_address_seen <= 1'b0;
        end
    end

    always @(cart_cs_n or cart_rd_n or cart_wr_n or cart_address or cart_write_data) begin
        if (!cart_cs_n && !cart_rd_n) begin
            saw_cart_read = 1'b1;
            if (cart_address == 21'h001FFE || cart_address == 21'h001FFF)
                saw_cart_vector_read = 1'b1;
        end

        if (!cart_cs_n && !cart_wr_n)
            $fatal(1, "external HuCard path saw unexpected write adr=%05h dat=%02h",
                   cart_address, cart_write_data);
    end

    initial begin
        for (init_idx = 0; init_idx < 2097152; init_idx = init_idx + 1)
            cart_mem[init_idx] = 8'h00;
        cartridge_hex = "../../../../iadtm_ip/units/consoles/tg16/sw/huc6280_hucard_compat.hex";
        void'($value$plusargs("CARTRIDGE_HEX=%s", cartridge_hex));
        $readmemh(cartridge_hex, cart_mem);
        if (cart_mem[21'h000000] !== 8'hA9 || cart_mem[21'h001FFE] !== 8'h00 ||
            cart_mem[21'h001FFF] !== 8'hE0)
            $fatal(1, "external cartridge image/load mismatch: byte0=%02h reset=%02h%02h from %s",
                   cart_mem[21'h000000], cart_mem[21'h001FFF], cart_mem[21'h001FFE], cartridge_hex);

        clk = 1'b0;
        rst_n = 1'b0;
        passed = 1'b0;
        saw_cart_read = 1'b0;
        saw_cart_vector_read = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        for (cycles = 0; cycles < 12000; cycles = cycles + 1) begin
            @(posedge clk);
            if (dut.u_work_ram.mem[3] === 8'h3C) begin
                if (!saw_cart_read)
                    $fatal(1, "external cartridge read bus was never selected");
                if (!saw_cart_vector_read)
                    $fatal(1, "external cartridge vector fetch was not observed");
                if (dut.u_work_ram.mem[0] !== 8'h3C)
                    $fatal(1, "external bank $01 read failed: %02h", dut.u_work_ram.mem[0]);
                if (dut.u_work_ram.mem[1] !== 8'hFF)
                    $fatal(1, "bank $FE read %02h, not open bus FF (the cartridge is banks $00-$7F only)",
                           dut.u_work_ram.mem[1]);
                if (dut.u_work_ram.mem[2] !== 8'hEA)
                    $fatal(1, "external bank $FF VDC aperture was not isolated from cartridge: %02h",
                           dut.u_work_ram.mem[2]);
                passed = 1'b1;
                break;
            end
        end

        if (!passed)
            $fatal(1, "external HuCard timeout: phys=%05h cart=%05h cs_n=%0b rd_n=%0b wr_n=%0b wram=%02h/%02h/%02h/%02h",
                   physical_address, cart_address, cart_cs_n, cart_rd_n, cart_wr_n,
                   dut.u_work_ram.mem[0], dut.u_work_ram.mem[1],
                   dut.u_work_ram.mem[2], dut.u_work_ram.mem[3]);
        $display("[PASS] tg16_external_cart_tb bank 01=external cart FE=open FF=vdc F8=wram");
        $finish;
    end
endmodule : tg16_external_cart_tb
`default_nettype wire
