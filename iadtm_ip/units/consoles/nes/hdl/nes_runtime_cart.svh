// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_runtime_cart.svh
//  Description:
//      Optional run-time cartridge. A board that loads games while it runs (the ZedBoard
//      image, from an SD card) defines NES_RUNTIME_CART together with NES_EXTERNAL_PRG.
//      Then nes_cart builds every mapper (0, 1, 2, 3, 4, 5, 7) and uses the one
//      i_rt_mapper names, each sized for a 256 KB PRG ROM (the board masks the PRG
//      address to the game's size); nes_vga_bg_test keeps 128 KB of CHR, masked with
//      i_rt_chr_mask, takes CHR RAM writes when i_rt_chr_ram, mirrors the nametables as
//      i_rt_mirror_v says for the mappers that do not set it, and takes the board's CHR
//      bytes on i_rt_chr_we / i_rt_chr_adr / i_rt_chr_dat (the CHR byte address; the
//      board writes only while the console is in reset). The build-time cartridge
//      (nes_cart_data.svh, the CHR planes) is still the power-up contents; the board
//      gives its settings until it loads another. i_rt_clk_rst_n resets the system clock
//      divider instead of i_rst_n, so the system clock (and the CHR planes) keep running
//      while the console is held in reset for the load; the board gives it the reset of
//      its own matching divider, so the two stay in phase. These macros carry the signals
//      from the nes top to nes_cart and nes_vga_bg_test. Without NES_RUNTIME_CART they are
//      empty and nothing changes.
//---------------------------------------------------------------------------------------
`ifndef NES_RUNTIME_CART_SVH
`define NES_RUNTIME_CART_SVH
`ifdef NES_RUNTIME_CART
`define NES_RT_PORTS , input wire i_rt_clk_rst_n, input wire [7:0] i_rt_mapper, input wire i_rt_mirror_v, input wire i_rt_chr_ram, \
    input wire [16:0] i_rt_chr_mask, input wire i_rt_chr_we, input wire [16:0] i_rt_chr_adr, input wire [7:0] i_rt_chr_dat
`define NES_RT_CONN , .i_rt_clk_rst_n(i_rt_clk_rst_n), .i_rt_mapper(i_rt_mapper), .i_rt_mirror_v(i_rt_mirror_v), .i_rt_chr_ram(i_rt_chr_ram), \
    .i_rt_chr_mask(i_rt_chr_mask), .i_rt_chr_we(i_rt_chr_we), .i_rt_chr_adr(i_rt_chr_adr), .i_rt_chr_dat(i_rt_chr_dat)
`else
`define NES_RT_PORTS
`define NES_RT_CONN
`endif
`endif
