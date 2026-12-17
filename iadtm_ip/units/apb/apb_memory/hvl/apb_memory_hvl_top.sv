//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// Module Name: apb_memory_hvl_top
// Description: HVL top for UVM Dual Top.
//-----------------------------------------------------------------------------
module apb_memory_hvl_top;
    import uvm_pkg::*;
    import apb_hvl_pkg::*;



    initial begin
        uvm_config_db #(virtual apb_interface #(32, 1024, 1))::set(
            null,
            "uvm_test_top",
            "apb_memory_tb.u_APB_intf",
            apb_memory_tb.u_APB_intf
        );

        run_test("APBSlaveMemoryTest");
    end

endmodule : apb_memory_hvl_top
