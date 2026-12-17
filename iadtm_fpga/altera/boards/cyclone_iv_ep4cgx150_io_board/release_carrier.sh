#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
set -euo pipefail

cd "$(dirname "$0")"

project=iadtm_io_board
release_dir=fabrication
gerber_dir="$release_dir/gerbers"
assembly_dir="$release_dir/assembly"
report_dir="$release_dir/reports"
docs_dir="$release_dir/docs"

python3 build_carrier.py
python3 build_carrier_pcb.py

rm -rf "$release_dir"
mkdir -p "$gerber_dir" "$assembly_dir" "$report_dir" "$docs_dir"
cp README.md FABRICATION_SIGNOFF.md "$docs_dir/"

kicad-cli sch erc --exit-code-violations --format report \
    -o "$report_dir/erc.rpt" "$project.kicad_sch"
kicad-cli pcb drc --schematic-parity --exit-code-violations --format report \
    -o "$report_dir/drc.rpt" "$project.kicad_pcb"

kicad-cli sch export bom \
    --fields 'Reference,Value,Footprint,Manufacturer,MPN,Datasheet,${QUANTITY},${DNP}' \
    --labels 'Refs,Value,Footprint,Manufacturer,MPN,Datasheet,Qty,DNP' \
    --group-by 'Value,Footprint,Manufacturer,MPN' \
    -o "$assembly_dir/bom.csv" "$project.kicad_sch"
python3 - "$assembly_dir/bom.csv" <<'PY'
import csv
import sys

with open(sys.argv[1], newline="", encoding="utf-8-sig") as bom_file:
    rows = list(csv.DictReader(bom_file))

required = ("Refs", "Manufacturer", "MPN", "Datasheet")
missing = [row.get("Refs", "<unknown>") for row in rows if any(not row.get(field) for field in required)]
if missing:
    raise SystemExit(f"incomplete BOM procurement metadata: {', '.join(missing)}")
references = [reference.strip() for row in rows for reference in row["Refs"].split(",")]
if len(references) != 15:
    raise SystemExit(f"expected 15 fitted references, found {len(references)}")
PY
kicad-cli sch export pdf -o "$assembly_dir/schematic.pdf" "$project.kicad_sch"

kicad-cli pcb export gerbers \
    --layers 'F.Cu,In1.Cu,In2.Cu,B.Cu,F.Mask,B.Mask,F.Silkscreen,B.Silkscreen,Edge.Cuts' \
    --subtract-soldermask --precision 6 \
    -o "$gerber_dir" "$project.kicad_pcb"
kicad-cli pcb export drill --format excellon --excellon-units mm \
    --excellon-separate-th --generate-map --map-format pdf --generate-report \
    --report-path "$report_dir/drill.rpt" \
    -o "$gerber_dir" "$project.kicad_pcb"
kicad-cli pcb export pos --side both --format csv --units mm \
    -o "$assembly_dir/positions.csv" "$project.kicad_pcb"
kicad-cli pcb export pdf --mode-single --black-and-white --sketch-pads-on-fab-layers \
    --layers 'F.Fab,Edge.Cuts' -o "$assembly_dir/front_assembly.pdf" "$project.kicad_pcb"
kicad-cli pcb export pdf --mode-single --black-and-white --sketch-pads-on-fab-layers --mirror \
    --layers 'B.Fab,Edge.Cuts' -o "$assembly_dir/bottom_assembly.pdf" "$project.kicad_pcb"
kicad-cli pcb export pdf --mode-single --exclude-refdes --exclude-value \
    --layers 'F.Cu,F.Silkscreen,Edge.Cuts' \
    -o "$assembly_dir/top_routing.pdf" "$project.kicad_pcb"
kicad-cli pcb export pdf --mode-single --mirror --exclude-refdes --exclude-value \
    --layers 'B.Cu,B.Silkscreen,Edge.Cuts' \
    -o "$assembly_dir/bottom_routing.pdf" "$project.kicad_pcb"
kicad-cli pcb export pdf --mode-single --exclude-refdes --exclude-value \
    --layers 'F.Cu,B.Cu,F.Silkscreen,Edge.Cuts' \
    -o "$assembly_dir/routing_overview.pdf" "$project.kicad_pcb"
pdftoppm -png -r 240 -singlefile \
    "$assembly_dir/top_routing.pdf" "$assembly_dir/top_routing" >/dev/null 2>&1
pdftoppm -png -r 240 -singlefile \
    "$assembly_dir/bottom_routing.pdf" "$assembly_dir/bottom_routing" >/dev/null 2>&1
pdftoppm -png -r 240 -singlefile \
    "$assembly_dir/routing_overview.pdf" "$assembly_dir/routing_overview" >/dev/null 2>&1
python3 - \
    "$assembly_dir/top_routing.png" \
    "$assembly_dir/bottom_routing.png" \
    "$assembly_dir/routing_overview.png" <<'PY'
import sys
from pathlib import Path

from PIL import Image, ImageChops

for filename in sys.argv[1:]:
    path = Path(filename)
    image = Image.open(path).convert("RGB")
    background = Image.new("RGB", image.size, "white")
    bounds = ImageChops.difference(image, background).getbbox()
    if bounds is None:
        raise SystemExit(f"routing plot is blank: {path}")
    margin = 30
    left, top, right, bottom = bounds
    crop = image.crop(
        (
            max(0, left - margin),
            max(0, top - margin),
            min(image.width, right + margin),
            min(image.height, bottom + margin),
        )
    )
    crop.save(path)
PY
cp "$assembly_dir/top_routing.png" pcb_top_routed.png
cp "$assembly_dir/bottom_routing.png" pcb_bottom_routed.png
cp "$assembly_dir/routing_overview.png" pcb_routing_overview.png
kicad-cli pcb export step --force --subst-models \
    -o "$assembly_dir/carrier.step" "$project.kicad_pcb"

kicad-cli pcb render --quality high --background opaque --side top \
    --width 1600 --height 1200 -o "$assembly_dir/top.png" "$project.kicad_pcb"
kicad-cli pcb render --quality high --background opaque --side bottom \
    --width 1600 --height 1200 -o "$assembly_dir/bottom.png" "$project.kicad_pcb"
kicad-cli pcb render --quality high --background opaque --perspective --rotate "-35,0,35" \
    --width 1600 --height 1200 -o "$assembly_dir/isometric.png" "$project.kicad_pcb"

python3 build_carrier_jlcpcb.py "$project.kicad_pcb" "$assembly_dir" "$release_dir/jlcpcb"
(cd "$gerber_dir" && zip -q ../iadtm_io_board_gerbers.zip ./*)
(cd "$release_dir" && unzip -tq iadtm_io_board_gerbers.zip)
(cd "$release_dir" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)

echo "release written to $release_dir"