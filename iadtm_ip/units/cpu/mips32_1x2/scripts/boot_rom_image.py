#!/usr/bin/env python3
# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""Write hdl/boot_rom_image_pkg.sv, the boot ROM's contents as constants, from a $readmemh image.

Usage: boot_rom_image.py boot_rom.hex boot_rom_image_pkg.sv [--check]
--check writes nothing and fails if the package does not match the image.
"""
import re
import sys

DEPTH = 16384


def words(path):
    text = re.sub(r"//[^\n]*", "", open(path, encoding="utf-8").read())
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    image, address = {}, 0
    for token in text.split():
        if token.startswith("@"):
            address = int(token[1:], 16)
            continue
        if address >= DEPTH:
            sys.exit(f"{path}: word {address} is past the ROM's {DEPTH} words")
        image[address] = int(token, 16)
        address += 1
    return image


def package(image):
    rows = "".join(
        f"            32'd{address}: boot_rom_word = 32'h{word:08X};\n"
        for address, word in sorted(image.items()) if word)
    return f"""// Author: Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// GENERATED from boot_rom.hex by scripts/boot_rom_image.py (make boot_rom_image). Do not edit.
// boot_rom_ahb reads it when SYNTHESIS is defined, as in the ASIC flow (BUG-095).
`timescale 1ns / 1ps
package boot_rom_image_pkg;

    // Word at a word index; words the image does not give are 0 (NOP).
    function automatic logic [31:0] boot_rom_word(input logic [31:0] index);
        case (index)
{rows}            default: boot_rom_word = 32'h0000_0000;
        endcase
    endfunction

endpackage : boot_rom_image_pkg
"""


def main():
    hex_path, package_path = sys.argv[1:3]
    text = package(words(hex_path))
    if "--check" in sys.argv[3:]:
        if open(package_path, encoding="utf-8").read() != text:
            sys.exit(f"{package_path} does not match {hex_path}: run make boot_rom_image")
        print(f"[BOOT ROM] {package_path} matches {hex_path}")
        return
    with open(package_path, "w", encoding="utf-8") as f:
        f.write(text)


if __name__ == "__main__":
    main()
