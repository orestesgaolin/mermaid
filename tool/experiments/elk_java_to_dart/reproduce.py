"""Generate native Dart and compare it with two published ELK releases."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

# Comparisons import adapters from the source checkout. Keep build files in output.
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"

here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--output", type=Path, help="New directory for reference builds and comparison evidence.")
requested = parser.parse_args().output
if requested is None:
    output = Path(tempfile.mkdtemp(prefix="elk-dart-"))
else:
    output = requested.resolve()
    output.mkdir(parents=True, exist_ok=False)
print(f"Writing experiment to {output}", flush=True)

def run(script, *args):
    subprocess.run([sys.executable, here / script, *args], check=True)

# Reuse a local release checkout if supplied. Always verify its identity.
revision = "cd287dc28adc79628ebaaee93d4e47b9e54f4622"
if "ELK_UPSTREAM_DIR" in os.environ:
    upstream = Path(os.environ["ELK_UPSTREAM_DIR"]).resolve()
else:
    upstream = output / "upstream"
    subprocess.run(["git", "clone", "--quiet", "--depth", "1", "--branch", "v0.12.2",
                    "https://github.com/eclipse-elk/elk.git", upstream], check=True)
head = subprocess.check_output(["git", "-C", upstream, "rev-parse", "HEAD"], text=True).strip()
if head != revision:
    raise ValueError(f"Expected upstream ELK {revision}, found {head}")
subprocess.run(["git", "-C", upstream, "diff", "--quiet", "HEAD", "--", "test"], check=True)
os.environ["ELK_UPSTREAM_DIR"] = str(upstream)

run("providers/generate.py", upstream, "--check")
run("force_disco/generate.py", upstream, "--check")
run("tree_packing/generate.py", upstream, "--check")
run("vertiflex/generate.py", upstream, "--check")
run("splines/generate.py", upstream, "--check")
run("provider_layout/run.py", output / "provider-layout")
run("provider_parity/run.py", output / "provider-parity",
    "--classpath-file", output / "provider-layout/classpath.txt",
    "--topology-seeds", "24", "--compaction-seeds", "32", "--section-metadata", "--check")
run("tree/generate_upstream_tests.py", "--check")
run("ordering/run.py", output / "ordering")
current = output / "ordering/0.12.2"
name = "org.eclipse.elk.alg.layered-0.12.2"
classpath = (current / "classpath.txt").read_text().strip().split(os.pathsep)
binary = next(Path(item) for item in classpath if Path(item).name == name + ".jar")
run("ordering/generate_typed.py", current / (name + "-sources.jar"), "--check")
run("barycenter/generate.py", current / (name + "-sources.jar"), "--check")
for component in ("port_ranks", "port_distribution", "crossing_count", "cycle_greedy", "cycle_order", "layer_assignment", "constraint_resolver",
                  "routing_cycles", "routing_stage", "north_south", "node_placement", "hierarchy_ports", "long_edges", "component_packing", "alternative_placement", "self_loops", "edge_labels"):
    run(component + "/generate.py", current / (name + "-sources.jar"), "--check")
run("simplex_solver/generate.py", upstream, "--check")
run("port_ranks/verify.py", current)
run("upstream_port_distribution/run.py", current)
run("upstream_crossing_count/run.py", current)
run("crossing_count_corpus/run.py", current)
run("barycenter/refresh_fixture.py", current / "classpath.txt", "--check")
run("tree/run.py", current / (name + "-sources.jar"), binary, output / "pipeline")
run("verify_pipeline.py", output / "pipeline", current)
run("live-repro/run.py", output / "ordering")
run("upstream_barycenter/run.py", current)
run("upstream_model_order/run.py", output / "ordering", upstream)
run("cycle_stage_tests/run.py", current)
run("cycle_models/run.py", current, current / "cycle-stage/cycle")
run("layer_tests/run.py", current)
run("simplex_junit/run.py", current)
run("cycle_models/run.py", current, current / "layer-tests/layer", "--layering")
run("upstream_forster/run.py", current)
run("edge_labels/run.py", current)
run("forster_models/run.py", current)
run("routing_cycles/run.py", current)
run("routing_stage/run.py", current)
run("routing_stage/official.py", current)
run("north_south/run.py", current)
run("node_placement/run.py", current)
for generator in ("generate", "counts", "greedy", "model_order"):
    run("sweep/" + generator + ".py", current / (name + "-sources.jar"), "--check")
run("sweep/capture.py", current)
run("sweep/compare.py", current)
run("sweep/junit.py", current)
run("sweep/capture.py", current, "--matrix")
run("sweep/compare.py", current, "matrix")
run("sweep/capture.py", current, "--greedy")
run("sweep/compare.py", current, "greedy")
run("sweep/junit.py", current, "--greedy")
run("sweep/capture.py", current, "--one-sided")
run("sweep/compare.py", current, "greedy-one")
run("sweep/junit.py", current, "--one-sided")
run("sweep/junit.py", current, "--one-sided", "--hierarchy")
for mode, suffix in (("--greedy", ""), ("--one-sided", "-one")):
    run("sweep/capture.py", current, mode, "--hierarchical")
    run("sweep/compare.py", current, "greedy"+suffix+"-hierarchy")
run("sweep/capture.py", current, "--sort")
run("sweep/compare.py", current, "sort")
run("sweep/preserve.py", current)
run("hierarchy_ports/run.py", current)
run("hierarchy_ports/routing.py", current / (name + "-sources.jar"), "--check")
run("hierarchy_ports/check_routing.py", current)
run("component_packing/run.py", current)
run("long_edges/run.py", current)
run("alternative_placement/run.py", current)
run("self_loops/run.py", current)
run("public_layout/run.py", current, "--require-match")
run("public_layout/run.py", current, "--routing-test", "--require-match")
run("hierarchy_ports/public.py", current)
