//---------------------------------------------------------------------------------------
// File Name: ps1_gpu.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 GPU (Graphics Processing Unit)
//      Custom 2D/3D rasterizer with 1 MB of dedicated VRAM. The CPU talks to
//      the GPU through exactly two 32-bit ports:
//        GP0 (0x1F801810) - drawing commands / packet data (write),
//                            VRAM readback / "GPUREAD" (read)
//        GP1 (0x1F801814) - display control commands (write),
//                            GPUSTAT status register (read)
//      DMA channel 2 (GPU) feeds the GP0 command FIFO directly from main RAM
//      for fast polygon/image transfers; that path is exposed here as a
//      separate write-only port so a future DMA controller can drive it
//      without going through the programmed-I/O bus slave port.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_gpu
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire         i_gp1,          // 0 = GP0 (data) access, 1 = GP1 (control) access
    input  wire  [31:0] i_wdat,         // Write data (GP0 command/packet or GP1 control word)
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data (GPUREAD on GP0, GPUSTAT on GP1)
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // DMA2 (GPU) FIFO feed             // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_dma_wr,       // DMA write strobe direct into the GP0 FIFO
    input  wire  [31:0] i_dma_wdat,     // DMA write data direct into the GP0 FIFO
    output logic        o_dma_req,      // FIFO has room / ready for next DMA word
    //----------------------------------//-----------------------------------------------
    // Video timing / pixel output      // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_vga_hsync,    // VGA horizontal sync (active high)
    output wire         o_vga_vsync,    // VGA vertical sync (active high)
    output wire  [ 7:0] o_vga_r,        // VGA red signal (8-bit)
    output wire  [ 7:0] o_vga_g,        // VGA green signal (8-bit)
    output wire  [ 7:0] o_vga_b,        // VGA blue signal (8-bit)
    //----------------------------------//-----------------------------------------------
    // Interrupt                        // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_irq           // GPU interrupt request (IRQ1, active high)
);

endmodule : ps1_gpu
`default_nettype wire
