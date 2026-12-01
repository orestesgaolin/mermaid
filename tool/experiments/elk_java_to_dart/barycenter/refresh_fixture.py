"""Rebuild the JVM golden using ordering/run.py's ELK 0.12.2 classpath.txt."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("classpath", type=Path, help="0.12.2/classpath.txt from the ordering experiment")
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
here = Path(__file__).resolve().parent
repo = here.parents[3]
classpath = args.classpath.read_text().strip()
layered = [Path(p) for p in classpath.split(os.pathsep)
           if Path(p).name.startswith("org.eclipse.elk.alg.layered-")]
expected = "d6a0b1420a9af9fe332c56af4eb4a58adcd99b0abea0c67cc7147e98ead3e408"
if len(layered) != 1 or hashlib.sha256(layered[0].read_bytes()).hexdigest() != expected:
    raise ValueError("Expected Maven Central's ELK Layered 0.12.2 binary")
data = subprocess.check_output(["java", "-cp", classpath, here / "BarycenterOracle.java"])
cases = json.loads(data)
target = repo / "packages/elk/test/fixtures/barycenter_0_12_2.json"
if args.check:
    if data != target.read_bytes():
        raise ValueError(f"JVM output differs from {target}")
    print(f"{len(cases)} JVM cases matched the checked-in fixture")
else:
    target.write_bytes(data)
    print(f"Wrote {len(cases)} JVM cases to {target}")
