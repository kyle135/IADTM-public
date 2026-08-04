`default_nettype none
module tg16_system #(
    parameter ROM_HEX = "sw/huc6280_system_smoke.hex",
    parameter bit CARTRIDGE_ENABLE = 1'b0,
    parameter CARTRIDGE_HEX = "",
    parameter integer TIMER_PRESCALE_CYCLES = 3072
) (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire [7:0]  i_controller,
    output wire [7:0]  o_gpio,
    output wire [20:0] o_physical_address,
    output wire        o_read_n,
    output wire        o_write_n,
    output wire        o_sync,
    output wire        o_high_speed,
    output wire [7:0]  o_debug_wram0,
    output wire [7:0]  o_debug_wram1
);
    logic [7:0] boot_rom [0:8191];
        wire  [7:0] w_cart_rdata;
    logic [7:0] work_ram [0:8191];
    tri   [7:0] w_data_bus;
        wire        w_boot_rom_selected;
        wire        w_cart_selected;
    wire        w_work_ram_selected;

        assign w_boot_rom_selected = !CARTRIDGE_ENABLE &&
                                                                 (o_physical_address[20:13] == 8'h00);
        assign w_cart_selected = CARTRIDGE_ENABLE && !w_work_ram_selected &&
                                                         !(o_physical_address[20:13] == 8'hFF &&
                                                             o_physical_address[12:0] <= 13'h07FF);
    assign w_work_ram_selected = (o_physical_address[20:13] >= 8'hF8) &&
                                 (o_physical_address[20:13] <= 8'hFB);

    initial begin
        for (int index = 0; index < 8192; index = index + 1) begin
            boot_rom[index] = 8'hEA;
            work_ram[index] = 8'h00;
        end
        $readmemh(ROM_HEX, boot_rom);
    end

    assign w_data_bus = !o_read_n ?
                        (w_boot_rom_selected ? boot_rom[o_physical_address[12:0]] :
                         w_cart_selected ? w_cart_rdata :
                         w_work_ram_selected ? work_ram[o_physical_address[12:0]] : 8'hEA) : 8'hZZ;

    generate
        if (CARTRIDGE_ENABLE) begin : GEN_CART_ROM
            simple_dual_port_memory #(
                .D(8),
                .N(2097152),
                .REGISTERED(1'b0),
                .MEM_INIT_FILE(CARTRIDGE_HEX)
            ) u_cart_rom (
                .i_clk(i_clk),
                .i_rstn(1'b1),
                .i_wadr(21'd0),
                .i_wena(1'b0),
                .i_wstrb(1'b0),
                .i_wdat(8'd0),
                .i_radr(o_physical_address[20:0]),
                .i_rena(1'b1),
                .o_rdat(w_cart_rdata)
            );
        end
        else begin : GEN_CART_ROM_UNUSED
            assign w_cart_rdata = 8'hEA;
        end
    endgenerate

    always_ff @(posedge i_clk) begin
        if (!o_write_n && w_work_ram_selected)
            work_ram[o_physical_address[12:0]] <= w_data_bus;
    end

    assign o_debug_wram0 = work_ram[0];
    assign o_debug_wram1 = work_ram[1];

    huc6280 #(
        .TIMER_PRESCALE_CYCLES(TIMER_PRESCALE_CYCLES)
    ) u_cpu (
        .i_clk(i_clk),
        .o_clk_n(),
        .i_rstn(i_rstn),
        .o_cer_n(),
        .o_ce7_n(),
        .o_cek_n(),
        .o_adr(o_physical_address),
        .t_dat(w_data_bus),
        .o_rd_n(o_read_n),
        .o_wr_n(o_write_n),
        .i_gpi(i_controller),
        .o_gpo(o_gpio),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
        .i_eat(4'hF),
        .o_hsm(o_high_speed),
        .o_sync(o_sync),
        .i_rdy(1'b1)
    );
endmodule : tg16_system
`default_nettype wire
