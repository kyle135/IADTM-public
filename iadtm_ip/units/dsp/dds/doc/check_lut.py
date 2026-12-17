#!/usr/bin/python3
# Author: Kyle D. Gilsdorf

import numpy as np
import matplotlib.pyplot as plt

if __name__ == "__main__":
    # LUT filenames
    LUT_files = [
        "ncos.vh",
        "nsin.vh",
        "nsin_ncos.vh",
        "nsin_pcos.vh",
        "pcos.vh",
        "psin.vh",
        "psin_ncos.vh",
        "psin_pcos.vh"
        ]

    # number of hex digits; pre-calculated 2's-complement numbers
    NHEX = 4
    thres_twos = 1 << (4 * NHEX - 1)
    inv_const = 1 << (4 * NHEX)

    # file format regex expression to extract LUT time series
    #re_str = r"assign.*16'h(\w+);"
    re_str = r"(\w+)"

    # loop through LUT files and plot
    for curr_file in LUT_files:
        print(f"processing LUT file: {curr_file}")

        # open file and read out time series
        lut_data_str = np.fromregex(f"../inc/{curr_file}", re_str, dtype=[('Data', 'U4')])

        # format data, and 2's un-complement
        lut_data_raw = [int(x[0], 16) for x in lut_data_str]
        lut_data = [(x - inv_const) if (x >= thres_twos) else x for x in lut_data_raw]

        # print
        plt.plot(lut_data, "-")
        plt.title(curr_file)
        plt.show()
