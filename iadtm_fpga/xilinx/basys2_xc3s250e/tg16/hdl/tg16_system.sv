`default_nettype none
module tg16_system #(
    parameter ROM_HEX = "sw/huc6280_system_smoke.hex",
    parameter bit CARTRIDGE_ENABLE = 1'b0,
    parameter CARTRIDGE_HEX = "",
    parameter integer TIMER_PRESCALE_CYCLES = 3072
) (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire        i_ready,
    input  wire        i_irq1_n,
    input  wire        i_irq2_n,
    input  wire        i_nmi_n,
    input  wire [7:0]  i_controller,
    input  wire [7:0]  i_video_rdata,
    output wire [7:0]  o_gpio,
    output wire [20:0] o_physical_address,
    output wire        o_read_n,
    output wire        o_write_n,
    output wire        o_video_access,
    output wire        o_video_vdc_select,
    output wire        o_video_write,
    output wire [2:0]  o_video_addr,
    output wire [7:0]  o_video_wdata,
    output wire        o_sync,
    output wire        o_high_speed,
    output wire [9:0]  o_audio,
    output wire [7:0]  o_debug_wram0,
    output wire [7:0]  o_debug_wram1
);
    wire  [7:0] w_boot_rom_rdata;
    wire  [7:0] w_cart_rdata;
    wire  [7:0] w_work_ram_rdata;
    tri   [7:0] w_data_bus;
    wire        w_memory_clk;
    wire        w_cpu_enable;
    wire        w_boot_rom_selected;
    wire        w_cart_selected;
    wire        w_work_ram_selected;
    wire        w_vdc_selected;
    wire        w_vce_selected;
    logic [3:0] r_cpu_phase;

    assign w_boot_rom_selected = !CARTRIDGE_ENABLE &&
                                 (o_physical_address[20:13] == 8'h00);
    assign w_cart_selected = CARTRIDGE_ENABLE && !w_work_ram_selected &&
                             !(o_physical_address[20:13] == 8'hFF &&
                               o_physical_address[12:0] <= 13'h07FF);
    assign w_work_ram_selected = (o_physical_address[20:13] >= 8'hF8) &&
                                 (o_physical_address[20:13] <= 8'hFB);
    assign w_vdc_selected = (o_physical_address[20:10] == 11'h7F8);
    assign w_vce_selected = (o_physical_address[20:10] == 11'h7F9);
    assign w_memory_clk = ~i_clk;
    assign w_cpu_enable = (r_cpu_phase == 4'd0) ||
                          (o_high_speed && ((r_cpu_phase == 4'd3) ||
                                            (r_cpu_phase == 4'd6) ||
                                            (r_cpu_phase == 4'd9)));

    always_ff @(posedge i_clk) begin
        if (!i_rstn)
            r_cpu_phase <= 4'd0;
        else if (r_cpu_phase == 4'd11)
            r_cpu_phase <= 4'd0;
        else
            r_cpu_phase <= r_cpu_phase + 1'b1;
    end

    assign w_data_bus = !o_read_n ?
                        (w_boot_rom_selected ? w_boot_rom_rdata :
                         w_cart_selected ? w_cart_rdata :
                         w_work_ram_selected ? w_work_ram_rdata :
                         (w_vdc_selected || w_vce_selected) ? i_video_rdata :
                         8'hEA) : 8'hZZ;
    assign o_video_access = w_cpu_enable &&
                            (w_vdc_selected || w_vce_selected) &&
                            (!o_read_n || !o_write_n);
    assign o_video_vdc_select = w_vdc_selected;
    assign o_video_write = !o_write_n;
    assign o_video_addr = o_physical_address[2:0];
    assign o_video_wdata = w_data_bus;

    simple_dual_port_memory #(
        .D(8),
        .N(8192),
        .A(13),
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
        .o_rdat(w_boot_rom_rdata)
    );

    simple_dual_port_memory #(
        .D(8),
        .N(8192),
        .A(13),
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

    generate
        if (CARTRIDGE_ENABLE) begin : GEN_CART_ROM
            simple_dual_port_memory #(
                .D(8),
                .N(2097152),
                .A(21),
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

`ifdef VERILATOR
    assign o_debug_wram0 = u_work_ram.mem[0];
    assign o_debug_wram1 = u_work_ram.mem[1];
`else
    assign o_debug_wram0 = 8'h00;
    assign o_debug_wram1 = 8'h00;
`endif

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
        .i_irq1_n(i_irq1_n),
        .i_irq2_n(i_irq2_n),
        .i_nmi_n(i_nmi_n),
        .i_eat(4'hF),
        .o_hsm(o_high_speed),
        .o_sync(o_sync),
        .o_audio(o_audio),
        .i_rdy(w_cpu_enable && i_ready)
    );
endmodule : tg16_system
`default_nettype wire
