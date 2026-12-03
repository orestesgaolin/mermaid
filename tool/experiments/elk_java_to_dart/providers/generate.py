"""Translate arithmetic from the pinned ELK core and common Java providers."""
import argparse
import hashlib
import re
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("upstream", type=Path)
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
root = Path(__file__).resolve().parents[4]
destination = root / "packages/elk/lib/src/engine/provider_geometry.g.dart"
hashes = {
    # ELK 0.12.2, cd287dc28adc79628ebaaee93d4e47b9e54f4622
    "RandomLayoutProvider.java": "888c984f8481b1c19fd803a003837214b02e5f5c4d799137fece23573dfef405",
    "BoxLayoutProvider.java": "3cf58f50e53e02f911f54802c0a5236859599cd4bd86de64d81f226a38df9c99",
    "TTriangle.java": "a2bf1eacdcca44171bed18f2e0c42075b4c8edd3e8b4ef192778a1364d0d5eb6",
}


def lines(filename, start, end):
    (path,) = (args.upstream / "plugins").rglob(filename)
    if hashlib.sha256(path.read_bytes()).hexdigest() != hashes[filename]:
        raise ValueError(f"Unexpected ELK source: {path}")
    source = path.read_text()
    begin = source.index(start)
    part = source[begin:source.index(end, begin)]
    part = re.sub(r"//[^\n]*", "", part)
    part = re.sub(r"(\w+)\.clone\(\)\.sub\((\w+)\)", r"(\1 - \2)", part)
    for old, new in {
        "Math.": "math.", "(double) ": "", "sortedBoxes.size()": "count",
        "padding.getBottom()": "padding.bottom", "padding.getTop()": "padding.top",
        "padding.getRight()": "padding.right", "padding.getLeft()": "padding.left",
        "KVector ": "final ",
    }.items():
        part = part.replace(old, new)
    return part.strip()


random = lines("RandomLayoutProvider.java", "double drawArea =", "// randomize node positions")
box = lines("BoxLayoutProvider.java", "totalArea += (sortedBoxes.size()", "// place nodes iteratively into rows")
circle = lines("TTriangle.java", "KVector ab =", "return new KVector(px, py);")
source = f"""// GENERATED from Eclipse ELK 0.12.2 by providers/generate.py.
// Copyright Kiel University and others. SPDX-License-Identifier: EPL-2.0
import 'dart:math' as math;
import '../api/options.dart';

(double,double) randomDrawingSize(double nodesArea, double maxWidth, double maxHeight,
  double aspectRatio,double spacing,int m,int n) {{
  {random}
  return (drawWidth,drawHeight);
}}

double boxRowLimit(double totalArea,int count,double stddev,double maxRowWidth,
  ElkPadding padding,double aspectRatio) {{
  {box}
  return maxRowWidth-padding.left;
}}

math.Point<double> circumcenter(math.Point<double> a,math.Point<double> b,math.Point<double> c) {{
  {circle}
  return math.Point(px,py);
}}
"""
formatted = subprocess.run(["dart", "format", "--output=show"], input=source, text=True,
                           check=True, capture_output=True).stdout
formatted = formatted.split("\nFormatted ", 1)[0].rstrip() + "\n"
if args.check:
    if destination.read_text() != formatted:
        raise SystemExit(f"Regenerate {destination}")
else:
    destination.write_text(formatted)
