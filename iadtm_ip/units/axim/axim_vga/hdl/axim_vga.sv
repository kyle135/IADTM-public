`default_nettype none
module axim_vga
#(
    parameter int AXI = 1,
    parameter int AXA = 32,
    parameter int AXL = 8,
    parameter int AXS = 3,
    parameter int AXT = 2,
    parameter int AXD = 32,
    parameter int AXB = AXD/8,
    parameter int AXR = 2,
    parameter int H_ACTIVE = 640,
    parameter int V_ACTIVE = 480,
    parameter int MAX_WIDTH = 640,
    parameter int MAX_HEIGHT = 480
) (
    input  wire                 s_axim_clk,
    input  wire                 s_axim_rstn,
    input  wire [AXA-1:0]       s_axim_awaddr,
    input  wire [AXL-1:0]       s_axim_awlen,
    input  wire [AXS-1:0]       s_axim_awsize,
    input  wire [AXT-1:0]       s_axim_awburst,
    input  wire                 s_axim_awvalid,
    output reg                  s_axim_awready,
    input  wire [AXD-1:0]       s_axim_wdata,
    input  wire [AXB-1:0]       s_axim_wstrb,
    input  wire                 s_axim_wlast,
    input  wire                 s_axim_wvalid,
    output reg                  s_axim_wready,
    output reg  [AXR-1:0]       s_axim_bresp,
    output reg                  s_axim_bvalid,
    input  wire                 s_axim_bready,
    input  wire [AXA-1:0]       s_axim_araddr,
    input  wire [AXL-1:0]       s_axim_arlen,
    input  wire [AXS-1:0]       s_axim_arsize,
    input  wire [AXT-1:0]       s_axim_arburst,
    input  wire                 s_axim_arvalid,
    output reg                  s_axim_arready,
    output reg  [AXD-1:0]       s_axim_rdata,
    output reg  [AXR-1:0]       s_axim_rresp,
    output reg                  s_axim_rvalid,
    output reg                  s_axim_rlast,
    input  wire                 s_axim_rready,
    input  wire [9:0]           i_red,
    input  wire [9:0]           i_green,
    input  wire [9:0]           i_blue,
    output wire [9:0]           o_vga_r,
    output wire [9:0]           o_vga_g,
    output wire [9:0]           o_vga_b,
    output wire                 o_hsync,
    output wire                 o_vsync,
    output wire                 o_vga_sync,
    output wire                 o_vga_blank,
    output wire                 o_vga_clock
);
    localparam int FB_WORDS = MAX_WIDTH * MAX_HEIGHT;
    localparam int FB_ADDR_W = $clog2(FB_WORDS);
    localparam logic [AXA-1:0] ADDR_ID      = 'h0000;
    localparam logic [AXA-1:0] ADDR_STATUS  = 'h0008;
    localparam logic [AXA-1:0] ADDR_CONTROL = 'h0010;
    localparam logic [AXA-1:0] ADDR_BGCOLOR = 'h0014;
    localparam logic [AXA-1:0] ADDR_FB_BASE = 'h1000;

    reg                     r_wr_active;
    reg [AXA-1:0]           r_wr_addr;
    reg [AXL-1:0]           r_wr_beats_left;
    reg [AXS-1:0]           r_wr_size;
    reg [AXT-1:0]           r_wr_burst;

    reg                     r_rd_active;
    reg [AXA-1:0]           r_rd_addr;
    reg [AXL-1:0]           r_rd_beats_left;
    reg [AXS-1:0]           r_rd_size;
    reg [AXT-1:0]           r_rd_burst;

    reg                     r_fb_wr_en;
    reg [FB_ADDR_W-1:0]     r_fb_wr_addr;
    reg [29:0]              r_fb_wr_data;
    reg                     r_ctl_fb_wr_en;
    reg                     r_ctl_bg_force;
    reg [29:0]              r_bg_color;
    reg [FB_ADDR_W-1:0]     r_last_fb_wr_addr;
    reg                     r_wr_error;

    reg [29:0]              r_fb_shadow [0:FB_WORDS-1];

    wire [9:0]              w_core_vga_r;
    wire [9:0]              w_core_vga_g;
    wire [9:0]              w_core_vga_b;

    function automatic [31:0] f_apply_wstrb32;
        input [31:0] old_data;
        input [31:0] new_data;
        input [3:0]  wstrb;
        begin
            f_apply_wstrb32 = old_data;
            if (wstrb[0]) f_apply_wstrb32[ 7: 0] = new_data[ 7: 0];
            if (wstrb[1]) f_apply_wstrb32[15: 8] = new_data[15: 8];
            if (wstrb[2]) f_apply_wstrb32[23:16] = new_data[23:16];
            if (wstrb[3]) f_apply_wstrb32[31:24] = new_data[31:24];
        end
    endfunction

    function automatic [AXD-1:0] f_read_data;
        input [AXA-1:0] addr;
        reg [AXA-1:0] fb_off;
        begin
            fb_off = addr - ADDR_FB_BASE;
            if (addr == ADDR_ID)
                f_read_data = AXD'(32'h5647_4158);
            else if (addr == ADDR_STATUS)
                f_read_data = AXD'({{(30-FB_ADDR_W){1'b0}}, r_last_fb_wr_addr,
                                    r_ctl_bg_force, r_ctl_fb_wr_en});
            else if (addr == ADDR_CONTROL)
                f_read_data = AXD'({30'd0, r_ctl_bg_force, r_ctl_fb_wr_en});
            else if (addr == ADDR_BGCOLOR)
                f_read_data = AXD'({2'b00, r_bg_color});
            else if ((addr >= ADDR_FB_BASE) && (fb_off[AXA-1:2] < FB_WORDS))
                f_read_data = AXD'({2'b00, r_fb_shadow[fb_off[FB_ADDR_W+1:2]]});
            else
                f_read_data = '0;
        end
    endfunction

    wire [AXA-1:0] w_wr_step = (AXA'(1) << r_wr_size);
    wire [AXA-1:0] w_rd_step = (AXA'(1) << r_rd_size);
    wire [31:0]    w_bg_wdata = f_apply_wstrb32({2'b00, r_bg_color}, s_axim_wdata, s_axim_wstrb);

    wire w_wr_hs = s_axim_wvalid && s_axim_wready;
    wire w_rd_hs = s_axim_rvalid && s_axim_rready;

    wire [AXA-1:0] w_wr_fb_off = r_wr_addr - ADDR_FB_BASE;
    wire [AXA-1:0] w_rd_fb_off = r_rd_addr - ADDR_FB_BASE;

    wire w_wr_fb_hit = (r_wr_addr >= ADDR_FB_BASE) && (w_wr_fb_off[AXA-1:2] < FB_WORDS);
    wire w_rd_fb_hit = (r_rd_addr >= ADDR_FB_BASE) && (w_rd_fb_off[AXA-1:2] < FB_WORDS);
    wire w_wr_reg_hit = (r_wr_addr == ADDR_CONTROL) || (r_wr_addr == ADDR_BGCOLOR);
    wire w_wr_addr_ok = w_wr_fb_hit || w_wr_reg_hit;

    always @(*) begin
        s_axim_awready = (!r_wr_active) && (!s_axim_bvalid);
        s_axim_wready  = r_wr_active;
        s_axim_arready = (!r_rd_active) && (!s_axim_rvalid);
    end

    always @(posedge s_axim_clk or negedge s_axim_rstn) begin
        if (!s_axim_rstn) begin
            r_wr_active      <= 1'b0;
            r_wr_addr        <= '0;
            r_wr_beats_left  <= '0;
            r_wr_size        <= '0;
            r_wr_burst       <= '0;
            s_axim_bresp     <= '0;
            s_axim_bvalid    <= 1'b0;
            r_rd_active      <= 1'b0;
            r_rd_addr        <= '0;
            r_rd_beats_left  <= '0;
            r_rd_size        <= '0;
            r_rd_burst       <= '0;
            s_axim_rdata     <= '0;
            s_axim_rresp     <= '0;
            s_axim_rvalid    <= 1'b0;
            s_axim_rlast     <= 1'b0;
            r_fb_wr_en       <= 1'b0;
            r_fb_wr_addr     <= '0;
            r_fb_wr_data     <= '0;
            r_ctl_fb_wr_en   <= 1'b1;
            r_ctl_bg_force   <= 1'b0;
            r_bg_color       <= '0;
            r_last_fb_wr_addr<= '0;
            r_wr_error       <= 1'b0;
        end else begin
            r_fb_wr_en <= 1'b0;

            if (s_axim_awvalid && s_axim_awready) begin
                r_wr_active     <= 1'b1;
                r_wr_addr       <= s_axim_awaddr;
                r_wr_beats_left <= s_axim_awlen;
                r_wr_size       <= s_axim_awsize;
                r_wr_burst      <= s_axim_awburst;
                r_wr_error      <= 1'b0;
            end

            if (w_wr_hs) begin
                if (w_wr_fb_hit && s_axim_wstrb[0] && r_ctl_fb_wr_en) begin
                    r_fb_wr_en   <= 1'b1;
                    r_fb_wr_addr <= w_wr_fb_off[FB_ADDR_W+1:2];
                    r_fb_wr_data <= s_axim_wdata[29:0];
                    r_fb_shadow[w_wr_fb_off[FB_ADDR_W+1:2]] <= s_axim_wdata[29:0];
                    r_last_fb_wr_addr <= w_wr_fb_off[FB_ADDR_W+1:2];
                end else if (r_wr_addr == ADDR_CONTROL) begin
                    if (s_axim_wstrb[0]) r_ctl_fb_wr_en <= s_axim_wdata[0];
                    if (s_axim_wstrb[0]) r_ctl_bg_force <= s_axim_wdata[1];
                end else if (r_wr_addr == ADDR_BGCOLOR) begin
                    r_bg_color <= w_bg_wdata[29:0];
                end else begin
                    r_wr_error <= 1'b1;
                end

                if ((r_wr_beats_left == 0) || s_axim_wlast) begin
                    r_wr_active   <= 1'b0;
                    s_axim_bvalid <= 1'b1;
                    s_axim_bresp  <= ((r_wr_burst == 2'b10 || r_wr_burst == 2'b01) &&
                                      w_wr_addr_ok && !r_wr_error) ? 2'b00 : 2'b10;
                end else begin
                    r_wr_beats_left <= r_wr_beats_left - 1'b1;
                    if (r_wr_burst == 2'b01 || r_wr_burst == 2'b10)
                        r_wr_addr <= r_wr_addr + w_wr_step;
                end
            end

            if (s_axim_bvalid && s_axim_bready)
                s_axim_bvalid <= 1'b0;

            if (s_axim_arvalid && s_axim_arready) begin
                r_rd_active      <= 1'b1;
                r_rd_addr        <= s_axim_araddr;
                r_rd_beats_left  <= s_axim_arlen;
                r_rd_size        <= s_axim_arsize;
                r_rd_burst       <= s_axim_arburst;
                s_axim_rvalid    <= 1'b1;
                s_axim_rlast     <= (s_axim_arlen == 0);
                s_axim_rresp     <= (s_axim_arburst == 2'b10 || s_axim_arburst == 2'b01) ? 2'b00 : 2'b10;
                s_axim_rdata     <= f_read_data(s_axim_araddr);
            end else if (w_rd_hs && r_rd_active) begin
                if (r_rd_beats_left == 0) begin
                    r_rd_active   <= 1'b0;
                    s_axim_rvalid <= 1'b0;
                    s_axim_rlast  <= 1'b0;
                end else begin
                    r_rd_beats_left <= r_rd_beats_left - 1'b1;
                    if (r_rd_burst == 2'b01 || r_rd_burst == 2'b10)
                        r_rd_addr <= r_rd_addr + w_rd_step;

                    s_axim_rlast <= (r_rd_beats_left == 1);
                    s_axim_rdata <= f_read_data((r_rd_burst == 2'b01 || r_rd_burst == 2'b10) ?
                                                 (r_rd_addr + w_rd_step) : r_rd_addr);
                end
            end
        end
    end

    assign o_vga_r = r_ctl_bg_force ? r_bg_color[29:20] : w_core_vga_r;
    assign o_vga_g = r_ctl_bg_force ? r_bg_color[19:10] : w_core_vga_g;
    assign o_vga_b = r_ctl_bg_force ? r_bg_color[ 9: 0] : w_core_vga_b;

    vga_controller
    #(
        .H_ACTIVE        (H_ACTIVE),
        .V_ACTIVE        (V_ACTIVE),
        .MAX_WIDTH       (MAX_WIDTH),
        .MAX_HEIGHT      (MAX_HEIGHT),
        .USE_FRAMEBUFFER (1'b1)
    ) u_vga_controller (
        .i_clk       (s_axim_clk),
        .i_rstn      (s_axim_rstn),
        .i_red       (i_red),
        .i_green     (i_green),
        .i_blue      (i_blue),
        .o_coord_x   (),
        .o_coord_y   (),
        .i_fb_wr_en  (r_fb_wr_en),
        .i_fb_wr_addr(r_fb_wr_addr),
        .i_fb_wr_data(r_fb_wr_data),
        .o_vga_r     (w_core_vga_r),
        .o_vga_g     (w_core_vga_g),
        .o_vga_b     (w_core_vga_b),
        .o_hsync     (o_hsync),
        .o_vsync     (o_vsync),
        .o_vga_sync  (o_vga_sync),
        .o_vga_blank (o_vga_blank),
        .o_vga_clock (o_vga_clock)
    );
endmodule
`default_nettype wire
