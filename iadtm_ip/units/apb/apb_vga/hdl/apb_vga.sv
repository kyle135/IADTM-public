// Author: Kyle D. Gilsdorf
`default_nettype none
module apb_vga
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter integer D = 32,           // [32] APB data bus width (bits)
    parameter integer A = 24,           // [32] APB address bus width (bits)
    parameter integer O = 1,            // [32] APB slave select width (number of slaves)
    parameter integer I = 0,            // [32] APB slave index
    parameter integer H_ACTIVE = 640,   // [32] VGA horizontal active pixels
    parameter integer V_ACTIVE = 480,   // [32] VGA vertical active pixels
    parameter integer MAX_W = 640,      // [32] maximum horizontal pixels
    parameter integer MAX_H = 480       // [32] maximum vertical pixels
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire             i_pclk,     // APB clock
    input  wire             i_presetn,  // APB reset (active low)
    //----------------------------------//-----------------------------------------------
    // APB interface                    // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [    A-1:0] i_paddr,    // APB address bus
    input  wire [      2:0] i_pprot,    // APB protection type (ignored)
    input  wire [    O-1:0] i_pselx,    // APB slave select (one-hot)
    input  wire             i_penable,  // APB enable
    input  wire             i_pwrite,   // APB write enable 
    input  wire [    D-1:0] i_pwdata,   // APB write data bus
    input  wire [(D/8)-1:0] i_pstrb,    // APB write strobes (byte enables)
    output reg              o_pready,   // APB ready
    output reg  [    D-1:0] o_prdata,   // APB read data bus
    output reg              o_pslverr,  // APB slave error
    input  wire [      9:0] i_red,      // VGA red input
    input  wire [      9:0] i_green,    // VGA green input
    input  wire [      9:0] i_blue,     // VGA blue input
    //----------------------------------//-----------------------------------------------
    // VGA interface                    // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire [      9:0] o_vga_r,    // VGA red output
    output wire [      9:0] o_vga_g,    // VGA green output
    output wire [      9:0] o_vga_b,    // VGA blue output
    output wire             o_hsync,    // VGA horizontal sync output
    output wire             o_vsync,    // VGA vertical sync output
    output wire             o_vga_sync, // VGA sync output
    output wire             o_vga_blank,// VGA blank output
    output wire             o_vga_clock // VGA clock output
);

    //-----------------------------------------------------------------------------------
    // XST doesn't support the $clog2 system function; this is the standard
    // synthesizable replacement (ceil(log2(value)), matches $clog2 semantics).
    //-----------------------------------------------------------------------------------
    function integer clog2;
        input integer value;
        integer v;
        begin
            v = value - 1;
            for (clog2 = 0; v > 0; clog2 = clog2 + 1)
                v = v >> 1;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer FB_WORDS = MAX_W * MAX_H;    // Number of words in the framebuffer
    localparam integer FB_ADDR_W = clog2(FB_WORDS); // Address width of the framebuffer
    localparam logic [A-1:0] ADDR_ID      = 'h0000; // APB slave ID register
    localparam logic [A-1:0] ADDR_STATUS  = 'h0004; // APB slave status register
    localparam logic [A-1:0] ADDR_CONTROL = 'h0008; // APB slave control register
    localparam logic [A-1:0] ADDR_BGCOLOR = 'h000C; // APB slave background color register 
    localparam logic [A-1:0] ADDR_FB_BASE = 'h1000; // APB slave framebuffer base address


    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // APB interface                                //-----------------------------------
    reg                  r_fb_wr_en;                // Framebuffer write enable
    reg  [FB_ADDR_W-1:0] r_fb_wr_addr;              // Framebuffer write address
    reg  [         29:0] r_fb_wr_data;              // Framebuffer write data
    // Control registers                            //-----------------------------------
    reg                  r_ctl_fb_wr_en;            // Control: framebuffer write enable
    reg                  r_ctl_bg_force;            // Control: background color force
    reg  [         29:0] r_bg_color;                // Background color
    reg  [FB_ADDR_W-1:0] r_last_fb_wr_addr;         // Last framebuffer write address
    reg  [         29:0] r_vga_beat;                // VGA beat counter
    // Core VGA outputs                             //-----------------------------------
    wire [          9:0] w_core_vga_r;              // Core VGA red output
    wire [          9:0] w_core_vga_g;              // Core VGA green output
    wire [          9:0] w_core_vga_b;              // Core VGA blue output
    // APB slave access signals                     //-----------------------------------
    wire w_selected = i_pselx[I];                   // APB slave selected
    wire w_access = w_selected && i_penable;        // APB slave access
    wire [A-1:0] w_fb_off = i_paddr - ADDR_FB_BASE; // Framebuffer offset
    // Zero-extended so slicing [FB_ADDR_W+1:2] below is valid even when A < FB_ADDR_W+2
    // (e.g. a compact CPU-facing bus that can't reach the full framebuffer window).
    localparam integer FB_OFF_EXT_W = (FB_ADDR_W + 2 > A) ? (FB_ADDR_W + 2) : A;
    wire [FB_OFF_EXT_W-1:0] w_fb_off_ext = {{(FB_OFF_EXT_W-A){1'b0}}, w_fb_off};
    wire w_fb_hit;                                  // Framebuffer hit
    wire w_reg_hit;                                 // Register hit
    // Unused APB signals                           //-----------------------------------
    wire w_unused_pprot = ^i_pprot;                 // Unused APB protection type
    wire w_unused_misc  = &{1'b0,                   // 
                            i_pwdata[31:30],        // Unused APB write data 
                            i_red,                  // Unused VGA red input
                            i_green,                // Unused VGA green input
                            i_blue,                 // Unused VGA blue input
                            w_fb_off[1:0]};         // Unused framebuffer offset bits


    //-----------------------------------------------------------------------------------
    // Continuous assignments and Combinational logic
    //-----------------------------------------------------------------------------------
    assign w_fb_hit = (i_paddr >= ADDR_FB_BASE) &&  // Framebuffer hit
                      (w_fb_off[A-1:2] < FB_WORDS); // Framebuffer hit
    assign w_reg_hit = (i_paddr == ADDR_CONTROL) || // Register hit
                       (i_paddr == ADDR_BGCOLOR);   // Register hit         

    always @(*) begin
        o_pready  = 1'b1;
        o_pslverr = 1'b0;
        o_prdata  = '0;

        if (w_access) begin
            if (!i_pwrite) begin
                if (i_paddr == ADDR_ID)
                    o_prdata = 32'h5647_4150;           // VGAP
                else if (i_paddr == ADDR_STATUS)        // If the status register is read
                    o_prdata = {{(30-FB_ADDR_W){1'b0}}, // [31:..] status: unused
                                r_last_fb_wr_addr,      // [..:..] status: last framebuffer write address
                                r_ctl_bg_force,         // [  :  ] control: background color force
                                r_ctl_fb_wr_en};        // [ 0: 0] control: framebuffer write enable
                else if (i_paddr == ADDR_CONTROL)       // If the control register is read
                    o_prdata = {30'd0,                  // [31: 2] status register
                                r_ctl_bg_force,         // [  : 1] control: background color force
                                r_ctl_fb_wr_en};        // [  ; 0] control: framebuffer write enable
                else if (i_paddr == ADDR_BGCOLOR)       // If the background color register is read
                    o_prdata = {2'b00,                  // [31:30] unused
                                r_bg_color};            // [29: 0] background color register
                else if (w_fb_hit)                      // Framebuffer is write-only; no per-pixel shadow
                    o_prdata = '0;
                else
                    o_pslverr = 1'b1;
            end else if (!(w_fb_hit || w_reg_hit || i_paddr == ADDR_STATUS)) begin
                o_pslverr = 1'b1;
            end
        end
    end

    always @(posedge i_pclk or negedge i_presetn) begin
        if (!i_presetn)
            r_vga_beat <= 30'd0;
        else
            r_vga_beat <= r_vga_beat + 30'd1;
    end

    always @(posedge i_pclk or negedge i_presetn) begin
        if (!i_presetn) begin
            r_fb_wr_en   <= 1'b0;
            r_fb_wr_addr <= '0;
            r_fb_wr_data <= '0;
            r_ctl_fb_wr_en <= 1'b1;
            r_ctl_bg_force <= 1'b0;
            r_bg_color <= '0;
            r_last_fb_wr_addr <= '0;
        end else begin
            r_fb_wr_en <= 1'b0;
            if (w_access && i_pwrite) begin
                if (w_fb_hit && i_pstrb[0] && r_ctl_fb_wr_en) begin
                    r_fb_wr_en   <= 1'b1;
                    r_fb_wr_addr <= w_fb_off_ext[FB_ADDR_W+1:2];
                    r_fb_wr_data <= i_pwdata[29:0];
                    r_last_fb_wr_addr <= w_fb_off_ext[FB_ADDR_W+1:2];
                end else if (i_paddr == ADDR_CONTROL) begin
                    if (i_pstrb[0]) r_ctl_fb_wr_en <= i_pwdata[0];
                    if (i_pstrb[0]) r_ctl_bg_force <= i_pwdata[1];
                end else if (i_paddr == ADDR_BGCOLOR) begin
                    if (i_pstrb[0]) r_bg_color[ 7: 0] <= i_pwdata[ 7: 0];
                    if (i_pstrb[1]) r_bg_color[15: 8] <= i_pwdata[15: 8];
                    if (i_pstrb[2]) r_bg_color[23:16] <= i_pwdata[23:16];
                    if (i_pstrb[3]) r_bg_color[29:24] <= i_pwdata[29:24];
                end
            end
        end
    end

    assign o_vga_r = r_ctl_bg_force ? r_bg_color[29:20] : w_core_vga_r;
    assign o_vga_g = r_ctl_bg_force ? r_bg_color[19:10] : w_core_vga_g;
    assign o_vga_b = r_ctl_bg_force ? r_bg_color[ 9: 0] : w_core_vga_b;

    vga_controller
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .H_ACTIVE       ( H_ACTIVE          ), // [32] VGA horizontal active pixels
        .V_ACTIVE       ( V_ACTIVE          ), // [32] VGA vertical active pixels
        .MAX_W          ( MAX_W             ), // [32] maximum horizontal pixels
        .MAX_H          ( MAX_H             ), // [32] maximum vertical pixels
        .USE_FRAMEBUFFER( 1'b0              )) // [ 1] use framebuffer (1) or direct RGB input (0)
    u_vga_controller                           //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .i_clk          ( i_pclk            ), // [ 1] APB clock
        .i_rst_n         ( i_presetn         ), // [ 1] APB reset (active low)
        .i_red          ( r_vga_beat[ 9: 0] ), // [10] VGA red input
        .i_green        ( r_vga_beat[19:10] ), // [10] VGA green input
        .i_blue         ( r_vga_beat[29:20] ), // [10] VGA blue input
        /* verilator lint_off PINCONNECTEMPTY */
        .o_coord_x      (                   ), // [32] VGA horizontal pixel coordinate
        .o_coord_y      (                   ), // [32] VGA vertical pixel coordinate
        /* verilator lint_on PINCONNECTEMPTY */
        .i_fb_wr_en     ( r_fb_wr_en        ), // [ 1] framebuffer write enable
        .i_fb_wr_addr   ( r_fb_wr_addr      ), // [FB_ADDR_W] framebuffer write address
        .i_fb_wr_data   ( r_fb_wr_data      ), // [30] framebuffer write data
        //-------------------------------------//----------------------------------------
        // VGA Signals                         // Size & Descriptions
        //-------------------------------------//----------------------------------------
        .o_vga_r        ( w_core_vga_r      ), // [10] VGA red output
        .o_vga_g        ( w_core_vga_g      ), // [10] VGA green output
        .o_vga_b        ( w_core_vga_b      ), // [10] VGA blue output
        .o_hsync        ( o_hsync           ), // [ 1] VGA horizontal sync output
        .o_vsync        ( o_vsync           ), // [ 1] VGA vertical sync output
        .o_vga_sync     ( o_vga_sync        ), // [ 1] VGA sync output
        .o_vga_blank    ( o_vga_blank       ), // [ 1] VGA blank output
        .o_vga_clock    ( o_vga_clock       )); // [ 1] VGA clock output

endmodule : apb_vga
`default_nettype wire
