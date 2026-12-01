"""Compare the generated routing cycle detector with the published Java binary."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "routing-cycles"
work.mkdir(exist_ok=True)
cp = (release / "classpath.txt").read_text().strip()
binary = next(Path(j) for j in cp.split(os.pathsep) if Path(j).name == "org.eclipse.elk.alg.layered-0.12.2.jar")
package = "org/eclipse/elk/alg/layered/p5edges/orthogonal"
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.rpartition("/")[0] == package and entry.endswith(".class"):
            jar.extract(entry, work)
subprocess.run(["javac", "-cp", cp, "-d", work, here / "Cases.java"], check=True)
pairs = subprocess.check_output(["java", "-cp", str(work) + os.pathsep + cp,
                                 package.replace("/", ".") + ".Cases"], text=True).splitlines()
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
layered = work / "lib/src/layered"
shutil.copyfile(here / "bridge.dart.in", layered / "routing_cycle_bridge.dart")
p = layered / "p5_orthogonal_routing.dart"
p.write_text(p.read_text().replace("part 'generated/routing_cycles.dart';",
                                   "part 'generated/routing_cycles.dart';\npart 'routing_cycle_bridge.dart';"))
(work / "main.dart").write_text("""import 'dart:convert';
import 'dart:io';
import 'lib/src/layered/p5_orthogonal_routing.dart';
void main() {
  for (String? line; (line = stdin.readLineSync()) != null;) {
    stdout.writeln(jsonEncode(checkRoutingCycles(jsonDecode(line!))));
  }
}
""")
exe = work / "check"
subprocess.run(["dart", "compile", "exe", work / "main.dart", "-o", exe], cwd=work, check=True)
actual = subprocess.check_output([exe], input="\n".join(pairs[::2])+"\n", text=True).splitlines()
if len(actual) != 1024 or len(pairs) != 2048:
    raise ValueError("Incomplete routing comparison")
for i, line in enumerate(actual):
    if json.loads(line) != json.loads(pairs[2*i+1]):
        raise AssertionError(f"case {i}: {pairs[2*i]} expected {pairs[2*i+1]}, got {line}")
print("1024 routing dependency graphs matched Java for selected edges, all marks and weights, and next RNG draw.")
