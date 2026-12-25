//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        usbh_hid_host.sv
//  Module:      usbh_hid_host
//  Description:
//      One USB 1.1 host port for a single directly attached HID device (keyboard,
//      mouse, game pad), full or low speed, built from usbh_phy and usbh_xact. No
//      hub, no PRE packets, no processor: enumeration is a fixed sequence in hardware.
//
//      1. Detached: wait for a device's pull-up (D+ high: full speed, D- high: low
//         speed) to hold for CONNECT_MS.
//      2. Bus reset: SE0 for RESET_MS, then RECOVER_MS of SOFs (keep-alives at low
//         speed) before the first request.
//      3. Enumeration, all on endpoint 0:
//           GET_DESCRIPTOR(device, 64 bytes) at address 0, ending after the first data
//              packet -> bMaxPacketSize0; then a second bus reset, as Windows and Linux
//              do (the izdtech AD-T408 gave another product ID to the old 8-byte start)
//           SET_ADDRESS(1), then two idle frames
//           GET_DESCRIPTOR(device, 18), as a PC does: only iProduct is kept
//           GET_DESCRIPTOR(device qualifier, 10), as a PC does (a STALL is expected)
//           GET_DESCRIPTOR(configuration, 9) -> wTotalLength, as a PC does
//           GET_DESCRIPTOR(configuration, wTotalLength up to 255) -> bConfigurationValue, the
//              first HID interface (class 3) or XInput interface (vendor class FF,
//              subclass 5D, protocol 01: an Xbox 360 style pad) and its first interrupt
//              IN endpoint
//           GET_DESCRIPTOR(string 0, then string iProduct), only if iProduct is not 0,
//              as a PC does: some pads (the izdtech AD-T408) start as a plain HID pad
//              and switch to XInput only once they have seen this. STALLs accepted.
//           SET_CONFIGURATION
//           SET_PROTOCOL(boot), only for a boot-subclass interface; a STALL is accepted
//           HID only: SET_IDLE(0) and GET_DESCRIPTOR(HID report, up to 255 bytes), as a
//              PC does: some pads send only their at-rest report until the host has
//              read the report descriptor. STALLs are accepted; the bytes are not used.
//           XInput only: the vendor request C1 01 0100 0000 0014 (read 20 bytes) that
//              Windows and Linux send and some third-party pads wait for before they
//              report; a STALL is accepted
//      4. Polling: an IN to the HID endpoint every min(bInterval, POLL_MAX_MS) frames,
//         DATA0/DATA1 toggling from DATA0. Each new report's first eight bytes appear
//         on o_report with o_report_valid. A repeated toggle (our ACK was lost) is
//         dropped; NAK means nothing new.
//
//      One transaction per 1 ms frame, right after the SOF (or keep-alive), so nothing
//      can run into the next frame's SOF. MAX_RETRY failures in a row (time-outs, bad
//      packets, unexpected STALLs) send the port back to step 1; so does SE0 lasting
//      DISC_CYCLES while the host is not driving (the device was unplugged).
//
//  Date:        2026-12-08
//---------------------------------------------------------------------------------------
`default_nettype none
module usbh_hid_host
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int         MS_CYCLES   = 48_000, // Clocks per 1 ms frame (48 MHz)
    parameter int         CONNECT_MS  = 100,    // Pull-up must hold this long
    parameter int         RESET_MS    = 20,     // Bus reset length
    parameter int         RECOVER_MS  = 20,     // SOFs before the first request
    parameter int         POLL_MAX_MS = 8,      // Longest interval between polls
    parameter int         DISC_CYCLES = 480,    // SE0 this long (10 us) = unplugged
    parameter int         MAX_RETRY   = 8       // Failures in a row before starting over
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // 48 MHz
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Line (pads)                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_dp,                 // D+ pad
    input  wire           i_dn,                 // D- pad
    output wire           o_dp,                 // D+ value while o_oe
    output wire           o_dn,                 // D- value while o_oe
    output wire           o_oe,                 // Drive the pair
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_connected,          // A device is attached
    output wire           o_low_speed,          // It is a low-speed device
    output wire           o_configured,         // Enumeration finished
    output wire           o_hid_found,          // A HID interface was found
    output wire  [7:0]    o_hid_subclass,       // Its bInterfaceSubClass (1 = boot)
    output wire  [7:0]    o_hid_protocol,       // Its bInterfaceProtocol (1 kbd, 2 mouse)
    output wire  [7:0]    o_err_count,          // Failed transactions (saturates)
    output wire  [7:0]    o_state,              // {host state, step} for debugging
    //------------------------------------------//---------------------------------------
    // Reports                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [63:0]   o_report,             // Last report, byte 0 in [7:0]
    output logic [6:0]    o_report_len,         // Its length in bytes
    output logic          o_report_valid        // Pulse: a new report arrived
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Host states
    localparam logic [1:0] H_DETACHED = 2'd0;
    localparam logic [1:0] H_RESET    = 2'd1;
    localparam logic [1:0] H_RECOVER  = 2'd2;
    localparam logic [1:0] H_RUN      = 2'd3;
    // Frame states
    localparam logic [2:0] F_WAIT     = 3'd0;   // Waiting for the 1 ms tick
    localparam logic [2:0] F_SOF      = 3'd1;   // SOF or keep-alive going out
    localparam logic [2:0] F_GAP      = 3'd2;   // Gap after the SOF
    localparam logic [2:0] F_XACT     = 3'd3;   // This frame's transaction
    localparam logic [2:0] F_PARSE    = 3'd4;   // Reading the IN payload
    // Steps
    localparam logic [3:0] S_GETDEV   = 4'd0;
    localparam logic [3:0] S_SETADDR  = 4'd1;
    localparam logic [3:0] S_ADDRWAIT = 4'd2;
    localparam logic [3:0] S_GETCFG   = 4'd3;
    localparam logic [3:0] S_SETCFG   = 4'd4;
    localparam logic [3:0] S_SETPROTO = 4'd5;
    localparam logic [3:0] S_POLL     = 4'd6;
    localparam logic [3:0] S_NOHID    = 4'd7;   // Configured, but nothing to poll
    localparam logic [3:0] S_XINIT    = 4'd8;   // XInput start request
    localparam logic [3:0] S_GETDEV2  = 4'd9;   // The whole device descriptor
    localparam logic [3:0] S_SETIDLE  = 4'd10;  // SET_IDLE(0)
    localparam logic [3:0] S_GETRPT   = 4'd11;  // The HID report descriptor
    localparam logic [3:0] S_GETSTR0  = 4'd12;  // String 0 (languages)
    localparam logic [3:0] S_GETSTRP  = 4'd13;  // The product string
    localparam logic [3:0] S_GETQUAL  = 4'd14;  // The device qualifier (a STALL expected)
    localparam logic [3:0] S_GETCFG9  = 4'd15;  // The configuration's first 9 bytes
    // Control-transfer stages
    localparam logic [1:0] C_SETUP    = 2'd0;
    localparam logic [1:0] C_DATAIN   = 2'd1;
    localparam logic [1:0] C_STATOUT  = 2'd2;   // Status stage after IN data
    localparam logic [1:0] C_STATIN   = 2'd3;   // Status stage of a no-data request
    // Transaction kinds and results (usbh_xact)
    localparam logic [1:0] K_SETUP    = 2'd0;
    localparam logic [1:0] K_OUT      = 2'd1;
    localparam logic [1:0] K_IN       = 2'd2;
    localparam logic [1:0] K_SOF      = 2'd3;
    localparam logic [2:0] RES_ACK    = 3'd0;
    localparam logic [2:0] RES_NAK    = 3'd1;
    localparam logic [2:0] RES_STALL  = 3'd2;
    localparam logic [2:0] RES_DATA0  = 3'd3;
    localparam logic [2:0] RES_DATA1  = 3'd4;
    // Device address given in SET_ADDRESS
    localparam logic [6:0] DEV_ADDR   = 7'd1;

    //-----------------------------------------------------------------------------------
    // PHY and transaction engine
    //-----------------------------------------------------------------------------------
    logic                 r_ls;                 // Attached device is low speed
    logic [1:0]           r_hstate;             // Host state
    wire  [1:0]           w_line;               // Synchronised {D+, D-}
    wire                  w_tx_start, w_tx_mode, w_tx_done, w_tx_busy;
    wire  [3:0]           w_tx_len, w_tx_idx;
    wire  [7:0]           w_tx_byte;
    wire                  w_rx_active, w_rx_valid, w_rx_eop, w_rx_err;
    wire  [7:0]           w_rx_byte;
    logic                 r_x_start;            // Start a transaction
    logic [1:0]           c_x_kind;             // Its kind
    logic [6:0]           c_x_addr;             // Its address
    logic [3:0]           c_x_endp;             // Its endpoint
    logic                 c_x_data1;            // OUT data PID
    logic [3:0]           c_x_len;              // SETUP/OUT payload length
    logic [63:0]          c_x_data;             // SETUP/OUT payload
    wire                  w_x_busy;             // Transaction in progress
    wire                  w_x_done;             // Transaction finished
    wire  [2:0]           w_x_res;              // Its result
    wire  [6:0]           w_in_len;             // IN payload length
    logic [6:0]           r_pidx;               // Payload byte being parsed (0-64)
    wire  [7:0]           w_in_byte;            // Payload byte at r_pidx
    logic [10:0]          r_frame;              // SOF frame number

    usbh_phy u_phy
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1] 48 MHz
        .i_rst_n            ( i_rst_n           ), // [I][1] Reset
        .i_ls               ( r_ls              ), // [I][1] Low speed
        .i_dp               ( i_dp              ), // [I][1] D+ pad
        .i_dn               ( i_dn              ), // [I][1] D- pad
        .o_dp               ( o_dp              ), // [O][1] D+ value
        .o_dn               ( o_dn              ), // [O][1] D- value
        .o_oe               ( o_oe              ), // [O][1] Drive the pair
        .o_line             ( w_line            ), // [O][2] Synchronised {D+, D-}
        .i_tx_start         ( w_tx_start        ), // [I][1] Start a packet
        .i_tx_mode          ( w_tx_mode         ), // [I][1] Bare EOP
        .i_tx_len           ( w_tx_len          ), // [I][4] Packet bytes
        .o_tx_idx           ( w_tx_idx          ), // [O][4] Byte wanted
        .i_tx_byte          ( w_tx_byte         ), // [I][8] Byte at o_tx_idx
        .o_tx_busy          ( w_tx_busy         ), // [O][1] Sending
        .o_tx_done          ( w_tx_done         ), // [O][1] Sent
        .i_bus_reset        ( r_hstate == H_RESET ), // [I][1] Hold SE0
        .o_rx_active        ( w_rx_active       ), // [O][1] Receiving
        .o_rx_byte          ( w_rx_byte         ), // [O][8] Received byte
        .o_rx_valid         ( w_rx_valid        ), // [O][1] Byte strobe
        .o_rx_eop           ( w_rx_eop          ), // [O][1] End of packet
        .o_rx_err           ( w_rx_err          )); // [O][1] Malformed packet

    usbh_xact u_xact
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]  48 MHz
        .i_rst_n            ( i_rst_n           ), // [I][1]  Reset
        .i_ls               ( r_ls              ), // [I][1]  Low speed
        .i_start            ( r_x_start         ), // [I][1]  Start
        .i_kind             ( c_x_kind          ), // [I][2]  Kind
        .i_addr             ( c_x_addr          ), // [I][7]  Address
        .i_endp             ( c_x_endp          ), // [I][4]  Endpoint
        .i_frame            ( r_frame           ), // [I][11] Frame number
        .i_data1            ( c_x_data1         ), // [I][1]  OUT data PID
        .i_out_len          ( c_x_len           ), // [I][4]  OUT payload length
        .i_out_data         ( c_x_data          ), // [I][64] OUT payload
        .o_busy             ( w_x_busy          ), // [O][1]  Busy
        .o_done             ( w_x_done          ), // [O][1]  Done
        .o_result           ( w_x_res           ), // [O][3]  Result
        .o_in_len           ( w_in_len          ), // [O][7]  IN payload length
        .i_in_idx           ( r_pidx[5:0]       ), // [I][6]  IN byte index
        .o_in_byte          ( w_in_byte         ), // [O][8]  IN byte
        .o_tx_start         ( w_tx_start        ), // [O][1]  PHY start
        .o_tx_mode          ( w_tx_mode         ), // [O][1]  PHY bare EOP
        .o_tx_len           ( w_tx_len          ), // [O][4]  PHY packet bytes
        .i_tx_idx           ( w_tx_idx          ), // [I][4]  PHY byte wanted
        .o_tx_byte          ( w_tx_byte         ), // [O][8]  PHY byte
        .i_tx_done          ( w_tx_done         ), // [I][1]  PHY sent
        .i_rx_active        ( w_rx_active       ), // [I][1]  PHY receiving
        .i_rx_byte          ( w_rx_byte         ), // [I][8]  PHY byte
        .i_rx_valid         ( w_rx_valid        ), // [I][1]  PHY byte strobe
        .i_rx_eop           ( w_rx_eop          ), // [I][1]  PHY end of packet
        .i_rx_err           ( w_rx_err          )); // [I][1]  PHY malformed

    //-----------------------------------------------------------------------------------
    // 1 ms tick
    //-----------------------------------------------------------------------------------
    logic [17:0]          r_ms_cnt;             // Clocks within the millisecond
    logic                 r_ms_tick;            // Pulse once a millisecond

    always_ff @(posedge i_clk) begin : MS_TICK
        if (!i_rst_n) begin
            r_ms_cnt  <= 18'd0;
            r_ms_tick <= 1'b0;
        end
        else if (r_ms_cnt == 18'(MS_CYCLES - 1)) begin
            r_ms_cnt  <= 18'd0;
            r_ms_tick <= 1'b1;
        end
        else begin
            r_ms_cnt  <= r_ms_cnt + 18'd1;
            r_ms_tick <= 1'b0;
        end
    end : MS_TICK

    //-----------------------------------------------------------------------------------
    // Protocol state
    //-----------------------------------------------------------------------------------
    logic [2:0]           r_fstate;             // Frame state
    logic [3:0]           r_step;               // Enumeration / polling step
    logic [1:0]           r_cstage;             // Control-transfer stage
    logic [7:0]           r_msn;                // Milliseconds in the current state
    logic [8:0]           r_gap;                // Gap counter after the SOF
    logic [3:0]           r_errs;               // Failures in a row
    logic [7:0]           r_err_total;          // Failures overall (saturates)
    logic [1:0]           r_conn_line;          // Line level being timed for connect
    logic [9:0]           r_se0_cnt;            // SE0 clocks (unplug detection)
    logic                 r_ctog;               // Control data toggle expected
    logic [7:0]           r_rcv;                // Control IN bytes received so far (0-255)
    logic [6:0]           r_pbase;              // Offset of the payload being parsed
    logic [6:0]           r_pn;                 // Payload bytes to parse
    logic                 r_pkind_report;       // Parsing a report (not a descriptor)
    logic [6:0]           r_mps0;               // Endpoint 0 max packet size
    logic [7:0]           r_iprod;              // iProduct (0 = no product string)
    logic [7:0]           r_cfglen;             // wTotalLength, up to 255
    logic                 r_reset2;             // The second bus reset has been done
    logic                 r_rst2_pend;          // ... and starts at the next 1 ms tick
    // Configuration descriptor walk
    logic [7:0]           r_dlen;               // Current descriptor's bLength
    logic [7:0]           r_doff;               // Offset within it
    logic [7:0]           r_dtype;              // Its bDescriptorType
    logic                 r_dstop;              // Malformed: stop walking
    logic [7:0]           r_cfg_value;          // bConfigurationValue
    logic [7:0]           r_t_ifn;              // Interface being read: number
    logic [7:0]           r_t_class;            //   class
    logic [7:0]           r_t_sub;              //   subclass
    logic                 r_in_hid;             // Inside the chosen HID interface
    logic                 r_hid_found;          // A HID interface was found
    logic                 r_t_xin;              // It is an XInput interface
    logic [7:0]           r_ifn;                // Its bInterfaceNumber
    logic [7:0]           r_sub;                // Its subclass
    logic [7:0]           r_proto;              // Its protocol
    logic [7:0]           r_t_epaddr;           // Endpoint being read: address
    logic                 r_t_epok;             //   it is interrupt IN
    logic                 r_ep_found;           // The HID endpoint was found
    logic [3:0]           r_ep;                 // Its number
    logic [7:0]           r_interval;           // Poll interval in frames
    // Polling
    logic                 r_ptog;               // Report data toggle expected
    logic [7:0]           r_poll_cnt;           // Frames since the last poll

    wire  [63:0]          w_setup_getdev  = 64'h0040_0000_0100_0680;
    wire  [63:0]          w_setup_getcfg  = {8'h00, r_cfglen, 48'h0000_0200_0680};
    wire  [63:0]          w_setup_getqual = 64'h000A_0000_0600_0680;
    wire  [63:0]          w_setup_getcfg9 = 64'h0009_0000_0200_0680;
    wire  [63:0]          w_setup_setcfg  = {40'h00_0000_0000, r_cfg_value, 8'h09, 8'h00};
    wire  [63:0]          w_setup_setpro  = {24'h00_0000, r_ifn, 16'h0000, 8'h0B, 8'h21};
    wire  [63:0]          w_setup_xinit   = 64'h0014_0000_0100_01C1;
    wire  [63:0]          w_setup_getdev2 = 64'h0012_0000_0100_0680;
    wire  [63:0]          w_setup_setidle = {24'h00_0000, r_ifn, 16'h0000, 8'h0A, 8'h21};
    wire  [63:0]          w_setup_getrpt  = {24'h00_FF00, r_ifn, 16'h2200, 8'h06, 8'h81};
    wire  [63:0]          w_setup_getstr0 = 64'h00FF_0000_0300_0680;
    wire  [63:0]          w_setup_getstrp = {16'h00FF, 16'h0409, 8'h03, r_iprod, 8'h06, 8'h80};
    logic [63:0]          c_setup;              // Setup packet for the current step
    logic [6:0]           c_ctl_addr;           // Address for the current step
    wire  [15:0]          w_wlength = c_setup[63:48];
    wire                  w_is_ctl  = (r_step == S_GETDEV) || (r_step == S_SETADDR) ||
                                      (r_step == S_GETCFG) || (r_step == S_SETCFG) ||
                                      (r_step == S_SETPROTO) || (r_step == S_XINIT) ||
                                      (r_step == S_GETDEV2) || (r_step == S_SETIDLE) ||
                                      (r_step == S_GETRPT) || (r_step == S_GETSTR0) ||
                                      (r_step == S_GETSTRP) || (r_step == S_GETQUAL) ||
                                      (r_step == S_GETCFG9);
    wire                  w_optional = (r_step == S_SETPROTO) || (r_step == S_XINIT) ||
                                       (r_step == S_SETIDLE) || (r_step == S_GETRPT) ||
                                       (r_step == S_GETSTR0) || (r_step == S_GETSTRP) ||
                                       (r_step == S_GETQUAL);
    wire                  w_res_data = (w_x_res == RES_DATA0) || (w_x_res == RES_DATA1);
    wire                  w_res_tog  = (w_x_res == RES_DATA1);

    always_comb begin : SETUP_SELECT
        case (r_step)
            S_GETDEV:  begin c_setup = w_setup_getdev; c_ctl_addr = 7'd0;     end
            S_SETADDR: begin c_setup = {32'h0000_0000, 8'h00, 1'b0, DEV_ADDR, 8'h05, 8'h00};
                             c_ctl_addr = 7'd0;                               end
            S_GETCFG:  begin c_setup = w_setup_getcfg; c_ctl_addr = DEV_ADDR; end
            S_SETCFG:  begin c_setup = w_setup_setcfg; c_ctl_addr = DEV_ADDR; end
            S_XINIT:   begin c_setup = w_setup_xinit;  c_ctl_addr = DEV_ADDR; end
            S_GETDEV2: begin c_setup = w_setup_getdev2; c_ctl_addr = DEV_ADDR; end
            S_SETIDLE: begin c_setup = w_setup_setidle; c_ctl_addr = DEV_ADDR; end
            S_GETRPT:  begin c_setup = w_setup_getrpt;  c_ctl_addr = DEV_ADDR; end
            S_GETSTR0: begin c_setup = w_setup_getstr0; c_ctl_addr = DEV_ADDR; end
            S_GETSTRP: begin c_setup = w_setup_getstrp; c_ctl_addr = DEV_ADDR; end
            S_GETQUAL: begin c_setup = w_setup_getqual; c_ctl_addr = DEV_ADDR; end
            S_GETCFG9: begin c_setup = w_setup_getcfg9; c_ctl_addr = DEV_ADDR; end
            default:   begin c_setup = w_setup_setpro; c_ctl_addr = DEV_ADDR; end
        endcase
    end : SETUP_SELECT

    // The transaction for this frame, from the step and stage.
    always_comb begin : XACT_SELECT
        c_x_kind  = K_SOF;
        c_x_addr  = c_ctl_addr;
        c_x_endp  = 4'd0;
        c_x_data1 = 1'b0;
        c_x_len   = 4'd0;
        c_x_data  = c_setup;
        if (r_fstate == F_XACT || r_fstate == F_GAP) begin
            if (r_step == S_POLL) begin
                c_x_kind = K_IN;
                c_x_addr = DEV_ADDR;
                c_x_endp = r_ep;
            end
            else begin
                case (r_cstage)
                    C_SETUP:   begin c_x_kind = K_SETUP; c_x_len = 4'd8; end
                    C_DATAIN:  c_x_kind = K_IN;
                    C_STATOUT: begin c_x_kind = K_OUT; c_x_data1 = 1'b1; end
                    default:   c_x_kind = K_IN;
                endcase
            end
        end
    end : XACT_SELECT

    // Does this frame carry a transaction?
    wire                  w_want_xact = (r_hstate == H_RUN) &&
                                        (w_is_ctl || (r_step == S_POLL &&
                                                      r_poll_cnt + 8'd1 >= r_interval));

    //-----------------------------------------------------------------------------------
    // Main state machine
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : HOST_FSM
        if (!i_rst_n) begin
            r_hstate       <= H_DETACHED;
            r_fstate       <= F_WAIT;
            r_step         <= S_GETDEV;
            r_cstage       <= C_SETUP;
            r_ls           <= 1'b0;
            r_msn          <= 8'd0;
            r_gap          <= 9'd0;
            r_errs         <= 4'd0;
            r_err_total    <= 8'd0;
            r_conn_line    <= 2'b00;
            r_se0_cnt      <= 10'd0;
            r_x_start      <= 1'b0;
            r_frame        <= 11'd0;
            r_ctog         <= 1'b1;
            r_rcv          <= 8'd0;
            r_pbase        <= 7'd0;
            r_pn           <= 7'd0;
            r_pidx         <= 7'd0;
            r_pkind_report <= 1'b0;
            r_mps0         <= 7'd8;
            r_iprod        <= 8'd0;
            r_cfglen       <= 8'd64;
            r_reset2       <= 1'b0;
            r_rst2_pend    <= 1'b0;
            r_dlen         <= 8'd0;
            r_doff         <= 8'd0;
            r_dtype        <= 8'd0;
            r_dstop        <= 1'b0;
            r_cfg_value    <= 8'd1;
            r_t_ifn        <= 8'd0;
            r_t_class      <= 8'd0;
            r_t_sub        <= 8'd0;
            r_in_hid       <= 1'b0;
            r_hid_found    <= 1'b0;
            r_t_xin        <= 1'b0;
            r_ifn          <= 8'd0;
            r_sub          <= 8'd0;
            r_proto        <= 8'd0;
            r_t_epaddr     <= 8'd0;
            r_t_epok       <= 1'b0;
            r_ep_found     <= 1'b0;
            r_ep           <= 4'd1;
            r_interval     <= 8'd1;
            r_ptog         <= 1'b0;
            r_poll_cnt     <= 8'd0;
            o_report       <= 64'd0;
            o_report_len   <= 7'd0;
            o_report_valid <= 1'b0;
        end
        else begin
            r_x_start      <= 1'b0;
            o_report_valid <= 1'b0;
            if (r_ms_tick && r_msn != 8'hFF) r_msn <= r_msn + 8'd1;

            //---------------------------------------------------------------------------
            // Unplug: SE0 for DISC_CYCLES while neither side is sending
            //---------------------------------------------------------------------------
            if ((r_hstate == H_RECOVER || r_hstate == H_RUN) && w_line == 2'b00 &&
                !o_oe && !w_rx_active) begin
                if (r_se0_cnt == 10'(DISC_CYCLES)) begin
                    r_hstate <= H_DETACHED;
                    r_msn    <= 8'd0;
                end
                else begin
                    r_se0_cnt <= r_se0_cnt + 10'd1;
                end
            end
            else begin
                r_se0_cnt <= 10'd0;
            end

            case (r_hstate)
                //-----------------------------------------------------------------------
                H_DETACHED: begin
                    r_fstate    <= F_WAIT;
                    r_step      <= S_GETDEV;
                    r_cstage    <= C_SETUP;
                    r_errs      <= 4'd0;
                    r_mps0      <= 7'd8;
                    r_iprod     <= 8'd0;
                    r_cfglen    <= 8'd64;
                    r_reset2    <= 1'b0;
                    r_rst2_pend <= 1'b0;
                    r_hid_found <= 1'b0;
                    r_t_xin     <= 1'b0;
                    r_ep_found  <= 1'b0;
                    r_cfg_value <= 8'd1;
                    r_conn_line <= w_line;
                    if (w_line != r_conn_line || w_line == 2'b00 || w_line == 2'b11) begin
                        r_msn <= 8'd0;                          // Not a steady J
                    end
                    else if (r_msn >= 8'(CONNECT_MS)) begin
                        r_ls     <= (w_line == 2'b01);          // D- high: low speed
                        r_hstate <= H_RESET;
                        r_msn    <= 8'd0;
                    end
                end
                //-----------------------------------------------------------------------
                H_RESET: begin
                    if (r_msn >= 8'(RESET_MS)) begin
                        r_hstate <= H_RECOVER;
                        r_msn    <= 8'd0;
                    end
                end
                //-----------------------------------------------------------------------
                default: begin                                  // H_RECOVER, H_RUN
                    case (r_fstate)
                        F_WAIT: begin
                            if (r_rst2_pend) begin      // The second reset, a frame later
                                if (r_ms_tick) begin
                                    r_rst2_pend <= 1'b0;
                                    r_hstate    <= H_RESET;
                                    r_msn       <= 8'd0;
                                end
                            end
                            else if (r_ms_tick && !w_x_busy) begin
                                r_x_start <= 1'b1;              // c_x_kind is SOF here
                                r_fstate  <= F_SOF;
                            end
                        end
                        F_SOF: begin
                            if (w_x_done) begin
                                r_frame <= r_frame + 11'd1;
                                r_gap   <= 9'd0;
                                if (r_hstate == H_RECOVER) begin
                                    r_fstate <= F_WAIT;
                                    if (r_msn >= 8'(RECOVER_MS)) begin
                                        r_hstate <= H_RUN;
                                        r_step   <= r_reset2 ? S_SETADDR : S_GETDEV;
                                        r_cstage <= C_SETUP;
                                    end
                                end
                                else if (r_step == S_ADDRWAIT) begin
                                    r_fstate <= F_WAIT;
                                    if (r_msn >= 8'd2) begin
                                        r_step   <= S_GETDEV2;
                                        r_cstage <= C_SETUP;
                                    end
                                end
                                else if (w_want_xact) begin
                                    r_fstate <= F_GAP;
                                end
                                else begin
                                    r_fstate <= F_WAIT;
                                    if (r_step == S_POLL) r_poll_cnt <= r_poll_cnt + 8'd1;
                                end
                            end
                        end
                        F_GAP: begin                            // Eight bit times
                            if (r_gap == (r_ls ? 9'd256 : 9'd32)) begin
                                r_x_start <= 1'b1;
                                r_fstate  <= F_XACT;
                            end
                            else begin
                                r_gap <= r_gap + 9'd1;
                            end
                        end
                        F_XACT: begin
                            if (w_x_done) begin
                                r_fstate <= F_WAIT;             // Unless parsing below
                                if (r_step == S_POLL) begin
                                    //-------------------------------------------------
                                    // Interrupt IN poll
                                    //-------------------------------------------------
                                    r_poll_cnt <= 8'd0;
                                    if (w_res_data) begin
                                        r_errs <= 4'd0;
                                        if (w_res_tog == r_ptog) begin
                                            r_ptog         <= ~r_ptog;
                                            r_pn           <= w_in_len;
                                            r_pidx         <= 7'd0;
                                            r_pbase        <= 7'd0;
                                            r_pkind_report <= 1'b1;
                                            o_report       <= 64'd0;
                                            o_report_len   <= w_in_len;
                                            r_fstate       <= F_PARSE;
                                        end
                                    end
                                    else if (w_x_res == RES_NAK) begin
                                        r_errs <= 4'd0;
                                    end
                                    else if (r_errs == 4'(MAX_RETRY - 1)) begin
                                        r_hstate <= H_DETACHED;
                                        r_msn    <= 8'd0;
                                    end
                                    else begin
                                        r_errs <= r_errs + 4'd1;
                                    end
                                    if (!w_res_data && w_x_res != RES_NAK &&
                                        r_err_total != 8'hFF)
                                        r_err_total <= r_err_total + 8'd1;
                                end
                                else begin : CTL_RESULT
                                    //-------------------------------------------------
                                    // Control transfer on endpoint 0
                                    //-------------------------------------------------
                                    logic l_fail;               // Count a failure
                                    logic l_ctl_done;           // Request complete
                                    l_fail     = 1'b0;
                                    l_ctl_done = 1'b0;
                                    case (r_cstage)
                                        C_SETUP: begin
                                            if (w_x_res == RES_ACK) begin
                                                r_errs <= 4'd0;
                                                if (w_wlength == 16'd0) begin
                                                    r_cstage <= C_STATIN;
                                                end
                                                else begin
                                                    r_cstage <= C_DATAIN;
                                                    r_ctog   <= 1'b1;
                                                    r_rcv    <= 8'd0;
                                                    r_dlen   <= 8'd0;
                                                    r_doff   <= 8'd0;
                                                    r_dtype  <= 8'd0;
                                                    r_dstop  <= 1'b0;
                                                    r_in_hid <= 1'b0;
                                                end
                                            end
                                            else begin
                                                l_fail = 1'b1;
                                            end
                                        end
                                        C_DATAIN: begin
                                            if (w_res_data) begin
                                                r_errs <= 4'd0;
                                                if (w_res_tog == r_ctog) begin
                                                    r_ctog         <= ~r_ctog;
                                                    r_rcv          <= r_rcv + 8'(w_in_len);
                                                    r_pn           <= w_in_len;
                                                    r_pidx         <= 7'd0;
                                                    r_pbase        <= r_rcv[6:0];
                                                    r_pkind_report <= 1'b0;
                                                    r_fstate       <= F_PARSE;
                                                    if (w_in_len < r_mps0 || r_step == S_GETDEV ||
                                                        16'(r_rcv) + 16'(w_in_len) >= w_wlength)
                                                        r_cstage <= C_STATOUT;
                                                end
                                            end
                                            else if (w_x_res == RES_NAK) begin
                                                r_errs <= 4'd0;
                                            end
                                            else begin
                                                l_fail = 1'b1;
                                            end
                                        end
                                        default: begin          // C_STATOUT, C_STATIN
                                            if (w_x_res == RES_ACK || w_res_data) begin
                                                l_ctl_done = 1'b1;
                                            end
                                            else if (w_x_res == RES_NAK) begin
                                                r_errs <= 4'd0;
                                            end
                                            else if (w_x_res == RES_STALL && w_optional) begin
                                                l_ctl_done = 1'b1;  // Optional request
                                            end
                                            else begin
                                                l_fail = 1'b1;
                                            end
                                        end
                                    endcase
                                    // A STALL in another stage of an optional request is also fine.
                                    if (l_fail && w_x_res == RES_STALL && w_optional) begin
                                        l_fail     = 1'b0;
                                        l_ctl_done = 1'b1;
                                    end
                                    if (l_fail) begin
                                        if (r_err_total != 8'hFF) r_err_total <= r_err_total + 8'd1;
                                        // A STALL on a standard request, or too many
                                        // failures, starts the port over.
                                        if (w_x_res == RES_STALL || r_errs == 4'(MAX_RETRY - 1)) begin
                                            r_hstate <= H_DETACHED;
                                            r_msn    <= 8'd0;
                                        end
                                        else begin
                                            r_errs   <= r_errs + 4'd1;  // Retry in place
                                        end
                                    end
                                    if (l_ctl_done) begin
                                        r_errs   <= 4'd0;
                                        r_cstage <= C_SETUP;
                                        case (r_step)
                                            S_GETDEV: begin     // Then reset again, as a PC does
                                                r_rst2_pend <= 1'b1;
                                                r_reset2    <= 1'b1;
                                                r_step      <= S_SETADDR;
                                            end
                                            S_SETADDR: begin
                                                r_step <= S_ADDRWAIT;
                                                r_msn  <= 8'd0;
                                            end
                                            S_GETDEV2: r_step <= S_GETQUAL;
                                            S_GETQUAL: r_step <= S_GETCFG9;
                                            S_GETCFG9: begin
                                                r_step <= S_GETCFG;
                                                if (r_cfglen < 8'd9) r_cfglen <= 8'd64;
                                            end
                                            S_GETCFG:  r_step <= (r_iprod != 8'd0) ? S_GETSTR0 : S_SETCFG;
                                            S_GETSTR0: r_step <= S_GETSTRP;
                                            S_GETSTRP: r_step <= S_SETCFG;
                                            S_SETCFG: begin
                                                r_ptog     <= 1'b0;
                                                r_poll_cnt <= 8'd0;
                                                if (!r_hid_found || !r_ep_found)
                                                    r_step <= S_NOHID;
                                                else if (r_t_xin)
                                                    r_step <= S_XINIT;
                                                else if (r_sub == 8'd1)
                                                    r_step <= S_SETPROTO;
                                                else
                                                    r_step <= S_SETIDLE;
                                            end
                                            S_SETPROTO: r_step <= S_SETIDLE;
                                            S_SETIDLE:  r_step <= S_GETRPT;
                                            default:   r_step <= S_POLL;   // S_GETRPT, S_XINIT
                                        endcase
                                    end
                                end : CTL_RESULT
                            end
                        end
                        F_PARSE: begin
                            //-------------------------------------------------------------
                            // One payload byte a clock
                            //-------------------------------------------------------------
                            if (r_pidx >= r_pn) begin
                                r_fstate <= F_WAIT;
                                if (r_pkind_report) o_report_valid <= 1'b1;
                            end
                            else begin : PARSE_BYTE
                                logic [7:0] l_b;                // Byte being parsed
                                logic [6:0] l_off;              // Its offset in the transfer
                                logic [7:0] l_len;              // Current descriptor length
                                l_b    = w_in_byte;
                                l_off  = r_pbase + r_pidx;
                                r_pidx <= r_pidx + 7'd1;
                                if (r_pkind_report) begin
                                    if (r_pidx < 7'd8) o_report[8*r_pidx[2:0] +: 8] <= l_b;
                                end
                                else if (r_step == S_GETDEV) begin
                                    if (l_off == 7'd7) begin
                                        if (l_b == 8'd0 || l_b > 8'd64) r_mps0 <= 7'd8;
                                        else                            r_mps0 <= l_b[6:0];
                                    end
                                end
                                else if (r_step == S_GETDEV2) begin
                                    if (l_off == 7'd15) r_iprod <= l_b;
                                end
                                else if (r_step == S_GETCFG9) begin     // wTotalLength
                                    if (l_off == 7'd2) r_cfglen <= l_b;
                                    if (l_off == 7'd3 && l_b != 8'd0) r_cfglen <= 8'hFF;
                                end
                                else if (r_step == S_GETCFG && !r_dstop) begin
                                    l_len = (r_doff == 8'd0) ? l_b : r_dlen;
                                    if (r_doff == 8'd0) begin
                                        r_dlen <= l_b;
                                        if (l_b < 8'd2) r_dstop <= 1'b1;
                                    end
                                    if (r_doff == 8'd1) r_dtype <= l_b;
                                    // Configuration descriptor
                                    if (r_dtype == 8'd2 && r_doff == 8'd5) r_cfg_value <= l_b;
                                    // Interface descriptor
                                    if (r_dtype == 8'd4) begin
                                        if (r_doff == 8'd2) r_t_ifn   <= l_b;
                                        if (r_doff == 8'd5) r_t_class <= l_b;
                                        if (r_doff == 8'd6) r_t_sub   <= l_b;
                                        if (r_doff == 8'd7) begin
                                            if (!r_hid_found &&
                                                (r_t_class == 8'd3 ||
                                                 (r_t_class == 8'hFF && r_t_sub == 8'h5D &&
                                                  l_b == 8'h01))) begin
                                                r_hid_found <= 1'b1;
                                                r_t_xin     <= (r_t_class == 8'hFF);
                                                r_ifn       <= r_t_ifn;
                                                r_sub       <= r_t_sub;
                                                r_proto     <= l_b;
                                                r_in_hid    <= 1'b1;
                                            end
                                            else begin
                                                r_in_hid    <= 1'b0;
                                            end
                                        end
                                    end
                                    // Endpoint descriptor inside the HID interface
                                    if (r_dtype == 8'd5 && r_in_hid && !r_ep_found) begin
                                        if (r_doff == 8'd2) r_t_epaddr <= l_b;
                                        if (r_doff == 8'd3) r_t_epok   <= r_t_epaddr[7] &&
                                                                          (l_b[1:0] == 2'b11);
                                        if (r_doff == 8'd6 && r_t_epok) begin
                                            r_ep_found <= 1'b1;
                                            r_ep       <= r_t_epaddr[3:0];
                                            if (l_b == 8'd0)
                                                r_interval <= 8'd1;
                                            else if (l_b > 8'(POLL_MAX_MS))
                                                r_interval <= 8'(POLL_MAX_MS);
                                            else
                                                r_interval <= l_b;
                                        end
                                    end
                                    // Next offset
                                    if (r_doff + 8'd1 >= l_len) r_doff <= 8'd0;
                                    else                        r_doff <= r_doff + 8'd1;
                                end
                            end : PARSE_BYTE
                        end
                        default: r_fstate <= F_WAIT;
                    endcase
                end
            endcase
        end
    end : HOST_FSM

    //-----------------------------------------------------------------------------------
    // Status
    //-----------------------------------------------------------------------------------
    assign o_connected    = (r_hstate != H_DETACHED);
    assign o_low_speed    = r_ls;
    assign o_configured   = (r_hstate == H_RUN) && (r_step == S_POLL || r_step == S_NOHID);
    assign o_hid_found    = r_hid_found && r_ep_found;
    assign o_hid_subclass = r_sub;
    assign o_hid_protocol = r_proto;
    assign o_err_count    = r_err_total;
    assign o_state        = {2'b00, r_hstate, r_step};

endmodule : usbh_hid_host
`default_nettype wire
