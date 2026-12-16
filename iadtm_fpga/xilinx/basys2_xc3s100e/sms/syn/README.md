# SMS Basys 2 ISE Project Files

`basys2.prj` and `basys2.xst` are ISE project files for the Digilent Basys 2
(`XC3S250E-4CPG132`, top entity `basys2_top` in `../hdl/basys2_top.sv`); run XST from
`sms/` (`-ifn syn/basys2.prj`). The Basys 2 [`Makefile`](../../Makefile) does not run
them, and the Basys 2 installed is an XC3S100E, which the SMS overfills (`VER-003`).
They moved here from `qmtech_ep4cgx150/sms` on 2026-12-08.

The SMS's board build is the ZedBoard's (`iadtm_fpga/xilinx/zedboard_xc7z020/sms`). Its QMTECH simulation targets are in
`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sms/Makefile` (`make help`).
