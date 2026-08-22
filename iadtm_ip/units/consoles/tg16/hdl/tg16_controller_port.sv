//---------------------------------------------------------------------------------------
// File Name: tg16_controller_port.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Controller Port Module
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_controller_port
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_clk,               // Clock
    input  wire        i_rst_n,              // Asynchronous Reset (Active Low)
    //--------------------------------------//-------------------------------------------
    // Controller Port Signals              //
    //--------------------------------------//-------------------------------------------
    input  wire        i_sel,               // Controller Port Select
    input  wire        i_clr,               // Controller Port Clear
    input  wire [1:0]  i_mode,              // Controller Port Mode
    input  wire [7:0]  i_pad1_buttons,      // Controller Port 1 Buttons
    input  wire [11:0] i_pad1_six_buttons,  // Controller Port 1 Six-Button Extension
    input  wire [7:0]  i_tap1_buttons,      // TAP Controller 1 Buttons
    input  wire [7:0]  i_tap2_buttons,      // TAP Controller 2 Buttons
    input  wire [7:0]  i_tap3_buttons,      // TAP Controller 3 Buttons
    input  wire [7:0]  i_tap4_buttons,      // TAP Controller 4 Buttons 
    input  wire [7:0]  i_tap5_buttons,      // TAP Controller 5 Buttons
    output logic [3:0] o_data_n             // Controller Port Data (Active Low)
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam [1:0] MODE_2BTN = 2'd0;
    localparam [1:0] MODE_6BTN = 2'd1;
    localparam [1:0] MODE_TAP  = 2'd2;

    //-----------------------------------------------------------------------------------
    // Local Signals
    //-----------------------------------------------------------------------------------
    logic       r_sel_q;
    logic [3:0] r_phase;

    //-----------------------------------------------------------------------------------
    // Functions and Tasks
    //-----------------------------------------------------------------------------------
    function automatic [3:0] pack_face_n(input [3:0] buttons);
        begin
            pack_face_n = ~buttons;
        end
    endfunction

    function automatic [3:0] pack_dpad_n(input [3:0] buttons);
        begin
            pack_dpad_n = {~buttons[3], ~buttons[2], ~buttons[1], ~buttons[0]};
        end
    endfunction

    function automatic [3:0] pack_extra_n(input [3:0] buttons);
        begin
            pack_extra_n = ~buttons;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //----------------------------------------------------------------------------------- 
    always_comb begin
        o_data_n = 4'hF;
        case (i_mode)
            MODE_2BTN: begin
                if (r_phase[0])
                    o_data_n = pack_dpad_n(i_pad1_buttons[7:4]);
                else
                    o_data_n = pack_face_n(i_pad1_buttons[3:0]);
            end

            MODE_6BTN: begin
                case (r_phase[1:0])
                    2'd0: o_data_n = pack_face_n(i_pad1_buttons[3:0]);
                    2'd1: o_data_n = pack_dpad_n(i_pad1_buttons[7:4]);
                    2'd2: o_data_n = pack_extra_n(i_pad1_six_buttons[11:8]);
                    default: o_data_n = 4'h0;
                endcase
            end

            MODE_TAP: begin
                case (r_phase)
                    4'd0: o_data_n = pack_face_n(i_tap1_buttons[3:0]);
                    4'd1: o_data_n = pack_dpad_n(i_tap1_buttons[7:4]);
                    4'd2: o_data_n = pack_face_n(i_tap2_buttons[3:0]);
                    4'd3: o_data_n = pack_dpad_n(i_tap2_buttons[7:4]);
                    4'd4: o_data_n = pack_face_n(i_tap3_buttons[3:0]);
                    4'd5: o_data_n = pack_dpad_n(i_tap3_buttons[7:4]);
                    4'd6: o_data_n = pack_face_n(i_tap4_buttons[3:0]);
                    4'd7: o_data_n = pack_dpad_n(i_tap4_buttons[7:4]);
                    4'd8: o_data_n = pack_face_n(i_tap5_buttons[3:0]);
                    4'd9: o_data_n = pack_dpad_n(i_tap5_buttons[7:4]);
                    default: o_data_n = 4'hF;
                endcase
            end

            default: begin
                o_data_n = 4'hF;
            end
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_sel_q <= 1'b1;
            r_phase <= 4'd0;
        end
        else begin
            r_sel_q <= i_sel;
            if (!i_clr)
                r_phase <= 4'd0;
            else if (r_sel_q && !i_sel) begin
                case (i_mode)
                    MODE_2BTN: r_phase <= r_phase[0] ? 4'd0 : 4'd1;
                    MODE_6BTN: r_phase <= (r_phase == 4'd3) ? 4'd0 : (r_phase + 4'd1);
                    MODE_TAP:  r_phase <= (r_phase == 4'd9) ? 4'd0 : (r_phase + 4'd1);
                    default:   r_phase <= 4'd0;
                endcase
            end
        end
    end

endmodule : tg16_controller_port
`default_nettype wire
