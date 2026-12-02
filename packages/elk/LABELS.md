# Label layout

Pass measured label width, height and text to the layout engine. Edge labels
use CENTER, HEAD (target) or TAIL (source). Set
`elk.layered.edgeLabels.sideSelection` on a graph to control automatic
placement. Its default is SMART_DOWN. ELK also supports SMART_UP, DIRECTION_UP,
DIRECTION_DOWN, ALWAYS_UP and ALWAYS_DOWN.

Center labels reserve space through temporary layout nodes.
`elk.layered.edgeLabels.centerLabelPlacementStrategy` selects which layer
holds the label. The default is MEDIAN_LAYER. HEAD_LAYER, TAIL_LAYER,
WIDEST_LAYER, CENTER_LAYER and SPACE_EFFICIENT_LAYER are also supported.
Set `elk.edgeLabels.inline` on a center label to place it on the edge.

ELK groups head and tail labels by port, removes overlaps, and enlarges node
margins before choosing node coordinates. After routing, it sorts labels
sharing a port and writes their positions back in the original input order.
Self-loop labels follow the loop router's placement rules.

Leaf node labels default to their original top-left position. Explicit
`ElkNodeLabelPlacement` supports top-left, top-center, center and bottom-center;
compound labels default to the reserved top band. `spacingNodeLabel` controls
the top/bottom inset. JSON accepts `elk.nodeLabels.placement` with INSIDE
H_CENTER and V_TOP/V_CENTER/V_BOTTOM combinations.

Port labels use exterior corners with `spacingPortLabel`. In rightward and
downward layouts they sit above/right of a north port, below/left of a west
port and below/right of the other ports. Leftward layouts put north and south
labels on the left. Upward layouts put east and west labels above the port.
Coordinates are relative to the port's top-left. The public
positioned port includes its labels; node labels remain node-relative; edge
labels use root coordinates. These measured-box rules do not emulate HTML or
font rendering.

ELK 0.12.2 is the reference for edge-label behavior. The Java comparison
in `tool/experiments/elk_java_to_dart/edge_labels/run.py` runs the original
ordering assertions and compares complete public geometry in all four directions.
