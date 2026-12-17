// Author: Kyle D. Gilsdorf
// `define DUMP_VCD
`define GPS_TEST
`timescale 1ps / 1ps
module non_commensurate_sample_mapper_tb;
    import NonCommensurateSampleMapperHDL_pkg::*;
    //---------------------------------------------------------------------------------------------
    // Type definitions
    //---------------------------------------------------------------------------------------------
    typedef enum bit {
        SILENT = 0,
        VERBOSE = 1
    } verbosity_t;

`ifndef LENGTH
    `define LENGTH 4096
`endif

`ifndef PRN_SIGNAL_NO
    `define PRN_SIGNAL_NO 1
`endif

    //---------------------------------------------------------------------------------------------
    // Local Parameters
    //---------------------------------------------------------------------------------------------
    // AXI-Memory Mapped Clock              //-----------------------------------------------------
    localparam real AXIM_P  = 20.0;         // 20.0ns
    localparam real AXIM_HP = AXIM_P/2.0;   // 10.0ns
    // AXI-Stream Core Clock (200.00MHz)    //-----------------------------------------------------
    localparam real AXIS_P  = 5.0;          //  5.0ns
    localparam real AXIS_HP = AXIS_P/2.0;   //
    // AXI-Stream Frame Clock (375.00MHz)   //-----------------------------------------------------
    localparam real AXIS_FP = 2.667;        //  2.667ns
    localparam real AXIS_FHP= AXIS_FP/2.0;  //  1.333ns
    // AXI-Stream DAC Clock                 //
    localparam real AXIS_DP = AXIS_FP/16.0; //
    localparam real AXIS_DHP= AXIS_DP/2.0;  //
    // Symbol/Waveform Mapings              //-----------------------------------------------------
    localparam bit [2:0] PSIN = 3'b100;     // +SIN Test Tone
    localparam bit [2:0] NSIN = 3'b101;     // -SIN Test Tone
    localparam bit [2:0] PCOS = 3'b110;     // +COS Test Tone
    localparam bit [2:0] NCOS = 3'b111;     // -COS Test Tone
    localparam bit [2:0] PSIN_PCOS = 3'b011;// +SIN +COS GPS Waveform
    localparam bit [2:0] NSIN_PCOS = 3'b001;// -SIN +COS GPS Waveform
    localparam bit [2:0] PSIN_NCOS = 3'b010;// +SIN -COS GPS Waveform
    localparam bit [2:0] NSIN_NCOS = 3'b000;// -SIN -COS GPS Waveform

    //---------------------------------------------------------------------------------------------
    // Local Nets
    //---------------------------------------------------------------------------------------------
    // Globals                                  //-------------------------------------------------
    verbosity_t        verbosity;               // [verification] How much information do you want?
    bit                failure = 0;             // [verification] Did we see an error in the simulaton?
    int                pass_count = 0;          // [verification] Number of checks that passed
    int                fail_count = 0;          // [verification] Number of checks that failed
    bit                timeout = 1'b0;          //
    event              gps_test_start;          // Test start event
    event              gps_test_end;            // Test done event
    event              tone_test_start;         // Test start event
    event              tone_test_end;           // Test done event
    uint64_t           counter;                 //
    uint8_t            test_case;
    // AXI-Stream Symbol Interface              //-------------------------------------------------
    bit                axis_clk = 1'b1;         // [stimulus] AXI Stream Clock (Core Processing Clock)
    bit                axis_rst = 1'b1;         // [stimulus] AXI Stream Reset (Active-High)
    // AXI-Memory-Mapped Interface              //-------------------------------------------------
    bit                axim_clk = 1'b1;         // [stimulus] AXI Memory Mapped Clock (Configuration Clock)
    bit                axim_rst = 1'b1;         // [stimulus] AXI Memory Mapped Reset (Active-High)
    // AXI-Stream DAC Interface                 //-------------------------------------------------
    bit                axis_dac_clk = 1'b1;     //
    // Traffic Control                          //-------------------------------------------------
    bit                arm = 1'b0;              // [stimulus] Transmit signal in space.
    reg                first_chip_r;            //
    wire               first_chip;              // [stimulus] Positive Edge Detect of Arm and Ready
    bit                tone_enable = 1'b0;      // [stimulus] Enable playback of tones (Carrier Wave no data)
    bit  [        1:0] tone_select = 2'b00;     // [stimulus] Which tone are we selecting for playback
    bit                tone_load = 1'b0;        // [stimulus] Clock wide pulse indicating valid pre-arm value is valid.
    // AXI-Stream In-Phase Symbol               //-------------------------------------------------
    bit                axis_sym_i_ena;          // Enabled transmission of I Symbols
    bit                axis_sym_i_sop;          // AXI Stream start of packet
    bit                axis_sym_i_valid;        // AXI-Stream initiatior has valid data
    bit                axis_sym_i_data;         // AXI-Stream initiator data.
    wire               axis_sym_i_ready;        // AXI-Stream target is ready to accept data
    // AXI-Stream Quadrature Code               //-------------------------------------------------
    bit                axis_sym_q_ena;          // Enabled transmission of Q Symbols
    bit                axis_sym_q_sop;          // AXI Stream start of packet
    bit                axis_sym_q_strobe;       //
    bit                axis_sym_q_valid;        // AXI-Stream initiatior has valid data
    bit                axis_sym_q_data;         // AXI-Stream initiator data.
    wire               axis_sym_q_ready;        // AXI-Stream target is ready to accept data
    // AXI-Stream SerDes Waveform Data          //-------------------------------------------------
    bit                axis_fc_clk;             // AXI Stream Core clock
    bit                axis_fc_rst;             // AXI-Stream Reset (Active-High)
    bit                axis_fc_ready;           // AXI-Stream target is ready to accept data
    wire               axis_fc_sop;             // AXI Stream start of packet
    wire               axis_fc_valid;           // AXI Stream initiatior nas valid data
    wire [J_FCbps-1:0] axis_fc_data;            // AXI Stream initiator data.
    // I Symbol verification stuffs             //-------------------------------------------------
    uint64_t           l1_i_Chip = 64'd0;       // Which chip we are currently working on
    string             l1_i_golden_filename;    // File name of Golden I Symbols.
    int                l1_i_golden_filehandle;  // File handle for opened Golden I Symbols file.
    string             l1_i_prn_str;            //
    reg   [ 1022:0   ] l1_i_out = 1023'd0;      //
    uint64_t           l1_i_row = 64'd0;        //
    uint64_t           l1_i_col = 64'd0;        //
    string             l1_i_line;               //
    int                l1_i_return_code;        //
    // Q Symbol verification stuffs             //-------------------------------------------------
    uint64_t           l1_q_Chip = 64'd0;       // Which chip we are currently working on
    string             l1_q_golden_filename;    // File name of Golden I Symbols.
    int                l1_q_golden_filehandle;  // File handle for opened Golden I Symbols file.
    string             l1_q_prn_str;            //
    reg   [ 1022:0   ] l1_q_out = 1023'd0;      //
    uint64_t           l1_q_row = 64'd0;        //
    uint64_t           l1_q_col = 64'd0;        //
    string             l1_q_line;               //
    int                l1_q_return_code;        //


    //---------------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //---------------------------------------------------------------------------------------------
    assign first_chip = ~first_chip_r & arm & axis_sym_i_ready;

    //---------------------------------------------------------------------------------------------
    // Synchronous Logic
    //---------------------------------------------------------------------------------------------
    // chip Alignment
    always_ff @(posedge axis_clk, posedge axis_rst)
        if      (axis_rst) first_chip_r <= 1'b0;
        else if (first_chip) first_chip_r <= 1'b1;

    //---------------------------------------------------------------------------------------------
    // Module Instances
    //---------------------------------------------------------------------------------------------
    non_commensurate_sample_mapper
    #(  //---------------------------------------//------------------------------------------------
        // Parameters                            // Descriptions
        //---------------------------------------//------------------------------------------------
        // JESD Facts                            //------------------------------------------------
        .J_E8B10B         ( J_E8B10B          ), // 8B10B Encoding Overnead
        .J_LR             ( J_LR              ), // JESD Line Rate
        .J_M              ( J_M               ), // Number of converters
        .J_S              ( J_S               ), // Samples per clock
        .J_N              ( J_N               ), // Sample Width
        .J_TP             ( J_TP              ), // Tags + Padding
        .J_Np             ( J_Np              ), // Tags + Padding
        .J_L              ( J_L               ), // Number of JESD Lanes
        // GPS Facts                             //------------------------------------------------
        .G_CR             ( G_CR              ), // Cnip Rate
        .G_Wps            ( G_Wps             ), // Carrier Wave Frequency (WPS)
        // Analog/DSP Facts                      //------------------------------------------------
        .A_M              ( A_M               ), // Phase Accumulator width in bits
        .A_A              ( A_A               ), // Amplitude
        .A_FSA            ( A_FSA             ), // Full Scale Amplitude
        .A_PAW            ( A_PAW             ), // Phase Accumulator width in bits
        .A_PAS            ( A_PAS             ), //
        .A_LAW            ( A_LAW             ), // Phase LUT index width in bits
        .A_LAS            ( A_LAS             ), //
        .A_Fbb            ( A_Fbb             ), // Base Band Sample Rate
        .A_PGpAS          ( A_PGpAS           ), // Phase Granularity per accumulator step
        .A_PGpLS          ( A_PGpLS           ), // Phase Granularity per LUT LSb step
        .A_PGpWS          ( A_PGpWS           ), // Phase Granularity per Wave Sample
        .A_SCX            ( A_SCX             ), // Last X Samples for the last part of the current chip
        .A_SCY            ( A_SCY             )) // First Y Samples for the beginning part of the next chip
    u_NonCommensurateSampleMapper
    (   //---------------------------------------//------------------------------------------------
        // AXI-Stream Core                       // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .axis_sym_clk     ( axis_clk          ), // [I][   1] AXI-Stream Core clock
        .axis_sym_rst     ( axis_rst          ), // [I][   1] AXI-Stream Reset (Active-High)
        //---------------------------------------//------------------------------------------------
        // AXI-Stream Control Signals            // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .arm              ( arm               ), // [I][   1] Transmit signal in space.
        .tone_enable      ( tone_enable       ), // [I][   1] Enable playback of tones (Carrier Wave no data)
        .tone_select      ( tone_select       ), // [I][   2] Which tone are we selecting for playback
        .tone_load        ( tone_load         ), // [I][   1] Clock wide pulse indicating valid pre-arm value is valid.
        // AXI-Stream In-Phase Code              //------------------------------------------------
        .axis_sym_i_ena   ( axis_sym_i_ena    ), //
        .axis_sym_i_valid ( axis_sym_i_valid  ), // [I][   1] AXI-Stream initiatior nas valid data
        .axis_sym_i_ready ( axis_sym_i_ready  ), // [O][   1] AXI-Stream target is ready to accept data
        .axis_sym_i_sop   ( axis_sym_i_sop    ), // [I][   1] AXI-Stream Start of Packet Indicator
        .axis_sym_i_data  ( axis_sym_i_data   ), // [I][   1] AXI-Stream initiator data.
        // AXI-Stream Quadrature Code            //------------------------------------------------
        .axis_sym_q_ena   ( axis_sym_q_ena    ), //
        .axis_sym_q_valid ( axis_sym_q_valid  ), // [I][   1] AXI-Stream initiatior has valid data
        .axis_sym_q_ready ( axis_sym_q_ready  ), // [O][   1] AXI-Stream target is ready to accept data
        .axis_sym_q_sop   ( axis_sym_q_sop    ), // [I][   1] AXI-Stream Start of Packet Indicator
        .axis_sym_q_strobe( axis_sym_q_strobe ), // [I][   1]
        .axis_sym_q_data  ( axis_sym_q_data   ), // [I][   1] AXI-Stream initiator data.
        //---------------------------------------//------------------------------------------------
        // AXI-Stream JESD                       // Direction, Size & Descriptions
        //---------------------------------------//------------------------------------------------
        .axis_fc_clk      ( axis_fc_clk       ), // [I][    1] AXI-Stream Core clock
        .axis_fc_rst      ( axis_fc_rst       ), // [I][    1] AXI-Stream Reset (Active-High)
        .axis_fc_ready    ( axis_fc_ready     ), // [I][    1] AXI-Stream target is ready to accept data
        .axis_fc_sop      ( axis_fc_sop       ), // [O][    1] AXI Stream start of packet
        .axis_fc_valid    ( axis_fc_valid     ), // [O][    1] AXI-Stream initiatior nas valid data
        .axis_fc_data     ( axis_fc_data      ));// [O][J_BPC] AXI-Stream initiator data.

    //---------------------------------------------------------------------------------------------
    // Tasks and Functions
    //---------------------------------------------------------------------------------------------

    //---------------------------------------------------------------------------------------------
    // Stimulus
    //---------------------------------------------------------------------------------------------
    initial forever #(AXIM_HP*1ns)  axim_clk = ~axim_clk;
    initial forever #(AXIS_HP*1ns)  axis_clk = ~axis_clk;
    initial forever #(AXIS_FHP*1ns) axis_fc_clk = ~axis_fc_clk;
    initial forever #(AXIS_DHP*1ns) axis_dac_clk = ~axis_dac_clk;

    initial begin : STIMULUS_BLOCK
        // Initialize Signals
        failure = 1'b0;
        verbosity = SILENT;
        // Change how time is displayed
        $timeformat(-9, 3, "ns");
        // Display anything useful
        $display("[info][JESD][8B10B Encoding Overhead           - 10/8 ] %1.2f", u_NonCommensurateSampleMapper.J_E8B10B);
        $display("[info][JESD][Line Rate (Data + 8b10b)          - LR   ] %0d",   u_NonCommensurateSampleMapper.J_LR);
        $display("[info][JESD][Number of Converters              - M    ] %0d",   u_NonCommensurateSampleMapper.J_M);
        $display("[info][JESD][Samples Per Clock                 - S    ] %0d",   u_NonCommensurateSampleMapper.J_S);
        $display("[info][JESD][Sample Width                      - N    ] %0d",   u_NonCommensurateSampleMapper.J_N);
        $display("[info][JESD][Tags + Padding                    - TP   ] %0d",   u_NonCommensurateSampleMapper.J_TP);
        $display("[info][JESD][Sample Width + Padding            - N'   ] %0d",   u_NonCommensurateSampleMapper.J_Np);
        $display("[info][JESD][Number of Lanes                   - L    ] %0d",   u_NonCommensurateSampleMapper.J_L);
        $display("[info][JESD][Frame Clock                       - FC   ] %.1f",  u_NonCommensurateSampleMapper.J_FC);
        $display("[info][JESD][Giga Samples Per Second           - GSps ] %.1f",  u_NonCommensurateSampleMapper.J_SPS / 1000000000.0);
        $display("[info][JESD][Frame Clock Bits Per Second       - FCbps] %0d",   u_NonCommensurateSampleMapper.J_FCbps);
        $display("[info][GPS ][Chip Rate                         - CR   ] %0d",   u_NonCommensurateSampleMapper.G_CR);
        $display("[info][GPS ][P-Code LFSR Width                 - PW   ] %0d",   u_NonCommensurateSampleMapper.G_PW);
        $display("[info][GPS ][C/A-Code LFSR Width               - CW   ] %0d",   u_NonCommensurateSampleMapper.G_CW);
        $display("[info][GPS ][Carrier Wave Frequency            - LR   ] %0d",   u_NonCommensurateSampleMapper.G_Wps);
        $display("[info][GPS ][Waves Per Chip                    - WpC  ] %0d",   u_NonCommensurateSampleMapper.G_WpC);
        $display("[info][GPS ][Samples Per Wave                  - SpW  ] %f",    u_NonCommensurateSampleMapper.G_SpW);
        $display("[info][GPS ][Clocks Per Chip                   - CpC  ] %0d",   u_NonCommensurateSampleMapper.G_CpC);
        $display("[info][FPGA][Amplitude                         - A    ] %0d",   u_NonCommensurateSampleMapper.A_A);
        $display("[info][FPGA][Full Scale Amplitude              - FSA  ] %0d",   u_NonCommensurateSampleMapper.A_FSA);
        $display("[info][FPGA][Base Base Sample Rate             - Fbb  ] %0f",   u_NonCommensurateSampleMapper.A_Fbb);
        $display("[info][FPGA][Phase Per Sample                  - PpS  ] %f",    u_NonCommensurateSampleMapper.A_PpS);
        $display("[info][FPGA][Phase Granularity per Accum step  - PGpAS] %.16f", u_NonCommensurateSampleMapper.A_PGpAS);
        $display("[info][FPGA][Phase Granularity per LUT step    - PGpLS] %.6f",  u_NonCommensurateSampleMapper.A_PGpLS);
        $display("[info][FPGA][Phase Granularity per Wave Sample - PGpWS] %0d",   u_NonCommensurateSampleMapper.A_PGpWS);
        $display("[info][FPGA][Last Chip Cycle Current Samples   - A_SCX] %0d",   u_NonCommensurateSampleMapper.A_SCX);
        $display("[info][FPGA][Last Chip Cycle Next Samples      - A_SCY] %0d",   u_NonCommensurateSampleMapper.A_SCY);
`ifdef TONE_TEST
        //-----------------------------------------------------------------------------------------
        // TONE TEST
        //-----------------------------------------------------------------------------------------
        for (test_case = 0; test_case <  8; test_case = test_case + 1) begin
            $display("[info][TONE_TEST][%d] Clear configuation interface", test_case);
            arm           <= 1'b0;
            tone_enable   <= 1'b0;
            tone_select   <= 3'd0;
            tone_load     <= 1'b0;
            $display("[info][TONE_TEST][%d] Put DUT in reset", test_case);
            axim_rst      <= 1'b1;
            axis_rst      <= 1'b1;
            axis_fc_rst   <= 1'b1;
            #50ns;
            $display("[info][TONE_TEST][%d] Take DUT out of reset", test_case);
            axim_rst      <= 1'b0;
            axis_rst      <= 1'b0;
            axis_fc_rst   <= 1'b0;
            #50ns;
            @(posedge axis_clk);
            // Program Test Case
            tone_enable   <= test_case[2];
            tone_load     <= 1'b1;
            tone_select   <= test_case[1:0];
            @(posedge axis_clk);
            tone_enable   <= test_case[2];
            tone_load     <= 1'b0;
            @(posedge axis_clk);
            arm           <= 1'b1;
            @(posedge axis_clk);
            axis_fc_ready <= 1'b1;
            ->tone_test_start;
            @tone_test_end;
            $display("[info][TONE_TEST][%d] Test is done.", test_case);
            pass_count++;
        end
`endif
`ifdef GPS_TEST
        //-----------------------------------------------------------------------------------------
        // GPS TEST
        //-----------------------------------------------------------------------------------------
        fork
            begin
                $display("[info][GPS_TEST] Clear configuation interface");
                arm            <= 1'b0;
                tone_enable    <= 1'b0;
                tone_select    <= 3'd0;
                tone_load      <= 1'b0;
                repeat (10) @(posedge axis_clk);
                $display("[info][GPS_TEST] Put DUT in reset");
                axim_rst       <= 1'b1;
                axis_rst       <= 1'b1;
                axis_fc_rst    <= 1'b1;
                repeat (10) @(posedge axis_clk);
                $display("[info][GPS_TEST] Take DUT out of reset");
                axim_rst       <= 1'b0;
                axis_rst       <= 1'b0;
                axis_fc_rst    <= 1'b0;
                repeat (10) @(posedge axis_clk);
                axis_sym_i_ena <= 1'b1;
                axis_sym_q_ena <= 1'b1;
                arm            <= 1'b1;
                repeat (10) @(posedge axis_clk);

                @(posedge axis_fc_clk);
                axis_fc_ready  <= 1'b1;
                @(posedge axis_clk);
                ->gps_test_start;
                $display("GPS Test has started.");
            end
            begin : I_SYMBOL_GENERATOR
            @gps_test_start;
                // Read the golden files
                l1_i_prn_str = $sformatf("%02d",`PRN_SIGNAL_NO);
                l1_i_golden_filename  = {"../../../Vectors/LongVectors/L1.prn"};
                l1_i_golden_filename  = {l1_i_golden_filename,  l1_i_prn_str, ".i.out"};
                l1_i_golden_filehandle = $fopen(l1_i_golden_filename, "r");


                axis_sym_i_sop <= 1'b1;
                while (arm === 1'b0 || axis_sym_i_ready === 1'b0 || axis_sym_q_ready === 1'b0) @(posedge axis_clk);
                @(posedge axis_clk);
                axis_sym_i_sop <= 1'b0;
                $display("I_SYMBOL_GENERATOR_STARTING");
                forever begin
                    // Wait until everyone wants to start working...lazy
                    while (1) begin
                        if (arm === 1'b1 && axis_sym_i_ready === 1'b1 && axis_sym_q_ready === 1'b1) begin
                            l1_i_row = $rtoi($floor($itor(l1_i_Chip) / 1023.0));
                            l1_i_col = 64'(l1_i_Chip % 1023);
                            if (l1_i_col == 0) begin
                                l1_i_return_code = $fgets(l1_i_line, l1_i_golden_filehandle);
                                if (l1_i_return_code == 0) begin
                                    $display("I_SYMBOL_GENERATOR_STARTING ERROR: Unable to get next line");
                                    $finish();
                                end
                                l1_i_return_code = $sscanf(l1_i_line, "%01023b", l1_i_out);
                            end

                            axis_sym_i_valid <= 1'b1;
                            axis_sym_i_data  <= l1_i_out[l1_i_col];
                            l1_i_Chip = l1_i_Chip + 1;
                        end
                        @(posedge axis_clk);
                        axis_sym_i_valid <= 1'b0;
                    end
                end
            end : I_SYMBOL_GENERATOR
            begin : Q_SYMBOL_GENERATOR
                // Read the golden files
                l1_q_prn_str = $sformatf("%02d",`PRN_SIGNAL_NO);
                l1_q_golden_filename  = {"../../../Vectors/LongVectors/L1.prn"};
                l1_q_golden_filename  = {l1_q_golden_filename,  l1_q_prn_str, ".q.out"};
                l1_q_golden_filehandle = $fopen(l1_q_golden_filename, "r");
                @gps_test_start;

                axis_sym_q_sop <= 1'b1;
                while (arm === 1'b0 || axis_sym_i_ready === 1'b0 || axis_sym_q_ready === 1'b0) @(posedge axis_clk);
                @(posedge axis_clk);
                axis_sym_q_sop <= 1'b0;
                $display("Q_SYMBOL_GENERATOR_STARTING");
                forever begin
                    while (1) begin
                        if (arm === 1'b1 && axis_sym_i_ready === 1'b1 && axis_sym_q_ready === 1'b1) begin
                            l1_q_row = $rtoi($floor($itor(l1_q_Chip) / 1023.0));
                            l1_q_col = 64'(l1_q_Chip % 1023);
                            if (l1_q_col == 0) begin
                                l1_q_return_code = $fgets(l1_q_line, l1_q_golden_filehandle);
                                if (l1_q_return_code == 0) begin
                                    $display("Q_SYMBOL_GENERATOR ERROR: Unable to get next line");
                                    $finish();
                                end
                                l1_q_return_code = $sscanf(l1_q_line, "%01023b", l1_q_out);
                            end

                            axis_sym_q_valid  <= 1'b1;
                            axis_sym_q_strobe <= 1'b1;
                            axis_sym_q_data   <= l1_q_out[l1_q_col];
                            while (axis_fc_ready !== 1'b1) @(posedge axis_clk);
                            @(posedge axis_clk);
                            axis_sym_q_valid  <= 1'b0;
                            axis_sym_q_strobe <= 1'b0;
                            repeat (9) begin
                                while (axis_sym_q_ready !== 1'b1) @(posedge axis_clk);
                            end
                            l1_q_Chip = l1_q_Chip + 1;
                        end
                        @(posedge axis_clk);
                        axis_sym_q_valid <= 1'b0;
                    end
                end
            end : Q_SYMBOL_GENERATOR
            begin : TIMEOUT_BLOCK
                #5000ms;
                fail_count++;
                $display("[DDS_TB][FAIL] GPS test timed out");
                $finish;
            end : TIMEOUT_BLOCK
        join
`endif
        // Summary
        $display("\n========================================================");
        $display("  RESULTS: %0d passed, %0d failed", pass_count, fail_count);
        $display("========================================================");
        if (fail_count == 0)
            $display("[DDS_TB][PASS] All tests passed");
        else
            $display("[DDS_TB][FAIL] %0d check(s) failed", fail_count);
    end : STIMULUS_BLOCK

`ifdef GPS_TEST
    //---------------------------------------------------------------------------------------------
    // DEBUG HOOKS FOR VISIBILITY
    //---------------------------------------------------------------------------------------------
    uint64_t sample_counter;
    uint32_t file_counter;
    string   file_counter_s;
    int16_t  analog_signal;
    string   analog_signal_ascii_fn;
    integer  analog_signal_fd = 0;
    initial forever begin
        @gps_test_start;
        // ASCII FILE GENERATION
        file_counter_s.itoa(file_counter);
        analog_signal_ascii_fn  = {"log/Signal.rs.int", file_counter_s};
        analog_signal_fd  = $fopen(analog_signal_ascii_fn, "w");
        if (analog_signal_fd == -1) begin
            $display("[error][L1] Unable to open output file '%s'. ID %d", analog_signal_ascii_fn, analog_signal_fd);
            $finish();
        end
        else begin
            $display("[info][L1] '%s' file opened for writing wih ID %d", analog_signal_ascii_fn, analog_signal_fd);
        end

        while (arm !== 1'b1) @(posedge axis_fc_clk);

        while (1) begin
            if (sample_counter >= (64'd327360000)) begin
                sample_counter = 64'd0;
                file_counter = file_counter + 32'd1;
                $fclose(analog_signal_fd);
                // ASCII FILE GENERATION
                file_counter_s.itoa(file_counter);
                analog_signal_ascii_fn  = {"log/Signal.rs.int", file_counter_s};
                analog_signal_fd  = $fopen(analog_signal_ascii_fn, "w");
                if (analog_signal_fd == -1) begin
                    $display("[error][L1] Unable to open output file '%s'. ID %d", analog_signal_ascii_fn, analog_signal_fd);
                    $finish();
                end
                else begin
                    $display("[info][L1] '%s' file opened for writing wih ID %d", analog_signal_ascii_fn, analog_signal_fd);
                end
            end
            while (axis_fc_rst !== 1'b0 || axis_fc_ready !== 1'b1 || axis_fc_valid !== 1'b1) @(posedge axis_fc_clk);
            #0     analog_signal = $signed(axis_fc_data[ 15:  0]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[ 31: 16]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[ 47: 32]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[ 63: 48]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[ 79: 64]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[ 95: 80]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[111: 96]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[127:112]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[143:128]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[159:144]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[175:160]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[191:176]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[207:192]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[223:208]);
            $fdisplay(analog_signal_fd,analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[239:224]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;

            #166ps analog_signal = $signed(axis_fc_data[255:240]);
            $fdisplay(analog_signal_fd, analog_signal);
            sample_counter = sample_counter + 64'd1;
            @(posedge axis_fc_clk);
        end
        $fclose(analog_signal_fd);
        ->gps_test_end;
    end
`endif

`ifdef TONE_TEST
    initial forever begin
        counter = 0;
        @tone_test_start;
        case(test_case)
            PSIN     : analog_signal_fd = $fopen("log/PSIN.log", "w");
            NSIN     : analog_signal_fd = $fopen("log/NSIN.log", "w");
            PCOS     : analog_signal_fd = $fopen("log/PCOS.log", "w");
            NCOS     : analog_signal_fd = $fopen("log/NCOS.log", "w");
            PSIN_PCOS: analog_signal_fd = $fopen("log/PSIN_PCOS.log", "w");
            NSIN_PCOS: analog_signal_fd = $fopen("log/NSIN_PCOS.log", "w");
            PSIN_NCOS: analog_signal_fd = $fopen("log/PSIN_NCOS.log", "w");
            NSIN_NCOS: analog_signal_fd = $fopen("log/NSIN_NCOS.log", "w");
        endcase
        while (counter < `LENGTH) begin
            while (axis_fc_rst !== 1'b0 || axis_fc_ready !== 1'b1 || axis_fc_valid !== 1'b1) @(posedge axis_fc_clk);
            @(posedge axis_fc_clk);
            
            #0 $fdisplay(analog_signal_fd, axis_fc_data[ 15:  0]);
            $fdisplay(analog_signal_fd, axis_fc_data[ 31: 16]);
            $fdisplay(analog_signal_fd, axis_fc_data[ 47: 32]);
            $fdisplay(analog_signal_fd, axis_fc_data[ 63: 48]);
            $fdisplay(analog_signal_fd, axis_fc_data[ 79: 64]);
            $fdisplay(analog_signal_fd, axis_fc_data[ 95: 80]);
            $fdisplay(analog_signal_fd, axis_fc_data[111: 96]);
            $fdisplay(analog_signal_fd, axis_fc_data[127:112]);
            $fdisplay(analog_signal_fd, axis_fc_data[143:128]);
            $fdisplay(analog_signal_fd, axis_fc_data[159:144]);
            $fdisplay(analog_signal_fd, axis_fc_data[175:160]);
            $fdisplay(analog_signal_fd, axis_fc_data[191:176]);
            $fdisplay(analog_signal_fd, axis_fc_data[207:192]);
            $fdisplay(analog_signal_fd, axis_fc_data[223:208]);
            $fdisplay(analog_signal_fd, axis_fc_data[239:224]);
            $fdisplay(analog_signal_fd, axis_fc_data[255:240]);
            counter = counter + 16;

        end
        counter = 0;
        $fclose(analog_signal_fd);
        ->tone_test_end;
    end
`endif

`ifdef DUMP_VCD
    initial begin
        // Dump waveforms
        $display("[info] Dumping waveforms enabled.");
        $dumpfile("non_commensurate_sample_mapper.vcd");
        $dumpvars(0, non_commensurate_sample_mapper_tb);
    end

    //---------------------------------------------------------------------------------------------
    // Interal Nets
    //---------------------------------------------------------------------------------------------

    wire [ 7:0] wave_count_r_0 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[0];
    wire [ 7:0] wave_count_r_1 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[1];
    wire [ 7:0] wave_count_r_2 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[2];
    wire [ 7:0] wave_count_r_3 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[3];
    wire [ 7:0] wave_count_r_4 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[4];
    wire [ 7:0] wave_count_r_5 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[5];
    wire [ 7:0] wave_count_r_6 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[6];
    wire [ 7:0] wave_count_r_7 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[7];
    wire [ 7:0] wave_count_r_8 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[8];
    wire [ 7:0] wave_count_r_9 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[9];
    wire [ 7:0] wave_count_r_10 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[10];
    wire [ 7:0] wave_count_r_11 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[11];
    wire [ 7:0] wave_count_r_12 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[12];
    wire [ 7:0] wave_count_r_13 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[13];
    wire [ 7:0] wave_count_r_14 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[14];
    wire [ 7:0] wave_count_r_15 =u_NonCommensurateSampleMapper.u_WaveMux.wave_count_r[15];

    wire [J_Np-1:0] sample_0  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[ 15:  0];
    wire [J_Np-1:0] sample_1  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[ 31: 16];
    wire [J_Np-1:0] sample_2  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[ 47: 32];
    wire [J_Np-1:0] sample_3  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[ 63: 48];
    wire [J_Np-1:0] sample_4  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[ 79: 64];
    wire [J_Np-1:0] sample_5  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[ 95: 80];
    wire [J_Np-1:0] sample_6  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[111: 96];
    wire [J_Np-1:0] sample_7  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[127:112];
    wire [J_Np-1:0] sample_8  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[143:128];
    wire [J_Np-1:0] sample_9  = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[159:144];
    wire [J_Np-1:0] sample_10 = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[175:160];
    wire [J_Np-1:0] sample_11 = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[191:176];
    wire [J_Np-1:0] sample_12 = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[207:192];
    wire [J_Np-1:0] sample_13 = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[223:208];
    wire [J_Np-1:0] sample_14 = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[239:224];
    wire [J_Np-1:0] sample_15 = u_NonCommensurateSampleMapper.u_WaveMux.axis_fc_data[255:240];

    wire [A_LAW-1:0] sample_index_0  = u_NonCommensurateSampleMapper.axis_fc_phase[0];
    wire [A_LAW-1:0] sample_index_1  = u_NonCommensurateSampleMapper.axis_fc_phase[1];
    wire [A_LAW-1:0] sample_index_2  = u_NonCommensurateSampleMapper.axis_fc_phase[2];
    wire [A_LAW-1:0] sample_index_3  = u_NonCommensurateSampleMapper.axis_fc_phase[3];
    wire [A_LAW-1:0] sample_index_4  = u_NonCommensurateSampleMapper.axis_fc_phase[4];
    wire [A_LAW-1:0] sample_index_5  = u_NonCommensurateSampleMapper.axis_fc_phase[5];
    wire [A_LAW-1:0] sample_index_6  = u_NonCommensurateSampleMapper.axis_fc_phase[6];
    wire [A_LAW-1:0] sample_index_7  = u_NonCommensurateSampleMapper.axis_fc_phase[7];
    wire [A_LAW-1:0] sample_index_8  = u_NonCommensurateSampleMapper.axis_fc_phase[8];
    wire [A_LAW-1:0] sample_index_9  = u_NonCommensurateSampleMapper.axis_fc_phase[9];
    wire [A_LAW-1:0] sample_index_10 = u_NonCommensurateSampleMapper.axis_fc_phase[10];
    wire [A_LAW-1:0] sample_index_11 = u_NonCommensurateSampleMapper.axis_fc_phase[11];
    wire [A_LAW-1:0] sample_index_12 = u_NonCommensurateSampleMapper.axis_fc_phase[12];
    wire [A_LAW-1:0] sample_index_13 = u_NonCommensurateSampleMapper.axis_fc_phase[13];
    wire [A_LAW-1:0] sample_index_14 = u_NonCommensurateSampleMapper.axis_fc_phase[14];
    wire [A_LAW-1:0] sample_index_15 = u_NonCommensurateSampleMapper.axis_fc_phase[15];


    wire [A_PAW-1:0] phase_accumulator_0 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[0];
    wire [A_PAW-1:0] phase_accumulator_1 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[1];
    wire [A_PAW-1:0] phase_accumulator_2 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[2];
    wire [A_PAW-1:0] phase_accumulator_3 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[3];
    wire [A_PAW-1:0] phase_accumulator_4 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[4];
    wire [A_PAW-1:0] phase_accumulator_5 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[5];
    wire [A_PAW-1:0] phase_accumulator_6 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[6];
    wire [A_PAW-1:0] phase_accumulator_7 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[7];
    wire [A_PAW-1:0] phase_accumulator_8 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[8];
    wire [A_PAW-1:0] phase_accumulator_9 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[9];
    wire [A_PAW-1:0] phase_accumulator_10 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[10];
    wire [A_PAW-1:0] phase_accumulator_11 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[11];
    wire [A_PAW-1:0] phase_accumulator_12 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[12];
    wire [A_PAW-1:0] phase_accumulator_13 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[13];
    wire [A_PAW-1:0] phase_accumulator_14 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[14];
    wire [A_PAW-1:0] phase_accumulator_15 = u_NonCommensurateSampleMapper.u_PhaseAccumulator.phase_accumulator[15];

    // wire [5:0] index       = u_NonCommensurateSampleMapper.axis_fc_s_index;
    wire [3:0] curr_symbol = u_NonCommensurateSampleMapper.axis_fc_s_curr;
    wire [3:0] next_symbol = u_NonCommensurateSampleMapper.axis_fc_s_next;
`endif

endmodule : non_commensurate_sample_mapper_tb

