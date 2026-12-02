"""Build both Dart revisions into one temporary Android APK and record paired timings."""
import argparse
from datetime import datetime, timezone
import io
import json
import os
from pathlib import Path
import random
import re
import shutil
import statistics
import subprocess
import sys
import tarfile
import tempfile
import time

sys.dont_write_bytecode = True
from workloads import workloads

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
PACKAGE = "dev.mermaidbench.elkbench"


def command(*args, cwd=None):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def build(app, revisions, cases):
    subprocess.run(["flutter", "create", "--empty", "--no-pub", "--platforms=android",
                    "--org=dev.mermaidbench", "--project-name=elkbench", app], check=True)
    (app / "assets").mkdir()
    (app / "assets/workloads.json").write_text(json.dumps(cases))
    pubspec = app / "pubspec.yaml"
    pubspec.write_text(pubspec.read_text().replace("\nflutter:\n",
                       "\nflutter:\n  assets:\n    - assets/workloads.json\n", 1))
    for title, rev in revisions.items():
        data = subprocess.check_output(["git", "archive", rev, "packages/elk/lib"], cwd=REPO)
        with tarfile.open(fileobj=io.BytesIO(data)) as archive:
            for member in archive:
                if member.isfile():
                    path = app / "lib" / title / Path(member.name).relative_to("packages/elk/lib")
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(archive.extractfile(member).read())
        adapter = (HERE / "backend.dart.in").read_text().replace("LIBRARY/elk.dart", f"{title}/elk.dart")
        (app / f"lib/{title}_adapter.dart").write_text(adapter)
    shutil.copyfile(HERE / "main.dart.in", app / "lib/main.dart")
    android = app / "android/app/src/main"
    shutil.copy(HERE / "BenchmarkReceiver.kt", next(android.rglob("MainActivity.kt")).parent)
    manifest = android / "AndroidManifest.xml"
    manifest.write_text(manifest.read_text().replace(
        "<activity", '<receiver android:name=".BenchmarkReceiver" android:exported="true" />\n        <activity', 1))
    subprocess.run(["flutter", "pub", "get"], cwd=app, check=True)
    subprocess.run(["flutter", "build", "apk", "--release", "--target-platform=android-arm64", "--no-pub"],
                   cwd=app, check=True)
    return app / "build/app/outputs/flutter-apk/app-release.apk"


def sample(adb, name, forced, session):
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "am", "broadcast", "-f", "0x20", "-n", f"{PACKAGE}/.BenchmarkReceiver",
        "--es", "workload", name, "--es", "forced", str(forced).lower(), "--es", "session", str(session))
    deadline = time.monotonic() + 90
    while time.monotonic() < deadline:
        pid = adb("shell", "pidof", PACKAGE, check=False)
        if pid:
            log = adb("logcat", "-d", "--pid", pid, "-s", "flutter:I", "AndroidRuntime:E", "*:S")
            for line in log.splitlines():
                if "ELK_BENCH {" in line:
                    result = json.loads(line.split("ELK_BENCH ", 1)[1])
                    if ((result["workload"], result["forced"], result["session"]) != (name, forced, session)
                            or any(len(result[k]) != 12 for k in ("original_us", "generated_us"))):
                        raise RuntimeError(f"Incomplete or stale result: {result}")
                    return result
            if "Unhandled Exception" in log or "FATAL EXCEPTION" in log:
                raise RuntimeError(log)
        time.sleep(0.25)
    raise RuntimeError(f"Device timed out on {name}/{forced}/{session}")


def counts(graph):
    child_counts = [counts(child) for child in graph.get("children", [])]
    return (len(child_counts) + sum(n for n, _ in child_counts),
            len(graph.get("edges", [])) + sum(e for _, e in child_counts))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", default=os.environ.get("ANDROID_SERIAL"))
    parser.add_argument("--original", default="fd086a904abdc98f4d2761d04c5ec98f07ad85ae")
    parser.add_argument("--generated", default="89ff33f8a588ac30476493323818d2163b67c475")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists():
        parser.error("Choose a new results filename")
    if not args.device:
        devices = re.findall(r"^(\S+)\s+device$", command("adb", "devices"), re.M)
        if len(devices) != 1:
            parser.error("Select an attached Android device with --device")
        args.device = devices[0]

    def adb(*options, check=True):
        return subprocess.run(["adb", "-s", args.device, *options], capture_output=True,
                              text=True, check=check).stdout.strip()

    def thermal():
        match = re.search(r"^\s*Thermal Status:\s*(\d+)", adb("shell", "dumpsys", "thermalservice"), re.M)
        return int(match[1]) if match else None

    if adb("shell", "pm", "list", "packages", PACKAGE):
        raise RuntimeError(f"{PACKAGE} already installed. No benchmark installed.")
    cases = workloads()
    revisions = {name: command("git", "rev-parse", rev + "^{commit}", cwd=REPO)
                 for name, rev in [("original", args.original), ("generated", args.generated)]}
    with tempfile.TemporaryDirectory(prefix="mermaid-elk-bench-") as work:
        apk = build(Path(work) / "app", revisions, cases)
        sdk = json.loads(command("flutter", "--version", "--machine"))
        evidence = {
            "started_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "revisions": revisions,
            "flutter": sdk["frameworkVersion"], "dart": sdk["dartSdkVersion"],
            "model": adb("shell", "getprop", "ro.product.model"),
            "soc": adb("shell", "getprop", "ro.soc.model"),
            "android": adb("shell", "getprop", "ro.build.version.release"),
            "abi": adb("shell", "getprop", "ro.product.cpu.abi"),
            "build_fingerprint": adb("shell", "getprop", "ro.build.fingerprint"),
            "warmup_pairs_per_session": 4, "timed_pairs_per_session": 12,
            "workloads": {name: dict(zip(("nodes", "edges"), counts(g))) for name, g in cases.items()},
            "samples": [],
        }
        thermal_start = thermal()
        evidence["thermal_before"] = thermal_start
        adb("install", str(apk))
        try:
            order = [(name, forced) for name in cases for forced in (False, True)]
            random.Random(6285).shuffle(order)
            for session, block in enumerate([order, list(reversed(order))]):
                for name, forced in block:
                    before = thermal()
                    result = sample(adb, name, forced, session)
                    result["thermal_before"], result["thermal_after"] = before, thermal()
                    evidence["samples"].append(result)
                    print(name, "forced" if forced else "default", session,
                          *(round(statistics.median(result[key])/1000, 3)
                            for key in ["original_us", "generated_us"]), flush=True)
        finally:
            adb("uninstall", PACKAGE)
        evidence["thermal_after"] = thermal()
        evidence["finished_utc"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
        args.output.write_text(json.dumps(evidence, indent=2) + "\n")


if __name__ == "__main__":
    main()
