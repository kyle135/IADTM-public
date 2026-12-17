#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Generate the passive EP4CGX150 J4/J5 module carrier schematic."""
import json
import os

from gen_io_board import (
    CONN,
    HERE,
    PROJECT,
    ROOT_UUID,
    RootSheet,
    SymDef,
    conn_pin_net,
    two_pin,
    write_sym_lib_table,
    write_symbol_lib,
)


def connector(name, pins, columns=2):
    if columns == 1:
        left = [(str(pin), str(pin)) for pin in range(1, pins + 1)]
        right = []
    else:
        left = [(str(pin), str(pin)) for pin in range(1, pins + 1, 2)]
        right = [(str(pin), str(pin)) for pin in range(2, pins + 1, 2)]
    return SymDef(name, "CN", left, right, width=25.4)


def active_header_net(header, pin):
    net = conn_pin_net(header, pin)
    return None if net.endswith("_SPARE") else net


def header_map(header):
    return {str(pin): active_header_net(header, pin) for pin in range(1, 65)}


def sequential_map(header, first_pin, count):
    return {
        str(module_pin): active_header_net(header, first_pin + module_pin - 1)
        for module_pin in range(1, count + 1)
    }


def pmod_map(header, first_pin):
    mapping = {}
    for row in range(6):
        mapping[str(2 * row + 1)] = active_header_net(header, first_pin + 2 * row)
        mapping[str(2 * row + 2)] = active_header_net(header, first_pin + 2 * row + 1)
    return mapping


def isolate_header_pins(mapping, pins):
    for pin in pins:
        mapping[str(pin)] = None


def add_power_stage(root):
    # Core-board VIN is 5 V (its DC jack and USB-C), so a linear regulator is enough: about
    # 300 mA of module load drops 0.5 W, spread by the SOT-223 tab into the +3V3 plane. AMS1117-3.3
    # is a JLCPCB Basic part; ST LDL1117S33R (LCSC C435835) has the same pinout and pads.
    regulator = SymDef(
        "AMS1117-3.3",
        "U",
        [("3", "VI"), ("1", "GND")],
        [("2", "VO")],
        width=15.24,
    )
    capacitor = two_pin("CAPACITOR", "C")
    testpoint = connector("TESTPOINT", 1, columns=1)

    root.place(
        regulator,
        "U1",
        "AMS1117-3.3",
        (145.0, 235.0),
        footprint="Package_TO_SOT_SMD:SOT-223-3_TabPin2",
        netmap={"1": "GND", "2": "+3V3", "3": "VIN"},
        fields={
            "Manufacturer": "Advanced Monolithic Systems",
            "MPN": "AMS1117-3.3",
            "Datasheet": "https://www.lcsc.com/product-detail/C6186.html",
        },
    )
    root.place(
        capacitor,
        "C1",
        "10uF 50V X7R",
        (105.0, 225.0),
        footprint="Capacitor_SMD:C_1210_3225Metric",
        netmap={"1": "VIN", "2": "GND"},
        fields={
            "Manufacturer": "Samsung Electro-Mechanics",
            "MPN": "CL32B106KBJNNNE",
            "Datasheet": "https://www.lcsc.com/product-detail/C138687.html",
        },
    )
    for reference, y in (("C3", 225.0), ("C4", 245.0)):
        root.place(
            capacitor,
            reference,
            "22uF 25V X5R",
            (225.0, y),
            footprint="Capacitor_SMD:C_1206_3216Metric",
            netmap={"1": "+3V3", "2": "GND"},
            fields={
                "Manufacturer": "Samsung Electro-Mechanics",
                "MPN": "CL31A226KAHNNNE",
                "Datasheet": "https://www.lcsc.com/product-detail/C12891.html",
            },
        )

    for reference, net, x in (("TP1", "VIN", 105.0), ("TP2", "+3V3", 125.0), ("TP3", "GND", 145.0)):
        root.place(
            testpoint,
            reference,
            f"{net} TEST",
            (x, 265.0),
            footprint="TestPoint:TestPoint_Keystone_5005-5009_Compact",
            netmap={"1": net},
            fields={
                "Manufacturer": "Keystone Electronics",
                "MPN": "5005",
                "Datasheet": "https://www.keyelco.com/product-pdf.cfm?p=1314",
            },
        )


def write_project():
    netclasses = [
        {
            "bus_width": 12,
            "clearance": 0.2,
            "diff_pair_gap": 0.25,
            "diff_pair_via_gap": 0.25,
            "diff_pair_width": 0.2,
            "line_style": 0,
            "microvia_diameter": 0.3,
            "microvia_drill": 0.1,
            "name": "Default",
            "pcb_color": "rgba(0, 0, 0, 0.000)",
            "priority": 2147483647,
            "schematic_color": "rgba(0, 0, 0, 0.000)",
            "track_width": 0.25,
            "via_diameter": 0.6,
            "via_drill": 0.3,
            "wire_width": 6,
        }
    ]
    project = {
        "board": {"design_settings": {}, "layer_presets": [], "viewports": []},
        "boards": [],
        "cvpcb": {"equivalence_files": []},
        "erc": {
            "erc_exclusions": [],
            "meta": {"version": 0},
            "rule_severities": {
                "pin_not_connected": "ignore",
                "power_pin_not_driven": "ignore",
                "unconnected_wire_endpoint": "warning",
            },
        },
        "libraries": {"pinned_footprint_libs": [], "pinned_symbol_libs": []},
        "meta": {"filename": f"{PROJECT}.kicad_pro", "version": 3},
        "net_settings": {
            "classes": netclasses,
            "meta": {"version": 4},
            "net_colors": None,
            "netclass_assignments": None,
            "netclass_patterns": [],
        },
        "pcbnew": {"last_paths": {}, "page_layout_descr_file": ""},
        "schematic": {
            "annotate_start_num": 0,
            "drawing": {},
            "legacy_lib_dir": "",
            "meta": {"version": 1},
            "net_format_name": "",
            "ngspice": {},
        },
        "sheets": [[ROOT_UUID, "Root"]],
        "text_variables": {},
    }
    with open(os.path.join(HERE, f"{PROJECT}.kicad_pro"), "w", encoding="utf-8") as handle:
        json.dump(project, handle, indent=2)


def main():
    root = RootSheet()
    hdr64 = connector("HDR_2x32", 64)
    hdr40 = connector("HDR_2x20", 40)
    hdr12 = connector("HDR_2x6", 12)
    hdr5 = connector("HDR_1x5", 5, columns=1)

    # In the back-to-back stack CN1's pin 1 (inner row) can only meet U5's pin 1, and CN2's
    # (outer row) U4's, so CN1 carries J5/CONN B (U5) and CN2 carries J4/CONN A (U4).
    # Pins 3-4 are the core board's own 3V3, kept off the carrier rail; CONN A pin 25 is
    # O_UART_GND, which CN6 gets from carrier GND instead.
    conn_b = header_map("B")
    isolate_header_pins(conn_b, {3, 4})
    root.place(
        hdr64,
        "CN1",
        "CORE_J5_CONN_B",
        (45.0, 100.0),
        footprint="Connector_PinHeader_2.54mm:PinHeader_2x32_P2.54mm_Vertical",
        netmap=conn_b,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "TSW-132-07-G-D",
            "Datasheet": "https://www.samtec.com/products/tsw-132-07-g-d",
        },
    )
    conn_a = header_map("A")
    isolate_header_pins(conn_a, {3, 4, 25})
    root.place(
        hdr64,
        "CN2",
        "CORE_J4_CONN_A",
        (240.0, 100.0),
        footprint="Connector_PinHeader_2.54mm:PinHeader_2x32_P2.54mm_Vertical",
        netmap=conn_a,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "TSW-132-07-G-D",
            "Datasheet": "https://www.samtec.com/products/tsw-132-07-g-d",
        },
    )

    tang = sequential_map("B", 7, 40)
    tang["11"] = "+3V3"
    tang["12"] = "GND"
    root.place(
        hdr40,
        "CN3",
        "TANG_SDRAM_V1.1",
        (105.0, 90.0),
        footprint="Connector_PinHeader_2.54mm:PinHeader_2x20_P2.54mm_Vertical_SMD",
        netmap=tang,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "TSM-120-01-L-DV",
            "Datasheet": "https://www.samtec.com/products/tsm-120-01-l-dv",
        },
    )

    # iCESugar modules number their second row backwards (pin 12 across from pin 1), so pads
    # 10/12 are J1.8 GND / J1.7 3V3; fpga_top.qsf places each signal where its pin lands.
    sdcard = pmod_map("B", 49)
    sdcard.update({"9": "GND", "11": "+3V3", "10": "GND", "12": "+3V3"})
    root.place(
        hdr12,
        "CN4",
        "ICESUGAR_PMOD_SDCARD",
        (105.0, 180.0),
        footprint="Connector_PinSocket_2.54mm:PinSocket_2x06_P2.54mm_Vertical_SMD",
        netmap=sdcard,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "SSM-106-L-DV",
            "Datasheet": "https://www.samtec.com/products/ssm-106-l-dv",
        },
    )

    sf3 = pmod_map("A", 7)
    sf3.update({"9": "GND", "11": "+3V3", "10": "GND", "12": "+3V3"})
    root.place(
        hdr12,
        "CN5",
        "DIGILENT_PMOD_SF3",
        (180.0, 55.0),
        footprint="Connector_PinSocket_2.54mm:PinSocket_2x06_P2.54mm_Vertical_SMD",
        netmap=sf3,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "SSM-106-L-DV",
            "Datasheet": "https://www.samtec.com/products/ssm-106-l-dv",
        },
    )

    uart = {
        "1": None,
        "2": active_header_net("A", 21),
        "3": active_header_net("A", 23),
        "4": "GND",
        "5": None,
    }
    root.place(
        hdr5,
        "CN6",
        "CP2102_USB_UART",
        (180.0, 105.0),
        footprint="Connector_PinSocket_2.54mm:PinSocket_1x05_P2.54mm_Vertical_SMD_Pin1Left",
        netmap=uart,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "SSM-105-L-SV",
            "Datasheet": "https://www.samtec.com/products/ssm-105-l-sv",
        },
    )

    vga_j2 = pmod_map("A", 29)
    vga_j2.update({"9": "GND", "11": "+3V3", "10": "GND", "12": "+3V3"})
    vga_j3 = pmod_map("A", 41)
    vga_j3.update({"9": "GND", "11": "+3V3", "10": "GND", "12": "+3V3"})
    root.place(
        hdr12,
        "CN7",
        "ICESUGAR_PMOD_VGA_J2",
        (180.0, 165.0),
        footprint="Connector_PinSocket_2.54mm:PinSocket_2x06_P2.54mm_Vertical_SMD",
        netmap=vga_j2,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "SSM-106-L-DV",
            "Datasheet": "https://www.samtec.com/products/ssm-106-l-dv",
        },
    )
    root.place(
        hdr12,
        "CN8",
        "ICESUGAR_PMOD_VGA_J3",
        (240.0, 165.0),
        footprint="Connector_PinSocket_2.54mm:PinSocket_2x06_P2.54mm_Vertical_SMD",
        netmap=vga_j3,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "SSM-106-L-DV",
            "Datasheet": "https://www.samtec.com/products/ssm-106-l-dv",
        },
    )

    add_power_stage(root)

    root.text("EP4CGX150 PASSIVE MODULE CARRIER", (25.0, 18.0), size=3.5)
    root.text("CN1/CN2 mate core J4/J5 underneath; CN3-CN8 host the current module set.", (25.0, 25.0), size=2.0)
    root.text("CN6 pins 1 and 5 are intentionally open: CP2102 3V3/+5V are USB-powered outputs.", (25.0, 31.0), size=2.0)
    root.text("U1 generates carrier +3V3 from VIN; core J4/J5 3V3 pins are intentionally isolated.", (25.0, 37.0), size=2.0)
    root.render("EP4CGX150 Passive Module Carrier")
    write_project()
    write_symbol_lib()
    write_sym_lib_table()
    print("generated passive carrier schematic: CN1-CN8")


if __name__ == "__main__":
    main()
