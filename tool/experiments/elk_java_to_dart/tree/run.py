"""Generate and validate the ELK 0.12.2 tree in a fresh output directory."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import zipfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("sources", type=Path)
parser.add_argument("binary", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
out = args.output.resolve()
out.mkdir(parents=True, exist_ok=False)

def run(*cmd, stdout=None):
    subprocess.run(cmd, cwd=out, check=True, stdout=stdout)

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

if digest(args.sources) != "717516e34cbdb76a9d8723b2c0fc4fe1637ada7b5f4f2f8fb07d06aecbd20e88" or digest(args.binary) != "d6a0b1420a9af9fe332c56af4eb4a58adcd99b0abea0c67cc7147e98ead3e408":
    raise ValueError("Expected Maven Central ELK Layered 0.12.2 source and binary JARs")
binary = args.binary.resolve()
with zipfile.ZipFile(args.sources) as jar:
    src = jar.read("org/eclipse/elk/alg/layered/p3order/counting/BinaryIndexedTree.java")
(out / "BinaryIndexedTree.java").write_bytes(src)
run("java", HERE / "GenerateTree.java", "BinaryIndexedTree.java", "binary_indexed_tree.dart")
run("dart", "format", "binary_indexed_tree.dart")
with (out / "oracle.ndjson").open("w") as stream:
    run("java", "--class-path", binary, HERE / "TreeOracle.java", stdout=stream)
shutil.copyfile(HERE / "verify_tree.dart.in", out / "verify_tree.dart")
run("dart", "compile", "exe", "verify_tree.dart", "-o", "verify_tree")
run(out / "verify_tree", "oracle.ndjson")

# Verify the package ships exactly the generated and formatted source.
shipped = REPO / "packages/elk/lib/src/layered/generated/binary_indexed_tree.dart"
if shipped.read_bytes() != (out / "binary_indexed_tree.dart").read_bytes():
    raise RuntimeError(f"Regenerated source differs from {shipped}")
