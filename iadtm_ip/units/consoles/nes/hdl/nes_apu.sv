//---------------------------------------------------------------------------------------
//  File:        nes_apu.sv
//  Module:      nes_apu
//  Description:
//      Compact NES APU bring-up model for CPU-visible register validation and
//      a simple audible output path on EP4CE6.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_apu
(   //------------------------------------------//---------------------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // Core clock
    input  wire         i_rst_n,                // Active low reset
    //------------------------------------------//---------------------------------------
    // CPU Interface                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_cpu_rd,               // CPU read strobe
    input  wire         i_cpu_wr,               // CPU write strobe
    input  wire  [ 4:0] i_cpu_reg_adr,          // CPU register address
    input  wire  [ 7:0] i_cpu_wdat,             // CPU write data
    output logic [ 7:0] o_cpu_rdat,             // CPU read data
    //------------------------------------------//---------------------------------------
    // DMC DMA Interface                        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic        o_dmc_dma_req,          // DMC DMA request
    output logic [15:0] o_dmc_dma_adr,          // DMC DMA address
    input  wire         i_dmc_dma_val,          // DMC DMA valid
    input  wire  [ 7:0] i_dmc_dma_dat,          // DMC DMA data
    output logic        o_irq_n,                // IRQ output (active low)
    output logic        o_audio_beep,           // Audio beep output (for debug)
    output logic [ 7:0] o_audio_level           // Audio level output
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam logic [8:0] AUDIO_DIV = 9'd256;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [8:0]  r_audio_div;                   // Audio clock divider
    // Pulse 0                                  //---------------------------------------
    logic [7:0]  r_pulse0_ctrl;                 // Pulse 0 control register
    logic [7:0]  r_pulse0_sweep;                // Pulse 0 sweep register
    logic [7:0]  r_pulse0_timer_lo;             // Pulse 0 timer low register
    logic [7:0]  r_pulse0_timer_hi;             // Pulse 0 timer high register
    logic [10:0] r_pulse0_per;                  // Pulse 0 period counter
    logic [10:0] r_pulse0_cnt;              // Pulse 0 counter
    logic        r_pulse0_phase;                // Pulse 0 phase
    logic [7:0]  r_pulse0_len;                  // Pulse 0 length counter
    logic        r_pulse0_env_start;            // Pulse 0 envelope start
    logic [3:0]  r_pulse0_env_div;              // Pulse 0 envelope divider
    logic [3:0]  r_pulse0_env_decay;            // Pulse 0 envelope decay
    logic        r_pulse0_sweep_reload;         // Pulse 0 sweep reload
    logic [2:0]  r_pulse0_sweep_div;            // Pulse 0 sweep divider
    // Pulse 1                                  //---------------------------------------
    logic [7:0]  r_pulse1_ctrl;                 // Pulse 1 control register
    logic [7:0]  r_pulse1_sweep;                // Pulse 1 sweep register
    logic [7:0]  r_pulse1_timer_lo;             // Pulse 1 timer low register
    logic [7:0]  r_pulse1_timer_hi;             // Pulse 1 timer high register
    logic [10:0] r_pulse1_per;                  // Pulse 1 period counter
    logic [10:0] r_pulse1_cnt;              // Pulse 1 counter
    logic        r_pulse1_phase;                // Pulse 1 phase
    logic [7:0]  r_pulse1_len;                  // Pulse 1 length counter
    logic        r_pulse1_env_start;            // Pulse 1 envelope start
    logic [3:0]  r_pulse1_env_div;              // Pulse 1 envelope divider
    logic [3:0]  r_pulse1_env_decay;            // Pulse 1 envelope decay
    logic        r_pulse1_sweep_reload;         // Pulse 1 sweep reload
    logic [2:0]  r_pulse1_sweep_div;            // Pulse 1 sweep divider
    // Triangle                                 //---------------------------------------
    logic [7:0]  r_triangle_ctrl;               // Triangle control register
    logic [7:0]  r_triangle_timer_lo;           // Triangle timer low register
    logic [7:0]  r_triangle_timer_hi;           // Triangle timer high register
    logic [10:0] r_triangle_per;                // Triangle period counter
    logic [10:0] r_triangle_cnt;            // Triangle counter
    logic [3:0]  r_triangle_step;               // Triangle step counter
    logic        r_triangle_up;                 // Triangle up/down flag
    logic [7:0]  r_triangle_len;                // Triangle length counter
    logic [6:0]  r_triangle_linear;             // Triangle linear counter
    logic        r_triangle_reload;             // Triangle linear counter reload flag
    // Noise                                    //---------------------------------------
    logic [7:0]  r_noise_ctrl;                  // Noise control register
    logic [11:0] r_noise_per;                   // Noise period counter
    logic [11:0] r_noise_cnt;               // Noise counter
    logic [14:0] r_noise_lfsr;                  // Noise LFSR
    logic [7:0]  r_noise_len;                   // Noise length counter
    logic        r_noise_mode;                  // Noise mode flag
    logic        r_noise_env_start;             // Noise envelope start
    logic [3:0]  r_noise_env_div;               // Noise envelope divider
    logic [3:0]  r_noise_env_decay;             // Noise envelope decay
    // DMC                                      //---------------------------------------
    logic [7:0]  r_dmc_ctrl;                    // DMC control register
    logic [10:0] r_dmc_per;                     // DMC period counter
    logic [10:0] r_dmc_cnt;                 // DMC counter
    logic [6:0]  r_dmc_level;                   // DMC level counter
    logic [11:0] r_dmc_len;                     // DMC length counter
    logic [7:0]  r_dmc_sample_adr;              // DMC sample address
    logic [7:0]  r_dmc_sample_len;              // DMC sample length
    logic [15:0] r_dmc_cur_adr;                 // DMC current address
    logic [7:0]  r_dmc_shift;                   // DMC shift register
    logic [3:0]  r_dmc_bits_remaining;          // DMC bits remaining
    // Frame Counter                            //---------------------------------------
    logic [7:0]  r_sts_ena;                     // Status enable register
    logic [7:0]  r_frame_ctrl;                  // Frame counter control register
    logic [12:0] r_frame_cnt;               // Frame counter
    logic [2:0]  r_frame_step;                  // Frame counter step
    logic        r_frame_irq;                   // Frame counter IRQ flag
    logic        r_dmc_irq;                     // DMC IRQ flag

    //----------------------------------------------------------------------------------
    // Tasks and Functions
    //-----------------------------------------------------------------------------------
    // Function to calculate period 
    // Input: High and low bytes representing the period
    // Output: Corresponding 11-bit period value
    // Example: i_hi = 8'b000_00111, i_lo = 8'b1111_1111 -> f_per_from_bytes = 11'b111_1111_1111
    function [10:0] f_per_from_bytes(input logic [7:0] i_hi, input logic [7:0] i_lo);
        begin
            f_per_from_bytes = {i_hi[2:0], i_lo} + 11'd1;
        end
    endfunction

    // Function to calculate length from byte.
    // Input: 8-bit value representing length
    // Output: Corresponding length in bytes
    // Example: i_value = 8'b000_00000 -> f_len_from_byte = 10
    function [7:0] f_len_from_byte(input logic [7:0] i_value);
        begin
            case (i_value[7:3])
                5'd0:  f_len_from_byte = 8'd10;
                5'd1:  f_len_from_byte = 8'd254;
                5'd2:  f_len_from_byte = 8'd20;
                5'd3:  f_len_from_byte = 8'd2;
                5'd4:  f_len_from_byte = 8'd40;
                5'd5:  f_len_from_byte = 8'd4;
                5'd6:  f_len_from_byte = 8'd80;
                5'd7:  f_len_from_byte = 8'd6;
                5'd8:  f_len_from_byte = 8'd160;
                5'd9:  f_len_from_byte = 8'd8;
                5'd10: f_len_from_byte = 8'd60;
                5'd11: f_len_from_byte = 8'd10;
                5'd12: f_len_from_byte = 8'd14;
                5'd13: f_len_from_byte = 8'd12;
                5'd14: f_len_from_byte = 8'd26;
                5'd15: f_len_from_byte = 8'd14;
                5'd16: f_len_from_byte = 8'd12;
                5'd17: f_len_from_byte = 8'd16;
                5'd18: f_len_from_byte = 8'd24;
                5'd19: f_len_from_byte = 8'd18;
                5'd20: f_len_from_byte = 8'd48;
                5'd21: f_len_from_byte = 8'd20;
                5'd22: f_len_from_byte = 8'd96;
                5'd23: f_len_from_byte = 8'd22;
                5'd24: f_len_from_byte = 8'd192;
                5'd25: f_len_from_byte = 8'd24;
                5'd26: f_len_from_byte = 8'd72;
                5'd27: f_len_from_byte = 8'd26;
                5'd28: f_len_from_byte = 8'd16;
                5'd29: f_len_from_byte = 8'd28;
                5'd30: f_len_from_byte = 8'd32;
                default: f_len_from_byte = 8'd30;
            endcase
        end
    endfunction

    // Function to calculate noise period from index.
    // Input: 4-bit index
    // Output: Corresponding 12-bit noise period value
    // Example: i_index = 4'b0000 -> f_noise_per = 12'd4
    function [11:0] f_noise_per(input logic [3:0] i_index);
        begin
            case (i_index)
                4'h0: f_noise_per = 12'd4;
                4'h1: f_noise_per = 12'd8;
                4'h2: f_noise_per = 12'd16;
                4'h3: f_noise_per = 12'd32;
                4'h4: f_noise_per = 12'd64;
                4'h5: f_noise_per = 12'd96;
                4'h6: f_noise_per = 12'd128;
                4'h7: f_noise_per = 12'd160;
                4'h8: f_noise_per = 12'd202;
                4'h9: f_noise_per = 12'd254;
                4'hA: f_noise_per = 12'd380;
                4'hB: f_noise_per = 12'd508;
                4'hC: f_noise_per = 12'd762;
                4'hD: f_noise_per = 12'd1016;
                4'hE: f_noise_per = 12'd2034;
                default: f_noise_per = 12'd4068;
            endcase
        end
    endfunction

    // Function to calculate DMC period from index.
    // Input: 4-bit index
    // Output: Corresponding 11-bit DMC period value
    // Example: i_index = 4'b0000 -> f_dmc_per = 11'd428
    function [10:0] f_dmc_per(input logic [3:0] i_index);
        begin
            case (i_index)
                4'h0: f_dmc_per = 11'd428;
                4'h1: f_dmc_per = 11'd380;
                4'h2: f_dmc_per = 11'd340;
                4'h3: f_dmc_per = 11'd320;
                4'h4: f_dmc_per = 11'd286;
                4'h5: f_dmc_per = 11'd254;
                4'h6: f_dmc_per = 11'd226;
                4'h7: f_dmc_per = 11'd214;
                4'h8: f_dmc_per = 11'd190;
                4'h9: f_dmc_per = 11'd160;
                4'hA: f_dmc_per = 11'd142;
                4'hB: f_dmc_per = 11'd128;
                4'hC: f_dmc_per = 11'd106;
                4'hD: f_dmc_per = 11'd85;
                4'hE: f_dmc_per = 11'd72;
                default: f_dmc_per = 11'd54;
            endcase
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------    
    // DMA request and address assignments for DMC channel. //---------------------------
    assign o_dmc_dma_req = r_sts_ena[4] &&                  // DMC channel enabled
                          (r_dmc_len != 12'd0) &&           // DMC has data to transfer
                          (r_dmc_bits_remaining == 4'd0);   // No bits remaining in the current byte
    assign o_dmc_dma_adr = r_dmc_cur_adr;                   // Current address for DMC DMA transfer
    assign o_irq_n = ~(r_frame_irq || r_dmc_irq);           // Active-low IRQ output, asserted when either frame or DMC IRQ is active
    
    always_comb begin
        unique case (i_cpu_reg_adr)                            // CPU register address decoding
            5'h15: begin                                       // CPU register 0x15 (status)
                o_cpu_rdat = {                                 // CPU register 0x15 (status) read data
                    r_dmc_irq,                                 // DMC IRQ status bit
                    r_frame_irq,                               // Frame IRQ status bit
                    1'b0,                                      // Unused bit
                    (r_dmc_len      != 12'd0) && r_sts_ena[4], // DMC channel active
                    (r_noise_len    !=  8'd0) && r_sts_ena[3], // Noise channel active
                    (r_triangle_len !=  8'd0) && r_sts_ena[2], // Triangle channel active
                    (r_pulse1_len   !=  8'd0) && r_sts_ena[1], // Pulse 1 channel active
                    (r_pulse0_len   !=  8'd0) && r_sts_ena[0]  // Pulse 0 channel active
                };
            end
            5'h17: o_cpu_rdat = r_frame_ctrl;                   // CPU register 0x17 (frame control)
            default: o_cpu_rdat = 8'h00;
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_audio_div         <= 9'd0;
            r_pulse0_ctrl       <= 8'h00;
            r_pulse0_sweep      <= 8'h00;
            r_pulse0_timer_lo   <= 8'h00;
            r_pulse0_timer_hi   <= 8'h00;
            r_pulse0_per     <= 11'd1;
            r_pulse0_cnt    <= 11'd1;
            r_pulse0_phase      <= 1'b0;
            r_pulse0_len     <= 8'd0;
            r_pulse0_env_start  <= 1'b0;
            r_pulse0_env_div    <= 4'd0;
            r_pulse0_env_decay  <= 4'd0;
            r_pulse0_sweep_reload <= 1'b0;
            r_pulse0_sweep_div  <= 3'd0;
            r_pulse1_ctrl       <= 8'h00;
            r_pulse1_sweep      <= 8'h00;
            r_pulse1_timer_lo   <= 8'h00;
            r_pulse1_timer_hi   <= 8'h00;
            r_pulse1_per     <= 11'd1;
            r_pulse1_cnt    <= 11'd1;
            r_pulse1_phase      <= 1'b0;
            r_pulse1_len     <= 8'd0;
            r_pulse1_env_start  <= 1'b0;
            r_pulse1_env_div    <= 4'd0;
            r_pulse1_env_decay  <= 4'd0;
            r_pulse1_sweep_reload <= 1'b0;
            r_pulse1_sweep_div  <= 3'd0;
            r_triangle_ctrl     <= 8'h00;
            r_triangle_timer_lo <= 8'h00;
            r_triangle_timer_hi <= 8'h00;
            r_triangle_per   <= 11'd1;
            r_triangle_cnt  <= 11'd1;
            r_triangle_step     <= 4'd0;
            r_triangle_up       <= 1'b1;
            r_triangle_len   <= 8'd0;
            r_triangle_linear   <= 7'd0;
            r_triangle_reload   <= 1'b0;
            r_noise_ctrl        <= 8'h00;
            r_noise_per      <= 12'd1;
            r_noise_cnt     <= 12'd1;
            r_noise_lfsr        <= 15'h4000;
            r_noise_len      <= 8'd0;
            r_noise_mode        <= 1'b0;
            r_noise_env_start   <= 1'b0;
            r_noise_env_div     <= 4'd0;
            r_noise_env_decay   <= 4'd0;
            r_dmc_ctrl          <= 8'h00;
            r_dmc_per        <= 11'd1;
            r_dmc_cnt       <= 11'd1;
            r_dmc_level         <= 7'd0;
            r_dmc_len        <= 12'd0;
            r_dmc_sample_adr   <= 8'd0;
            r_dmc_sample_len <= 8'd0;
            r_dmc_cur_adr  <= 16'hC000;
            r_dmc_shift         <= 8'd0;
            r_dmc_bits_remaining <= 4'd0;
            r_sts_ena     <= 8'h00;
            r_frame_ctrl        <= 8'h00;
            r_frame_cnt     <= 13'd0;
            r_frame_step        <= 3'd0;
            r_frame_irq         <= 1'b0;
            r_dmc_irq           <= 1'b0;
            o_audio_beep        <= 1'b0;
            o_audio_level       <= 8'h00;
        end else begin
            if (i_cpu_wr) begin
                unique case (i_cpu_reg_adr)                         // CPU register address decoding                    
                    5'h00: r_pulse0_ctrl     <= i_cpu_wdat;         // CPU register 0x00 (pulse 0 control)
                                                                    // [7:4] volume/envelope
                                                                    // [3  ] unused
                                                                    // [2  ] duty cycle
                                                                    // [1  ] constant volume                    
                                                                    // [0  ] length counter halt                    
                    5'h01: begin                                    // CPU register 0x01 (pulse 0 sweep) 
                        // Register Values                          //---------------------------
                        r_pulse0_sweep <= i_cpu_wdat;               // [7:0] pulse 0 sweep
                                                                    // [7  ] sweep enable
                                                                    // [6:4] sweep period
                                                                    // [3  ] sweep negate
                                                                    // [2:0] sweep shift
                        // Control Signals                          //---------------------------
                        r_pulse0_sweep_reload <= 1'b1;              // pulse 0 sweep reload
                    end                                             //
                    5'h02: begin                                    // CPU register 0x02 (pulse 0 timer low)
                        // Register Values                          //---------------------------  
                        r_pulse0_timer_lo <= i_cpu_wdat;            // [7:0] pulse 0 timer low
                        // Control Signals                          //-----------------------
                        r_pulse0_per   <= f_per_from_bytes(r_pulse0_timer_hi, i_cpu_wdat); // pulse 0 period
                    end                                             //
                    5'h03: begin                                    // CPU register 0x03 (pulse 0 timer high)
                        // Register Values                          //---------------------------
                        r_pulse0_timer_hi <= i_cpu_wdat;            // [7:0] pulse 0 timer high
                        // Control Signals                          //---------------------------
                        r_pulse0_per <= f_per_from_bytes(i_cpu_wdat, r_pulse0_timer_lo);  // pulse 0 period
                        r_pulse0_cnt <= f_per_from_bytes(i_cpu_wdat, r_pulse0_timer_lo); // pulse 0 counter
                        r_pulse0_len <= f_len_from_byte(i_cpu_wdat);// pulse 0 length
                        r_pulse0_env_start <= 1'b1;                 // pulse 0 envelope start
                    end                                             //
                    5'h04: r_pulse1_ctrl     <= i_cpu_wdat;         // CPU register 0x04 (pulse 1 control) 
                                                                    // [7:4] volume/envelope
                                                                    // [3  ] unused
                                                                    // [2  ] duty cycle
                                                                    // [1  ] constant volume                    
                                                                    // [0  ] length counter halt                    
                    5'h05: begin                                    // CPU register 0x05 (pulse 1 sweep)
                        // Register Values                          //---------------------------
                        r_pulse1_sweep <= i_cpu_wdat;               // [7:0] pulse 1 sweep
                                                                    // [7  ] sweep enable
                                                                    // [6:4] sweep period
                                                                    // [3  ] sweep negate
                                                                    // [2:0] sweep shift
                        // Control Signals                          //---------------------------
                        r_pulse1_sweep_reload <= 1'b1;              // pulse 1 sweep reload  
                    end                                             // 5'h05: pulse 1 sweep          
                    5'h06: begin                                    // CPU register 0x06 (pulse 1 timer low)
                        // Register Values                          //---------------------------
                        r_pulse1_timer_lo <= i_cpu_wdat;            // [7:0] pulse 1 timer low
                        // Control Signals                          //---------------------------
                        r_pulse1_per   <= f_per_from_bytes(r_pulse1_timer_hi, i_cpu_wdat); // pulse 1 period
                    end                                             //
                    5'h07: begin                                    // CPU register 0x07 (pulse 1 timer high)
                        // Register Values                          //---------------------------
                        r_pulse1_timer_hi <= i_cpu_wdat;            // [7:0] pulse 1 timer high
                        // Control Signals                          //---------------------------
                        r_pulse1_per <= f_per_from_bytes(i_cpu_wdat, r_pulse1_timer_lo); // pulse 1 period
                        r_pulse1_cnt <= f_per_from_bytes(i_cpu_wdat, r_pulse1_timer_lo); // pulse 1 counter
                        r_pulse1_len <= f_len_from_byte(i_cpu_wdat); // pulse 1 length
                        r_pulse1_env_start <= 1'b1; // pulse 1 envelope start
                    end                                             
                    5'h08: r_triangle_ctrl   <= i_cpu_wdat;         // CPU register 0x08 (triangle control)
                    5'h0A: begin                                    // CPU register 0x0A (triangle timer low)
                        // Register Values                          //---------------------------
                        r_triangle_timer_lo <= i_cpu_wdat;          // timer low register
                        // Control Signals                          //---------------------------
                        r_triangle_per   <= f_per_from_bytes(r_triangle_timer_hi, i_cpu_wdat); // triangle period
                    end
                    5'h0B: begin                                    // CPU register 0x0B (triangle timer high)
                        // Register Values                          //---------------------------
                        r_triangle_timer_hi <= i_cpu_wdat;          // [7:0] Length Counter Load / Timer High
                        // [7:3] (LLLLL): Length counter index to look up duration table.
                        // [2:0] (TTT): Upper 3 bits of the 11-bit timer frequency value. Also reloads linear counter.                        
                        // Control Signals                          //---------------------------
                        r_triangle_per   <= f_per_from_bytes(i_cpu_wdat, r_triangle_timer_lo); // triangle period
                        r_triangle_cnt  <= f_per_from_bytes(i_cpu_wdat, r_triangle_timer_lo); // triangle counter
                        r_triangle_len   <= f_len_from_byte(i_cpu_wdat); // triangle length
                        r_triangle_reload   <= 1'b1; // triangle reload 
                    end                                             //
                    5'h0C: begin                                    // CPU register 0x0C (noise control)
                        // Register Values                          //---------------------------
                        r_noise_ctrl      <= i_cpu_wdat;            // Length Counter Halt / Constant Volume / Volume
                        // [7:6] (R) Unused / Control bits 
                        // [5  ] (L) Loop envelope / disable length counter: 
                        // - When set (1), the length counter is halted from decrementing, and the volume envelope loops continuously. 
                        // - When clear (0), the length counter is active (controlled by $400F), and the volume envelope operates as a one-shot.
                        // [4  ] (C) Constant volume / envelope flag:
                        // - When set (1), the envelope generator is disabled, and the lower 4 bits (VVVV) specify a direct constant volume level.
                        // - When clear (0), the lower 4 bits (VVVV) act as the rate/period for the internal volume decay envelope.
                        // [3:0] (VVVV) – Volume / Envelope period:
                        // - If C = 1, sets the static volume from 0 (silence) to 15 (maximum volume).
                        // - If C = 0, sets the speed/divider period of the volume decay envelope.
                    end                                             //
                    5'h0E: begin                                    // CPU register 0x0E (noise period/mode)
                        // Register Values                          //---------------------------
                        r_noise_mode     <= i_cpu_wdat[7];          // set noise mode
                                                                    // [7  ] noise mode
                                                                    // [6:4] unused
                                                                    // [3:0] noise period
                        // ### `$400E` — Loop Noise / Period Index
                        // * **Bit Format:** `L--- PPPP`
                        // * **Bit 7 (`L`):** Loop noise mode toggle (`1` = short periodic noise sequence, metallic sound; `0` = long pseudo-random noise sequence).
                        // * **Bits 6–4:** Unused.
                        // * **Bits 3–0 (`PPPP`):** Period index mapping to noise frequency table.                        
                        // Control Signals                          //---------------------------
                        r_noise_per   <= f_noise_per(i_cpu_wdat[3:0]);  // set noise period
                        r_noise_cnt  <= f_noise_per(i_cpu_wdat[3:0]);  // initialize noise counter
                    end
                    5'h0F: begin                                    // CPU register 0x0F (noise length/envelope)
                        // Register Values                          //---------------------------
                        r_noise_len <= f_len_from_byte(i_cpu_wdat); // noise length

                        // ### `$400F` — Length Counter Load
                        // * **Bit Format:** `LLLL L---`
                        // * **Bits 7–3 (`LLLLL`):** Length counter index to look up duration table.
                        // * **Bits 2–0:** Unused.

                                                                    // [7:3] unused
                                                                    // [2:0] noise length index
                        // Control Signals                          //---------------------------
                        r_noise_env_start <= 1'b1;                  // start noise envelope
                    end
                    5'h10: begin                                    // CPU register 0x10 (DMC control)
                        // Register Values                          //---------------------------
                        r_dmc_ctrl    <= i_cpu_wdat;                // IRQ Enable / Loop / Frequency Index
                        //
                        // [7  ] (I): IRQ enable flag (1 = trigger CPU interrupt on sample finish).
                        // [6  ] (L): Loop sample flag (1 = continuously loop sample data).
                        // [5:4] (R): Unused.
                        // [3:0] (R): Rate/frequency index mapping to DMC pitch speed table.
                        // Control Signals                          //---------------------------
                        r_dmc_per  <= f_dmc_per(i_cpu_wdat[3:0]);   // DMC period based on frequency index
                        r_dmc_cnt <= f_dmc_per(i_cpu_wdat[3:0]);    // DMC counter initialized based on frequency index
                    end
                    5'h11: begin                                    // CPU register 0x11 (DMC level)
                        // Register Values                          //---------------------------
                        r_dmc_level         <= i_cpu_wdat[6:0];     // DMC level (7-bit)
                        // [7  ] (R): Unused.
                        // [6:0] (D): DMC level (7-bit).
                    end

                    5'h12: begin                                    // CPU register 0x12 (DMC sample address)
                        // Register Values                          //-----------------------
                        r_dmc_sample_adr   <= i_cpu_wdat;           // CPU register 0x12 (DMC sample address)
                        // [7:0] (A): Specifies start memory address of sample: Address = `$C000 + (A * 64)`).
                    end
                    5'h13: begin                                    // CPU register 0x13 (DMC sample length) 
                        // Register Values                          //---------------------------
                        r_dmc_sample_len <= i_cpu_wdat;             // Sample Length in bytes 
                        // [7:0] (L: Specifies bytes in sample: Length = L*16+1
                    end                                             //
                    5'h15: begin                                    // CPU register 0x15 Status Control
                        // Register Values                          //--------------------
                        r_sts_ena <= i_cpu_wdat;                    // Status enable register
                        // [7:5] (R) Unused.
                        // [4  ] (D) DMC channel enable flag status.
                        // [3  ] (N) Noise channel enable flag status.
                        // [2  ] (T) Triangle channel enable flag status.
                        // [1  ] (2) Pulse 2 channel enable flag status.
                        // [0  ] (1) Pulse 1 channel enable flag status.            
                        // Control Signals                      //---------------------------
                        if (!i_cpu_wdat[0]) r_pulse0_len   <= 8'd0;
                        if (!i_cpu_wdat[1]) r_pulse1_len   <= 8'd0;
                        if (!i_cpu_wdat[2]) r_triangle_len <= 8'd0;
                        if (!i_cpu_wdat[3]) r_noise_len    <= 8'd0;
                        if (!i_cpu_wdat[4]) begin               // DMC channel disabled
                            // Clear DMC length and bits remaining when channel is disabled.
                            r_dmc_len <= 12'd0;
                            r_dmc_bits_remaining <= 4'd0;
                        end
                        if ( i_cpu_wdat[4] &&                   // DMC channel enabled
                            (r_dmc_len == 12'd0)) begin         //  and length is zero
                            r_dmc_len <= {r_dmc_sample_len, 4'b0000} + 12'd1;   // Set DMC length based on sample length
                            r_dmc_cur_adr <= {2'b11, r_dmc_sample_adr, 6'b000000}; // Set DMC current address based on sample address
                            r_dmc_bits_remaining <= 4'd0; // Clear DMC bits remaining
                        end
                    end
                    5'h17: begin                                    // CPU register 0x17 (frame counter)
                        // Register Values                          //----------------------------
                        r_frame_ctrl    <= i_cpu_wdat;              // Set frame counter control register
                        // 
                        // Control Signals                      //---------------------------
                        r_frame_cnt <= 13'd0;
                        r_frame_step    <= 3'd0;
                    end
                    default: begin
                    end
                endcase
            end

            if (i_dmc_dma_val) begin
                r_dmc_shift <= i_dmc_dma_dat;
                r_dmc_bits_remaining <= 4'd8;
                if (r_dmc_len > 12'd1) begin
                    r_dmc_len <= r_dmc_len - 12'd1;
                    r_dmc_cur_adr <= (r_dmc_cur_adr == 16'hFFFF) ?
                                          16'h8000 : r_dmc_cur_adr + 16'd1;
                end else if (r_dmc_ctrl[6]) begin
                    r_dmc_len <= {r_dmc_sample_len, 4'b0000} + 12'd1;
                    r_dmc_cur_adr <= {2'b11, r_dmc_sample_adr, 6'b000000};
                end else begin
                    r_dmc_len <= 12'd0;
                    if (r_dmc_ctrl[7])
                        r_dmc_irq <= 1'b1;
                end
            end

            if (r_frame_cnt == 13'd7456) begin
                r_frame_cnt <= 13'd0;

                if (r_pulse0_env_start) begin
                    r_pulse0_env_start <= 1'b0;
                    r_pulse0_env_decay <= 4'd15;
                    r_pulse0_env_div   <= r_pulse0_ctrl[3:0];
                end else if (r_pulse0_env_div == 4'd0) begin
                    r_pulse0_env_div <= r_pulse0_ctrl[3:0];
                    if (r_pulse0_env_decay != 4'd0)
                        r_pulse0_env_decay <= r_pulse0_env_decay - 4'd1;
                    else if (r_pulse0_ctrl[5])
                        r_pulse0_env_decay <= 4'd15;
                end else begin
                    r_pulse0_env_div <= r_pulse0_env_div - 4'd1;
                end

                if (r_pulse1_env_start) begin
                    r_pulse1_env_start <= 1'b0;
                    r_pulse1_env_decay <= 4'd15;
                    r_pulse1_env_div   <= r_pulse1_ctrl[3:0];
                end else if (r_pulse1_env_div == 4'd0) begin
                    r_pulse1_env_div <= r_pulse1_ctrl[3:0];
                    if (r_pulse1_env_decay != 4'd0)
                        r_pulse1_env_decay <= r_pulse1_env_decay - 4'd1;
                    else if (r_pulse1_ctrl[5])
                        r_pulse1_env_decay <= 4'd15;
                end else begin
                    r_pulse1_env_div <= r_pulse1_env_div - 4'd1;
                end

                if (r_noise_env_start) begin
                    r_noise_env_start <= 1'b0;
                    r_noise_env_decay <= 4'd15;
                    r_noise_env_div   <= r_noise_ctrl[3:0];
                end else if (r_noise_env_div == 4'd0) begin
                    r_noise_env_div <= r_noise_ctrl[3:0];
                    if (r_noise_env_decay != 4'd0)
                        r_noise_env_decay <= r_noise_env_decay - 4'd1;
                    else if (r_noise_ctrl[5])
                        r_noise_env_decay <= 4'd15;
                end else begin
                    r_noise_env_div <= r_noise_env_div - 4'd1;
                end

                if (r_triangle_reload)
                    r_triangle_linear <= r_triangle_ctrl[6:0];
                else if (r_triangle_linear != 7'd0)
                    r_triangle_linear <= r_triangle_linear - 7'd1;
                if (!r_triangle_ctrl[7])
                    r_triangle_reload <= 1'b0;

                if ((!r_frame_ctrl[7] && ((r_frame_step == 3'd1) || (r_frame_step == 3'd3))) ||
                    (r_frame_ctrl[7] && ((r_frame_step == 3'd1) || (r_frame_step == 3'd4)))) begin
                    if ((r_pulse0_len != 8'd0) && !r_pulse0_ctrl[5])
                        r_pulse0_len <= r_pulse0_len - 8'd1;
                    if ((r_pulse1_len != 8'd0) && !r_pulse1_ctrl[5])
                        r_pulse1_len <= r_pulse1_len - 8'd1;
                    if ((r_triangle_len != 8'd0) && !r_triangle_ctrl[7])
                        r_triangle_len <= r_triangle_len - 8'd1;
                    if ((r_noise_len != 8'd0) && !r_noise_ctrl[5])
                        r_noise_len <= r_noise_len - 8'd1;

                    if (r_pulse0_sweep_reload) begin
                        r_pulse0_sweep_reload <= 1'b0;
                        r_pulse0_sweep_div <= r_pulse0_sweep[6:4];
                    end else if (r_pulse0_sweep_div != 3'd0) begin
                        r_pulse0_sweep_div <= r_pulse0_sweep_div - 3'd1;
                    end else begin
                        r_pulse0_sweep_div <= r_pulse0_sweep[6:4];
                        if (r_pulse0_sweep[7] && (r_pulse0_sweep[2:0] != 3'd0) && (r_pulse0_per >= 11'd8)) begin
                            if (r_pulse0_sweep[3])
                                r_pulse0_per <= r_pulse0_per - (r_pulse0_per >> r_pulse0_sweep[2:0]) - 11'd1;
                            else if (({1'b0, r_pulse0_per} + ({1'b0, r_pulse0_per} >> r_pulse0_sweep[2:0])) <= 12'h7FF)
                                r_pulse0_per <= r_pulse0_per + (r_pulse0_per >> r_pulse0_sweep[2:0]);
                        end
                    end

                    if (r_pulse1_sweep_reload) begin
                        r_pulse1_sweep_reload <= 1'b0;
                        r_pulse1_sweep_div <= r_pulse1_sweep[6:4];
                    end else if (r_pulse1_sweep_div != 3'd0) begin
                        r_pulse1_sweep_div <= r_pulse1_sweep_div - 3'd1;
                    end else begin
                        r_pulse1_sweep_div <= r_pulse1_sweep[6:4];
                        if (r_pulse1_sweep[7] && (r_pulse1_sweep[2:0] != 3'd0) && (r_pulse1_per >= 11'd8)) begin
                            if (r_pulse1_sweep[3])
                                r_pulse1_per <= r_pulse1_per - (r_pulse1_per >> r_pulse1_sweep[2:0]) - 11'd1;
                            else if (({1'b0, r_pulse1_per} + ({1'b0, r_pulse1_per} >> r_pulse1_sweep[2:0])) <= 12'h7FF)
                                r_pulse1_per <= r_pulse1_per + (r_pulse1_per >> r_pulse1_sweep[2:0]);
                        end
                    end
                end

                if (!r_frame_ctrl[7] && (r_frame_step == 3'd3) && !r_frame_ctrl[6])
                    r_frame_irq <= 1'b1;

                if ((!r_frame_ctrl[7] && (r_frame_step == 3'd3)) ||
                    (r_frame_ctrl[7] && (r_frame_step == 3'd4)))
                    r_frame_step <= 3'd0;
                else
                    r_frame_step <= r_frame_step + 3'd1;
            end else begin
                r_frame_cnt <= r_frame_cnt + 13'd1;
            end

            if (i_cpu_rd && (i_cpu_reg_adr == 5'h15))
                r_frame_irq <= 1'b0;
            if (i_cpu_wr && (i_cpu_reg_adr == 5'h17) && i_cpu_wdat[6])
                r_frame_irq <= 1'b0;
            if ((i_cpu_wr && (i_cpu_reg_adr == 5'h15)) ||
                (i_cpu_wr && (i_cpu_reg_adr == 5'h10) && !i_cpu_wdat[7]))
                r_dmc_irq <= 1'b0;

            if (!i_dmc_dma_val &&
                !(i_cpu_wr && ((i_cpu_reg_adr == 5'h10) ||
                               (i_cpu_reg_adr == 5'h11) ||
                               (i_cpu_reg_adr == 5'h15))) &&
                r_sts_ena[4] && (r_dmc_bits_remaining != 4'd0)) begin
                if (r_dmc_cnt == 11'd0) begin
                    r_dmc_cnt <= r_dmc_per;
                    if (r_dmc_shift[0] && (r_dmc_level <= 7'd125))
                        r_dmc_level <= r_dmc_level + 7'd2;
                    else if (!r_dmc_shift[0] && (r_dmc_level >= 7'd2))
                        r_dmc_level <= r_dmc_level - 7'd2;
                    r_dmc_shift <= {1'b0, r_dmc_shift[7:1]};

                    r_dmc_bits_remaining <= r_dmc_bits_remaining - 4'd1;
                end else begin
                    r_dmc_cnt <= r_dmc_cnt - 11'd1;
                end
            end

            if (r_audio_div == AUDIO_DIV - 9'd1) begin
                logic [8:0] pulse0_mix;
                logic [8:0] pulse1_mix;
                logic [8:0] triangle_mix;
                logic [8:0] noise_mix;
                logic [8:0] dmc_mix;
                logic [9:0] mix_sum;
                logic feedback;

                r_audio_div <= 9'd0;

                if (r_sts_ena[0] && (r_pulse0_len != 8'd0)) begin
                    if (r_pulse0_cnt == 11'd0) begin
                        r_pulse0_cnt <= (r_pulse0_per == 11'd0) ? 11'd1 : r_pulse0_per;
                        r_pulse0_phase <= ~r_pulse0_phase;
                    end else begin
                        r_pulse0_cnt <= r_pulse0_cnt - 11'd1;
                    end
                end else begin
                    r_pulse0_phase <= 1'b0;
                end

                if (r_sts_ena[1] && (r_pulse1_len != 8'd0)) begin
                    if (r_pulse1_cnt == 11'd0) begin
                        r_pulse1_cnt <= (r_pulse1_per == 11'd0) ? 11'd1 : r_pulse1_per;
                        r_pulse1_phase <= ~r_pulse1_phase;
                    end else begin
                        r_pulse1_cnt <= r_pulse1_cnt - 11'd1;
                    end
                end else begin
                    r_pulse1_phase <= 1'b0;
                end

                if (r_sts_ena[2] && (r_triangle_len != 8'd0) && (r_triangle_linear != 7'd0)) begin
                    if (r_triangle_cnt == 11'd0) begin
                        r_triangle_cnt <= (r_triangle_per == 11'd0) ? 11'd1 : r_triangle_per;
                        if (r_triangle_up) begin
                            if (r_triangle_step == 4'd15) begin
                                r_triangle_up <= 1'b0;
                                r_triangle_step <= 4'd14;
                            end else begin
                                r_triangle_step <= r_triangle_step + 4'd1;
                            end
                        end else begin
                            if (r_triangle_step == 4'd0) begin
                                r_triangle_up <= 1'b1;
                                r_triangle_step <= 4'd1;
                            end else begin
                                r_triangle_step <= r_triangle_step - 4'd1;
                            end
                        end
                    end else begin
                        r_triangle_cnt <= r_triangle_cnt - 11'd1;
                    end
                end else begin
                    r_triangle_step <= 4'd0;
                    r_triangle_up   <= 1'b1;
                end

                if (r_sts_ena[3] && (r_noise_len != 8'd0)) begin
                    if (r_noise_cnt == 12'd0) begin
                        feedback = r_noise_lfsr[0] ^ (r_noise_mode ? r_noise_lfsr[6] : r_noise_lfsr[1]);
                        r_noise_cnt <= (r_noise_per == 12'd0) ? 12'd1 : r_noise_per;
                        r_noise_lfsr    <= {feedback, r_noise_lfsr[14:1]};
                    end else begin
                        r_noise_cnt <= r_noise_cnt - 12'd1;
                    end
                end else begin
                    r_noise_lfsr <= 15'h4000;
                end

                pulse0_mix   = (r_sts_ena[0] && r_pulse0_phase && (r_pulse0_len != 8'd0)) ?
                               ({5'b00000, (r_pulse0_ctrl[4] ? r_pulse0_ctrl[3:0] : r_pulse0_env_decay)} << 2) : 9'd0;
                pulse1_mix   = (r_sts_ena[1] && r_pulse1_phase && (r_pulse1_len != 8'd0)) ?
                               ({5'b00000, (r_pulse1_ctrl[4] ? r_pulse1_ctrl[3:0] : r_pulse1_env_decay)} << 2) : 9'd0;
                triangle_mix = (r_sts_ena[2] && (r_triangle_len != 8'd0) && (r_triangle_linear != 7'd0)) ? ({5'b00000, r_triangle_step} << 1) : 9'd0;
                noise_mix    = (r_sts_ena[3] && (r_noise_len != 8'd0) && !r_noise_lfsr[0]) ?
                               ({5'b00000, (r_noise_ctrl[4] ? r_noise_ctrl[3:0] : r_noise_env_decay)} << 1) : 9'd0;
                dmc_mix      = {2'b00, r_dmc_level};

                mix_sum = pulse0_mix + pulse1_mix + triangle_mix + noise_mix + dmc_mix;
                o_audio_level <= (mix_sum[9:8] != 2'b00) ? 8'hFF : mix_sum[7:0];
                o_audio_beep  <= (r_sts_ena[0] && r_pulse0_phase)
                               ^ (r_sts_ena[1] && r_pulse1_phase)
                               ^ (r_sts_ena[2] && r_triangle_step[0])
                               ^ (r_sts_ena[3] && r_noise_lfsr[0])
                               ^ (r_sts_ena[4] && r_dmc_level[0]);
            end else begin
                r_audio_div <= r_audio_div + 9'd1;
            end
        end
    end

endmodule : nes_apu
