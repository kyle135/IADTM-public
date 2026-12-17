# Author: Kyle D. Gilsdorf
"""Report pin groups from a scan.tcl log.

Usage: python3 analyze.py [scan.out]

A pin "follows" a driven pin when it reads 1, 0, 1, 0 in step with it. Pins
joined through the OMDAZZ module's resistor ladder follow each other. "*"
marks pins on the RZRD P1/P3 headers, which carry the OMDAZZ adapter.
"""
import sys

HEADER_PINS = {
    1, 2, 3, 7, 10, 11, 24, 110, 111, 112, 113, 114, 115, 119, 120, 121, 124, 125,
    126, 127, 128, 129, 132, 133, 135, 136, 137, 138, 141, 142, 143, 144,
    84, 85, 86, 87, 88, 89, 90, 91, 98, 99, 100, 101, 103, 104, 105, 106,
}


def main():
    log = sys.argv[1] if len(sys.argv) > 1 else "scan.out"
    rows = [l.split() for l in open("pin_list.txt") if not l.startswith("#")]
    pin = {int(r[0]): int(r[1]) for r in rows}
    width = len(rows)

    def bits(s):
        s = s.strip()
        return [int(s[width - 1 - k]) for k in range(width)]

    def tag(p):
        return f"{p}{'*' if p in HEADER_PINS else ''}"

    base, drv = None, {}
    for line in open(log):
        t = line.split()
        if t and t[0] == "BASE":
            base = bits(t[1])
        elif t and t[0] == "DRV":
            drv[int(t[1])] = [bits(x) for x in t[2:6]]

    print("low with nothing driven:", [pin[k] for k in range(width) if base[k] == 0])
    for i, r in sorted(drv.items(), key=lambda x: pin[x[0]]):
        if not (r[0][i] == 1 and r[1][i] == 0):
            print(f"pin {pin[i]}: did not read back its own drive")
        fol = [k for k in range(width)
               if k != i and [r[j][k] for j in range(4)] == [1, 0, 1, 0]]
        if fol:
            print(f"drive {tag(pin[i]):>4} -> " + ", ".join(tag(pin[k]) for k in fol))
    print("(* = on P1/P3)")


if __name__ == "__main__":
    main()
