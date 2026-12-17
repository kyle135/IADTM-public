// Author: Kyle D. Gilsdorf
`default_nettype none
module axim_vga
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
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
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           s_axim_clk,           // AXI clock (should be pixel clock or integer divisor thereof)
    input  wire           s_axim_rst_n,          // AXI active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // AXI4-Lite slave interface                // Descriptions
    //------------------------------------------//---------------------------------------
    // Write address channel                    //---------------------------------------
    input  wire [AXA-1:0] s_axim_awaddr,        // Write address
    input  wire [AXL-1:0] s_axim_awlen,         // Burst length (number of beats in burst)
    input  wire [AXS-1:0] s_axim_awsize,        // Burst size (number of bytes per beat; 0=1B, 1=2B, 2=4B, etc.)
    input  wire [AXT-1:0] s_axim_awburst,       // Burst type (0=FIXED, 1=INCR, 2=WRAP)
    input  wire           s_axim_awvalid,       // Write address valid
    output reg            s_axim_awready,       // Write address ready
    // Write data channel                       //---------------------------------------
    input  wire [AXD-1:0] s_axim_wdata,         // Write data
    input  wire [AXB-1:0] s_axim_wstrb,         // Write strobe (one bit per byte lane; 1=valid, 0=ignore)
    input  wire           s_axim_wlast,         // Write last (indicates last beat of burst)
    input  wire           s_axim_wvalid,        // Write data valid
    // Write response channel                   //---------------------------------------
    output reg            s_axim_wready,        // Write data ready
    output reg  [AXR-1:0] s_axim_bresp,         // Write response
    output reg            s_axim_bvalid,        // Write response valid
    input  wire           s_axim_bready,        // Write response ready
    // Read address channel                     //---------------------------------------
    input  wire [AXA-1:0] s_axim_araddr,        // Read address
    input  wire [AXL-1:0] s_axim_arlen,         // Burst length (number of beats in burst)
    input  wire [AXS-1:0] s_axim_arsize,        // Burst size (number of bytes per beat; 0=1B, 1=2B, 2=4B, etc.)
    input  wire [AXT-1:0] s_axim_arburst,       // Burst type (0=FIXED, 1=INCR, 2=WRAP)
    input  wire           s_axim_arvalid,       // Read address valid
    output reg            s_axim_arready,       // Read address ready
    // Read data channel                       //---------------------------------------
    output reg  [AXD-1:0] s_axim_rdata,         // Read data
    output reg  [AXR-1:0] s_axim_rresp,         // Read response
    output reg            s_axim_rvalid,        // Read data valid
    output reg            s_axim_rlast,         // Read last (indicates last beat of burst)
    input  wire           s_axim_rready,        // Read data ready
    //------------------------------------------//---------------------------------------
    // VGA output signals                      //---------------------------------------
    input  wire [    9:0] i_red,
    input  wire [    9:0] i_green,
    input  wire [    9:0] i_blue,
    //
    output wire [    9:0] o_vga_r,
    output wire [    9:0] o_vga_g,
    output wire [    9:0] o_vga_b,
    output wire                 o_hsync,
    output wire                 o_vsync,
    output wire                 o_vga_sync,
    output wire                 o_vga_blank,
    output wire                 o_vga_clock
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int FB_WORDS = MAX_WIDTH * MAX_HEIGHT;
    localparam int FB_ADDR_W = $clog2(FB_WORDS);
    localparam logic [AXA-1:0] ADDR_ID      = 'h0000;
    localparam logic [AXA-1:0] ADDR_STATUS  = 'h0008;
    localparam logic [AXA-1:0] ADDR_CONTROL = 'h0010;
    localparam logic [AXA-1:0] ADDR_BGCOLOR = 'h0014;
    localparam logic [AXA-1:0] ADDR_FB_BASE = 'h1000;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // Write transaction state                  //---------------------------------------
    reg                 r_wr_active;            // 
    reg [AXA-1:0]       r_wr_addr;
    reg [AXL-1:0]       r_wr_beats_left;
    reg [AXS-1:0]       r_wr_size;
    reg [AXT-1:0]       r_wr_burst;
    // Read transaction state                   //----------------------------------------
    reg                 r_rd_active;
    reg [AXA-1:0]       r_rd_addr;
    reg [AXL-1:0]       r_rd_beats_left;        //
    reg [AXS-1:0]       r_rd_size;
    reg [AXT-1:0]       r_rd_burst;
    // VGA controller state                     //
    reg                 r_fb_wr_en;
    reg [FB_ADDR_W-1:0] r_fb_wr_addr;
    reg [29:0]          r_fb_wr_data;
    reg                 r_ctl_fb_wr_en;
    reg                 r_ctl_bg_force;
    reg [29:0]          r_bg_color;
    reg [FB_ADDR_W-1:0] r_last_fb_wr_addr;
    reg                 r_wr_error;
    // 
    reg [29:0]              r_fb_shadow [0:FB_WORDS-1]; //-------------------------------
    // Read data: registers, or the shadow RAM's registered read port
    reg [AXD-1:0]           r_reg_rdata;
    reg [29:0]              r_fb_shadow_rdata;
    reg                     r_rd_fb_sel;
    // VGA controller outputs (registered)              //
    wire [9:0]              w_core_vga_r;               //
    wire [9:0]              w_core_vga_g;               //
    wire [9:0]              w_core_vga_b;               //
    // AXI handshake signals                            //-------------------------------
    wire [AXA-1:0] w_wr_step;
    wire [AXA-1:0] w_rd_step;
    wire [31:0]    w_bg_wdata;
    //
    wire w_wr_hs;
    wire w_rd_hs;
    //
    wire [AXA-1:0] w_wr_fb_off;
    wire [AXA-1:0] w_rd_fb_off;
    // Read beat being loaded this cycle
    wire           w_rd_load;
    wire [AXA-1:0] w_rd_load_addr;
    wire [AXA-1:0] w_rd_load_fb_off;
    wire           w_rd_load_fb_hit;
    wire           w_fb_shadow_wr;
    //
    wire w_wr_fb_hit;
    wire w_rd_fb_hit;
    wire w_wr_reg_hit;
    wire w_wr_addr_ok;

    //-----------------------------------------------------------------------------------
    // Function and Tasks (after the signals they read)
    //-----------------------------------------------------------------------------------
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

    // Register read data. Framebuffer words come from the shadow RAM instead.
    function automatic [AXD-1:0] f_read_data;
        input [AXA-1:0] addr;
        begin
            if (addr == ADDR_ID)
                f_read_data = AXD'(32'h5647_4158);
            else if (addr == ADDR_STATUS)
                f_read_data = AXD'({{(30-FB_ADDR_W){1'b0}}, r_last_fb_wr_addr,
                                    r_ctl_bg_force, r_ctl_fb_wr_en});
            else if (addr == ADDR_CONTROL)
                f_read_data = AXD'({30'd0, r_ctl_bg_force, r_ctl_fb_wr_en});
            else if (addr == ADDR_BGCOLOR)
                f_read_data = AXD'({2'b00, r_bg_color});
            else
                f_read_data = '0;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous Assignments & Combinational Logic
    //-----------------------------------------------------------------------------------
    // Calculate byte offsets for burst increments based on AXI size encoding
    assign w_wr_step = (AXA'(1) << r_wr_size);
    assign w_rd_step = (AXA'(1) << r_rd_size);
    // Apply write strobe to background color register (for partial updates, though in this simple design it's typically all or nothing)
    assign w_bg_wdata = f_apply_wstrb32({2'b00, r_bg_color}, s_axim_wdata, s_axim_wstrb);
    // Handshake signals for write and read data channels (indicate when a beat is transferred)
    assign w_wr_hs = s_axim_wvalid && s_axim_wready;
    assign w_rd_hs = s_axim_rvalid && s_axim_rready;
    // Calculate framebuffer offsets and hit signals to determine if an AXI transaction targets the framebuffer or control registers
    assign w_wr_fb_off = r_wr_addr - ADDR_FB_BASE;
    assign w_rd_fb_off = r_rd_addr - ADDR_FB_BASE;
    // A "hit" occurs when the address is within the framebuffer range (for data beats) or matches control register addresses (for writes)
    assign w_wr_fb_hit = (r_wr_addr >= ADDR_FB_BASE) && (w_wr_fb_off[AXA-1:2] < FB_WORDS);
    assign w_rd_fb_hit = (r_rd_addr >= ADDR_FB_BASE) && (w_rd_fb_off[AXA-1:2] < FB_WORDS);
    assign w_wr_reg_hit = (r_wr_addr == ADDR_CONTROL) || (r_wr_addr == ADDR_BGCOLOR);
    assign w_wr_addr_ok = w_wr_fb_hit || w_wr_reg_hit;
    // A read beat is loaded when a read address is accepted, or when a beat is
    // taken and more remain. Its address selects register data or the shadow RAM.
    assign w_rd_load = (s_axim_arvalid && s_axim_arready) ||
                       (w_rd_hs && r_rd_active && (r_rd_beats_left != 0));
    assign w_rd_load_addr = (s_axim_arvalid && s_axim_arready) ? s_axim_araddr :
                            ((r_rd_burst == 2'b01 || r_rd_burst == 2'b10) ?
                             (r_rd_addr + w_rd_step) : r_rd_addr);
    assign w_rd_load_fb_off = w_rd_load_addr - ADDR_FB_BASE;
    assign w_rd_load_fb_hit = (w_rd_load_addr >= ADDR_FB_BASE) &&
                              (w_rd_load_fb_off[AXA-1:2] < FB_WORDS);
    assign w_fb_shadow_wr = w_wr_hs && w_wr_fb_hit && s_axim_wstrb[0] && r_ctl_fb_wr_en;
    // Output pixel data is either from the framebuffer (core VGA controller outputs) or the forced background color, based on control register settings
    assign o_vga_r = r_ctl_bg_force ? r_bg_color[29:20] : w_core_vga_r;
    assign o_vga_g = r_ctl_bg_force ? r_bg_color[19:10] : w_core_vga_g;
    assign o_vga_b = r_ctl_bg_force ? r_bg_color[ 9: 0] : w_core_vga_b;

    always @(*) begin
        s_axim_awready = (!r_wr_active) && (!s_axim_bvalid);
        s_axim_wready  = r_wr_active;
        s_axim_arready = (!r_rd_active) && (!s_axim_rvalid);
        s_axim_rdata   = r_rd_fb_sel ? AXD'({2'b00, r_fb_shadow_rdata}) : r_reg_rdata;
    end

    //-----------------------------------------------------------------------------------
    // Synchronous logic
    //-----------------------------------------------------------------------------------
    always @(posedge s_axim_clk or negedge s_axim_rst_n) begin
        if (!s_axim_rst_n) begin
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
            r_reg_rdata      <= '0;
            r_rd_fb_sel      <= 1'b0;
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
                end
            end

            if (w_rd_load) begin
                r_reg_rdata <= f_read_data(w_rd_load_addr);
                r_rd_fb_sel <= w_rd_load_fb_hit;
            end
        end
    end

    // Shadow framebuffer. Neither the memory nor its read register is reset, so
    // the array maps to block RAM.
    always @(posedge s_axim_clk) begin
        if (w_fb_shadow_wr)
            r_fb_shadow[w_wr_fb_off[FB_ADDR_W+1:2]] <= s_axim_wdata[29:0];
    end

    always @(posedge s_axim_clk) begin
        if (w_rd_load)
            r_fb_shadow_rdata <= r_fb_shadow[w_rd_load_fb_off[FB_ADDR_W+1:2]];
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    vga_controller
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .H_ACTIVE       ( H_ACTIVE      ), // Active horizontal pixels (visible area)
        .V_ACTIVE       ( V_ACTIVE      ), // Active vertical pixels (visible area)
        .MAX_W          ( MAX_WIDTH     ), // Maximum horizontal resolution supported by framebuffer
        .MAX_H          ( MAX_HEIGHT    ), // Maximum vertical resolution supported by framebuffer
        .USE_FRAMEBUFFER( 1'b1          )) // In a more advanced implementation, you could make USE_FRAMEBUFFER a parameter that enables or disables the internal
    u_vga_controller                       //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        // GLobal signals                  // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_clk          ( s_axim_clk    ), // [ 1] Pixel clock (must be same frequency as AXI clock or an integer divisor thereof)
        .i_rst_n         ( s_axim_rst_n   ), // [ 1] Active-low asynchronous reset
        .i_red          ( i_red         ), // [10] Red color input (from framebuffer data or test pattern generator; 10 bits for up to 1024 intensity levels, but can be used as 8 bits with 2 unused LSBs)
        .i_green        ( i_green       ), // [10] Green color input (from framebuffer data or test pattern generator; 10 bits for up to 1024 intensity levels, but can be used as 8 bits with 2 unused LSBs)
        .i_blue         ( i_blue        ), // [10] Blue color input (from framebuffer data or test pattern generator; 10 bits for up to 1024 intensity levels, but can be used as 8 bits with 2 unused LSBs)
        .o_coord_x      (               ), // [  ] Optional outputs for current pixel coordinates (can be used for debugging or advanced features)
        .o_coord_y      (               ), // [  ] Optional outputs for current pixel coordinates (can be used for debugging or advanced features)
        //---------------------------------//--------------------------------------------
        // Framebuffer interface           // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_fb_wr_en     ( r_fb_wr_en    ), // [ 1] Framebuffer write enable
        .i_fb_wr_addr   ( r_fb_wr_addr  ), // [  ] Framebuffer write address
        .i_fb_wr_data   ( r_fb_wr_data  ), // [  ] Framebuffer write data
        //---------------------------------//--------------------------------------------
        // VGA output signals              // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .o_vga_r        ( w_core_vga_r  ), // [10] Red color output
        .o_vga_g        ( w_core_vga_g  ), // [10] Green color output
        .o_vga_b        ( w_core_vga_b  ), // [10] Blue color output
        .o_hsync        ( o_hsync       ), // [ 1] Horizontal sync output
        .o_vsync        ( o_vsync       ), // [ 1] Vertical sync output
        .o_vga_sync     ( o_vga_sync    ), // [ 1] Composite sync output
        .o_vga_blank    ( o_vga_blank   ), // [ 1] Blanking signal output
        .o_vga_clock    ( o_vga_clock   ));// [ 1] VGA pixel clock output

endmodule
`default_nettype wire
