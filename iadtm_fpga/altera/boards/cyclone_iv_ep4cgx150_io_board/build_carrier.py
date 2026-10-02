#!/usr/bin/env python3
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
    regulator = SymDef(
        "AP63203WU-7",
        "U",
        [("3", "VIN"), ("2", "EN"), ("4", "GND")],
        [("6", "BST"), ("5", "SW"), ("1", "FB")],
        width=17.78,
    )
    capacitor = two_pin("CAPACITOR", "C")
    inductor = two_pin("INDUCTOR", "L")
    testpoint = connector("TESTPOINT", 1, columns=1)

    root.place(
        regulator,
        "U1",
        "AP63203WU-7",
        (145.0, 235.0),
        footprint="Package_TO_SOT_SMD:TSOT-23-6",
        netmap={"1": "+3V3", "2": "VIN", "3": "VIN", "4": "GND", "5": "SW_3V3", "6": "BST_3V3"},
        fields={
            "Manufacturer": "Diodes Incorporated",
            "MPN": "AP63203WU-7",
            "Datasheet": "https://www.diodes.com/assets/Datasheets/AP63200-AP63201-AP63203-AP63205.pdf",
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
            "Manufacturer": "KEMET",
            "MPN": "C1210C106K5RAC7800",
            "Datasheet": "https://content.kemet.com/datasheets/KEM_C1002_X7R_SMD.pdf",
        },
    )
    root.place(
        capacitor,
        "C2",
        "100nF 50V X7R",
        (175.0, 220.0),
        footprint="Capacitor_SMD:C_0603_1608Metric",
        netmap={"1": "BST_3V3", "2": "SW_3V3"},
        fields={
            "Manufacturer": "KEMET",
            "MPN": "C0603C104K5RAC7411",
            "Datasheet": "https://content.kemet.com/datasheets/KEM_C1002_X7R_SMD.pdf",
        },
    )
    root.place(
        inductor,
        "L1",
        "SRP5030TA-3R6M",
        (195.0, 235.0),
        footprint="Inductor_SMD:L_Bourns_SRP5030T",
        netmap={"1": "SW_3V3", "2": "+3V3"},
        fields={
            "Manufacturer": "Bourns",
            "MPN": "SRP5030TA-3R6M",
            "Datasheet": "https://www.bourns.com/docs/product-datasheets/srp5030ta.pdf",
        },
    )
    for reference, y in (("C3", 225.0), ("C4", 245.0)):
        root.place(
            capacitor,
            reference,
            "22uF 10V X7R",
            (225.0, y),
            footprint="Capacitor_SMD:C_1206_3216Metric",
            netmap={"1": "+3V3", "2": "GND"},
            fields={
                "Manufacturer": "KEMET",
                "MPN": "C1206C226K8RAC7800",
                "Datasheet": "https://content.kemet.com/datasheets/KEM_C1002_X7R_SMD.pdf",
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

    conn_a = header_map("A")
    isolate_header_pins(conn_a, {1, 2, 3, 4, 15, 16, 48, 50, 52, 53, 55, 57})
    root.place(
        hdr64,
        "CN1",
        "CORE_J4_CONN_A",
        (45.0, 100.0),
        footprint="Connector_PinHeader_2.54mm:PinHeader_2x32_P2.54mm_Vertical",
        netmap=conn_a,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "TSW-132-07-G-D",
            "Datasheet": "https://www.samtec.com/products/tsw-132-07-g-d",
        },
    )
    conn_b = header_map("B")
    isolate_header_pins(
        conn_b,
        {1, 2, 3, 4, 10, 12, 13, 14, 15, 16, 17, 23, 25, 28, 30, 35, 37, 40, 42, 44, 46, 47, 49},
    )
    root.place(
        hdr64,
        "CN2",
        "CORE_J5_CONN_B",
        (240.0, 100.0),
        footprint="Connector_PinHeader_2.54mm:PinHeader_2x32_P2.54mm_Vertical",
        netmap=conn_b,
        fields={
            "Manufacturer": "Samtec",
            "MPN": "TSW-132-07-G-D",
            "Datasheet": "https://www.samtec.com/products/tsw-132-07-g-d",
        },
    )

    tang = sequential_map("A", 5, 40)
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

    sdcard = pmod_map("A", 47)
    sdcard.update({"9": "GND", "11": "+3V3", "2": "+3V3", "4": "GND"})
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

    sf3 = pmod_map("B", 5)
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
        "2": active_header_net("B", 19),
        "3": active_header_net("B", 21),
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

    vga_j2 = pmod_map("B", 27)
    vga_j2.update({"9": "GND", "11": "+3V3", "2": "+3V3", "4": "GND"})
    vga_j3 = pmod_map("B", 39)
    vga_j3.update({"9": "GND", "11": "+3V3", "2": "+3V3", "4": "GND"})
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
