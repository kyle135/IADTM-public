# Author: Kyle D. Gilsdorf
import os
import sys
import argparse
import re

import re
from collections import defaultdict

if __name__ == '__main__':
    # Create an ArgumentParser object
    parser = argparse.ArgumentParser(description="Process some command-line arguments.")

    # Add arguments
    parser.add_argument("--target_fpga_path", type=str, help="The relative path to your FPGA target, e.g. DK2_K26_LVDS.")
    args = parser.parse_args()

    pinout_md_location : str = f"{os.getcwd()}/{args.target_fpga_path}/doc/PINOUT.md"
    constraints_xdc_location : str = f"{os.getcwd()}/{args.target_fpga_path}/syn/{args.target_fpga_path}.xdc"

    print(f"[PINOUT] {pinout_md_location}")

    pinout_file_handle = open(pinout_md_location, 'r')
    constraints_file_handle = open(constraints_xdc_location, 'w')

    pinout_line_list = pinout_file_handle.readlines()
    for line in pinout_line_list:
        if "----" in line:
            pass
        elif "| F RTL Name" in line:
            pass
        elif "#" in line:
            constraints_file_handle.write("#--------------------------------------------------------------\n")
            constraints_file_handle.write(f"{line.strip()}\n")
            constraints_file_handle.write("#--------------------------------------------------------------\n")
        elif not line:
            pass
        else:
            line = line.strip('|')
            columns = line.split('|')
            fpga_pin_rtl_name = columns[0].strip()
            fpga_pin_schematic_name = columns[1].strip()
            fpga_pin_location = columns[2].strip()
            fpga_pin_io_standard = columns[3].strip()
            fpga_pin_direction = columns[4].strip()
            if not fpga_pin_location:
                constraints_file_handle.write(f"#set_property PACKAGE_PIN TBD [get_ports \"{fpga_pin_rtl_name}\"]\n")
            else:
                constraints_file_handle.write(f"set_property PACKAGE_PIN {fpga_pin_location} [get_ports \"{fpga_pin_rtl_name}\"]\n")

            if not fpga_pin_io_standard:
                constraints_file_handle.write(f"#set_property IOSTANDARD TBD [get_ports \"{fpga_pin_rtl_name}\"]\n") 
            else:
                constraints_file_handle.write(f"set_property IOSTANDARD {fpga_pin_io_standard} [get_ports \"{fpga_pin_rtl_name}\"]\n") 
