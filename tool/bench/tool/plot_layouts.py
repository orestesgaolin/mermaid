"""Rebuild the ELK README figures from checked-in paired measurements."""
import json
from pathlib import Path
from statistics import median

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
from matplotlib.ticker import FixedLocator, FuncFormatter, NullLocator

ROOT = Path(__file__).resolve().parents[3]
OUTPUT = ROOT / "packages/elk/doc/benchmarks"
PHONE = ROOT / "tool/experiments/elk_java_to_dart/performance"
INK, OLD, ELK = "#172b38", "#526773", "#007667"
HOST_CASES = {
    "flowchart": "Decision flowchart",
    "state": "State machine",
    "subgraphs": "Grouped flowchart",
    "tree50": "Tree · 50 nodes",
    "mesh50": "Mesh · 50 nodes",
    "mesh150": "Mesh · 150 nodes",
    "tree500": "Tree · 500 nodes",
    "mesh500": "Mesh · 500 nodes",
}
PHONE_CASES = {
    "decision6": "Decision · 6 nodes",
    "chain32": "Chain · 32",
    "nested23": "Nested groups · 23",
    "feedback50": "Feedback · 50",
    "wide64": "Wide layers · 64",
    "wide100": "Wide layers · 100",
    "stress100": "Forward links · 100",
}


def number(value):
    return f"{value:.3f}" if value < 1 else f"{value:.2f}"


def figure(title, subtitle, headings, panels, output, logarithmic=True):
    """Use a shared log axis for latency, plus exact medians in milliseconds."""
    n = len(panels)
    height = 1.65 + sum(len(rows) * 0.38 + (0.65 if n > 1 else 0) for _, rows in panels)
    fig, axes = plt.subplots(n, 1, figsize=(8.5, height), squeeze=False)
    fig.patch.set_facecolor("white")
    fig.subplots_adjust(left=0.235, right=0.735, top=1 - (1.24 if n > 1 else 1.05) / height,
                        bottom=0.54 / height, hspace=0.28)
    fig.text(0.035, 1 - 0.28 / height, title, size=17, weight="bold", color=INK)
    fig.text(0.035, 1 - 0.53 / height, subtitle, size=10, color=OLD)
    legend = [Line2D([], [], linestyle="", marker=marker, markersize=7,
                     markerfacecolor=color, markeredgecolor=color, label=label)
              for marker, color, label in zip(("s", "o"), (OLD, ELK), headings)]
    fig.legend(handles=legend, loc="upper left", bbox_to_anchor=(0.026, 1-0.60/height),
               frameon=False, ncol=2, labelcolor=INK, fontsize=9, handletextpad=0.2)
    times = [value for _, rows in panels for _, old, new in rows for value in (old, new)]
    low, high = min(times) * .70, max(times) * 1.30
    ticks = [base * 10**exp for exp in range(-4, 5) for base in (1, 3) if low <= base * 10**exp <= high]
    for ax, (caption, rows) in zip(axes[:, 0], panels):
        if logarithmic:
            ax.set_xscale("log")
        ax.set_xlim(low if logarithmic else 0, high)
        ax.set_ylim(len(rows) - .55, -.55)
        ax.set_yticks(range(len(rows)), [r[0] for r in rows], size=10, color=INK)
        if logarithmic:
            ax.xaxis.set_major_locator(FixedLocator(ticks))
        ax.xaxis.set_major_formatter(FuncFormatter(lambda x, _: f"{x:g}"))
        ax.xaxis.set_minor_locator(NullLocator())
        ax.tick_params(axis="both", length=0, pad=5, colors=INK)
        ax.grid(axis="x", color="#dce4e6", linewidth=.7)
        for spine in ax.spines.values():
            spine.set_visible(False)
        header_y = 1.025
        if caption:
            ax.text(-.4, header_y, caption, transform=ax.transAxes,
                    ha="left", va="bottom", size=10, weight="bold", color=INK)
        for col, txt, color in zip((1.22, 1.47), headings, (OLD, ELK)):
            ax.text(col, header_y, txt, transform=ax.transAxes, ha="right",
                    va="bottom", size=9, weight="bold", color=color)
        for y, (_, old, new) in enumerate(rows):
            ax.plot([old, new], [y, y], color="#9babad", linewidth=1.6)
            ax.plot(old, y, marker="s", markersize=7, color=OLD)
            ax.plot(new, y, marker="o", markersize=6.5, color=ELK,
                    markeredgecolor="white", markeredgewidth=.7)
            for x, val, color in ((1.22, old, OLD), (1.47, new, ELK)):
                ax.text(x, y, number(val), transform=ax.get_yaxis_transform(),
                        va="center", ha="right", fontsize=10, color=color)
    axes[-1, 0].set_xlabel("Median milliseconds" + (" · logarithmic scale" if logarithmic else " per pass"), color=INK, size=10, labelpad=8)
    fig.savefig(output, dpi=160, facecolor="white")
    plt.close(fig)


def host():
    p = ROOT / "tool/bench/results/elk-mermaid-m5-pro.ndjson"
    runs = [json.loads(line) for line in p.read_text().splitlines()]
    rows = []
    for key, label in HOST_CASES.items():
        subset = [r for r in runs if r["case"] == key]
        assert sorted(r["round"] for r in subset) == list(range(4))
        values = [[v for r in subset for v in r["us"][engine]] for engine in ("dagre", "elk")]
        assert all(len(v) == 96 for v in values)
        rows.append((label, *(median(v) / 1000 for v in values)))
    figure("Mermaid source to SVG", "Apple M5 Pro · native Dart AOT · lower is faster",
           ("Dagre", "ELK"), [("", rows)], OUTPUT / "mermaid-render.png")


def corpus():
    path = ROOT / "tool/bench/results/elk-corpus-m5-pro.ndjson"
    runs = [json.loads(line) for line in path.read_text().splitlines()]
    rows = []
    for label, keys in [("Flat · 294 models", ["flat_ns"]),
                        ("Nested · 256 models", ["nested_ns"]),
                        ("All 550 models", ["flat_ns", "nested_ns"])]:
        row = []
        for engine in ("java", "dart"):
            totals = [sum(r[key] for key in keys) for r in runs if r["engine"] == engine]
            assert len(totals) == 10
            row.append(median(totals) / 1e6)
        rows.append((label, *row))
    figure("Layout time on the official ELK corpus", "Apple M5 Pro · 550 Ptolemy models · lower is faster",
           ("Java ELK", "Dart ELK"), [("", rows)], OUTPUT / "elk-corpus.png", logarithmic=False)


def phone():
    data = json.loads((PHONE / "galaxy-s23.json").read_text())
    panels = []
    for mode, title in [(False, "Default ordering"), (True, "Forced ordering")]:
        rows = []
        for key, label in PHONE_CASES.items():
            runs = [r for r in data["samples"] if r["workload"] == key and r["forced"] == mode]
            assert sorted(r["session"] for r in runs) == [0, 1]
            values = [[v for r in runs for v in r[field]] for field in ("original_us", "generated_us")]
            assert all(len(v) == 24 for v in values)
            rows.append((label, *(median(v) / 1000 for v in values)))
        panels.append((title, rows))
    figure("Dart layout on Galaxy S23", "Android arm64 release · same inputs and preset · lower is faster",
           ("Previous", "Generated"), panels, PHONE / "elk-phone.png")


if __name__ == "__main__":
    host()
    corpus()
    phone()
