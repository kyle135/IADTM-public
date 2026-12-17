//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        touch_panel.v
//  Description:
//      Calibration constants for a 4-wire resistive touch panel read through a
//      12-bit ADC (0-4095), included inside a module that scales raw readings to
//      screen coordinates. Not included by any design at present.
//
//      TP_<corner>_X/Y  the raw ADC reading at each corner of the visible area.
//                       Map a reading r to a pixel with
//                       x = (r_x - TP_TL_X) * width  / (TP_TR_X - TP_TL_X), and
//                       y = (r_y - TP_TL_Y) * height / (TP_BL_Y - TP_TL_Y).
//      TP_X_PLATE_OHMS  resistance across the X plate, for pressure estimates.
//      TP_Y_PLATE_OHMS  resistance across the Y plate.
//---------------------------------------------------------------------------------------
localparam integer TP_TL_X         =  150;   // top-left corner
localparam integer TP_TL_Y         =  300;
localparam integer TP_TR_X         = 3950;   // top-right corner
localparam integer TP_TR_Y         =  300;
localparam integer TP_BL_X         =  150;   // bottom-left corner
localparam integer TP_BL_Y         = 3800;
localparam integer TP_BR_X         = 3950;   // bottom-right corner
localparam integer TP_BR_Y         = 3800;
localparam integer TP_X_PLATE_OHMS =  900;
localparam integer TP_Y_PLATE_OHMS =  245;
