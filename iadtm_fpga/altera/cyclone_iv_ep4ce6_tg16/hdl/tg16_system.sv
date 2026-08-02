`default_nettype none
module tg16_system #(
    parameter ROM_HEX = "sw/huc6280_system_smoke.hex",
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
    output wire        o_high_speed
);
    wire  [7:0] w_rom_rdata;
    wire  [7:0] w_work_ram_rdata;
    tri   [7:0] w_data_bus;
    wire        w_memory_clk;
    wire        w_rom_selected;
    wire        w_work_ram_selected;

    assign w_rom_selected = (o_physical_address[20:13] == 8'h00);
    assign w_work_ram_selected = (o_physical_address[20:13] >= 8'hF8) &&
                                 (o_physical_address[20:13] <= 8'hFB);
    assign w_memory_clk = ~i_clk;
    assign w_data_bus = !o_read_n ?
                        (w_rom_selected ? w_rom_rdata :
                         w_work_ram_selected ? w_work_ram_rdata : 8'hFF) : 8'hZZ;

    simple_dual_port_memory #(
        .D(8),
        .N(8192),
        .REGISTERED(1'b1),
        .MEM_INIT_FILE(ROM_HEX)
    ) u_boot_rom (
        .i_clk(w_memory_clk),
        .i_rstn(1'b1),
        .i_wadr(13'd0),
        .i_wena(1'b0),
        .i_wstrb(1'b0),
        .i_wdat(8'd0),
        .i_radr(o_physical_address[12:0]),
        .i_rena(1'b1),
        .o_rdat(w_rom_rdata)
    );

    simple_dual_port_memory #(
        .D(8),
        .N(8192),
        .REGISTERED(1'b1)
    ) u_work_ram (
        .i_clk(w_memory_clk),
        .i_rstn(1'b1),
        .i_wadr(o_physical_address[12:0]),
        .i_wena(!o_write_n && w_work_ram_selected),
        .i_wstrb(1'b1),
        .i_wdat(w_data_bus),
        .i_radr(o_physical_address[12:0]),
        .i_rena(1'b1),
        .o_rdat(w_work_ram_rdata)
    );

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
