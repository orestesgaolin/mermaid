/// Top-level facade: source text in, render scene out.
library;

import 'detect.dart';
import 'diagrams/architecture/architecture.dart';
import 'diagrams/block/block.dart';
import 'diagrams/c4/c4.dart';
import 'diagrams/cynefin/cynefin.dart';
import 'diagrams/eventmodeling/eventmodeling.dart';
import 'diagrams/ishikawa/ishikawa.dart';
import 'diagrams/kanban/kanban.dart';
import 'diagrams/radar/radar.dart';
import 'diagrams/railroad/railroad.dart';
import 'diagrams/treemap/treemap.dart';
import 'diagrams/venn/venn.dart';
import 'diagrams/wardley/wardley.dart';
import 'diagrams/class_diagram/class_layout.dart';
import 'diagrams/class_diagram/class_parser.dart';
import 'diagrams/er/er_layout.dart';
import 'diagrams/er/er_parser.dart';
import 'diagrams/flowchart/flow_layout.dart';
import 'diagrams/flowchart/flow_parser.dart';
import 'diagrams/gantt/gantt_layout.dart';
import 'diagrams/git/git_graph.dart';
import 'diagrams/journey/journey.dart';
import 'diagrams/mindmap/mindmap.dart';
import 'diagrams/gantt/gantt_parser.dart';
import 'diagrams/pie/pie_layout.dart';
import 'diagrams/quadrant/quadrant.dart';
import 'diagrams/packet/packet.dart';
import 'diagrams/sankey/sankey.dart';
import 'diagrams/requirement/requirement.dart';
import 'diagrams/pie/pie_parser.dart';
import 'diagrams/sequence/sequence_layout.dart';
import 'diagrams/sequence/sequence_parser.dart';
import 'diagrams/state/state_layout.dart';
import 'diagrams/timeline/timeline.dart';
import 'diagrams/xychart/xychart.dart';
import 'directives.dart';
import 'diagrams/state/state_parser.dart';
import 'ir/scene.dart';
import 'parse_error.dart';
import 'render/rough.dart';
import 'text/text_measurer.dart';
import 'defaults.dart';
import 'theme/theme.dart';

/// Entry point that turns diagram source into a [RenderScene].
///
/// Holds the settings shared by every diagram it lays out: the text measurer,
/// the app theme, and the default appearance and layout engine.
class Mermaid {
  /// Creates a renderer that measures text with [measurer].
  const Mermaid({
    required this.measurer,
    this.theme,
    this.appearance = MermaidAppearance.standard,
    this.layout = MermaidLayout.standard,
  });

  /// Measures text during layout. It must match the backend that paints the
  /// scene, or labels will not fit their shapes.
  final TextMeasurer measurer;

  /// The theme every diagram starts from, like `mermaid.initialize({theme})`.
  /// Null follows mermaid.js 12: `redux-color` for flowchart, class, ER,
  /// requirement, sequence, state and venn diagrams, `default` otherwise
  /// (see [appearance]). A `theme` or `themeVariables` in the diagram source
  /// is applied on top either way.
  final MermaidTheme? theme;

  /// Appearance for diagrams whose source sets no `theme` / `look`.
  /// [MermaidAppearance.classic] keeps the mermaid.js 11 look everywhere.
  final MermaidAppearance appearance;

  /// Layout engine for diagrams whose source sets no `layout`.
  /// [MermaidLayout.dagre] keeps the mermaid.js 11 layouts.
  final MermaidLayout layout;

  /// The theme a diagram of [source] is laid out with: the app [theme] or
  /// the type's default, then the source's `theme`/`themeVariables`, with
  /// the source's `look` or the type's default look.
  MermaidTheme themeFor(String source) {
    final type = detectDiagramType(source);
    final base = baseThemeFor(type, theme: theme, appearance: appearance);
    final resolved = resolveTheme(source, base);
    final look = resolveLook(source);
    final MermaidLook value;
    if (look.explicit) {
      value = look.look == 'neo' ? MermaidLook.neo : MermaidLook.classic;
    } else {
      value = defaultLookFor(type, appearance: appearance);
    }
    return resolved.look == value ? resolved : resolved.copyWith(look: value);
  }

  String _layoutFor(String source, {bool flowchartRenderer = true}) =>
      resolveLayout(
        source,
        defaultLayout: defaultLayoutFor(
          detectDiagramType(source),
          layout: layout,
        ),
        flowchartRenderer: flowchartRenderer,
      );

  /// Parses [source], lays it out, and returns the scene.
  ///
  /// Throws [MermaidParseException] on syntax errors and
  /// [UnsupportedError] for not-yet-ported diagram types.
  RenderScene render(String source) {
    var scene = _layout(source);
    // Diagrams paint the theme background as their canvas; an explicit
    // `themeVariables.background` must not recolour it (see
    // [canvasBackground]).
    final base = baseThemeFor(
      detectDiagramType(source),
      theme: theme,
      appearance: appearance,
    );
    final themed = themeFor(source).background;
    if (scene.background == themed) {
      scene = RenderScene(
        size: scene.size,
        nodes: scene.nodes,
        background: canvasBackground(source, base),
      );
    }
    // `look: 'handDrawn'` re-renders the scene in a sketchy style.
    final look = resolveLook(source);
    if (look.isHandDrawn) {
      return roughenScene(scene, seed: look.handDrawnSeed);
    }
    return scene;
  }

  RenderScene _layout(String source) {
    // %%{init}%% directives and frontmatter config.theme adjust the theme
    // per diagram, like upstream.
    final theme = themeFor(source);
    switch (detectDiagramType(source)) {
      case DiagramType.flowchart:
        return layoutFlowchart(
          parseFlowchart(source),
          measurer: measurer,
          theme: theme,
          engine: _layoutFor(source),
          elkOptions: resolveElkConfig(source),
          straightenElkEdges: resolveElkStraightenEdges(source),
          orientFeedbackEdges: resolveElkOrientFeedbackEdges(source),
          lineHops: resolveElkLineHops(source),
          config: FlowchartConfig.fromSource(source),
        );
      case DiagramType.sequence:
        return layoutSequence(
          parseSequence(source),
          measurer: measurer,
          theme: theme,
          config: SequenceConfig.fromSource(source),
        );
      case DiagramType.classDiagram:
        return layoutClassDiagram(
          parseClassDiagram(source),
          measurer: measurer,
          theme: theme,
          engine: _layoutFor(source, flowchartRenderer: false),
          elkOptions: resolveElkConfig(source),
          straightenElkEdges: resolveElkStraightenEdges(source),
          orientFeedbackEdges: resolveElkOrientFeedbackEdges(source),
          lineHops: resolveElkLineHops(source),
          config: ClassConfig.fromSource(source),
        );
      case DiagramType.stateDiagram:
        return layoutStateDiagram(
          parseStateDiagram(source),
          measurer: measurer,
          theme: theme,
          engine: _layoutFor(source, flowchartRenderer: false),
          elkOptions: resolveElkConfig(source),
          straightenElkEdges: resolveElkStraightenEdges(source),
          orientFeedbackEdges: resolveElkOrientFeedbackEdges(source),
          lineHops: resolveElkLineHops(source),
          config: StateConfig.fromSource(source),
        );
      case DiagramType.er:
        return layoutErDiagram(
          parseErDiagram(source),
          measurer: measurer,
          theme: theme,
          engine: _layoutFor(source, flowchartRenderer: false),
          elkOptions: resolveElkConfig(source),
          straightenElkEdges: resolveElkStraightenEdges(source),
          orientFeedbackEdges: resolveElkOrientFeedbackEdges(source),
          lineHops: resolveElkLineHops(source),
          config: ErConfig.fromSource(source),
        );
      case DiagramType.pie:
        return layoutPieChart(
          parsePieChart(source),
          measurer: measurer,
          theme: theme,
          config: PieConfig.fromSource(source),
        );
      case DiagramType.gantt:
        return layoutGanttChart(
          parseGanttChart(source),
          measurer: measurer,
          theme: theme,
          config: GanttConfig.fromSource(source),
        );
      case DiagramType.quadrant:
        return layoutQuadrantChart(
          parseQuadrantChart(source),
          measurer: measurer,
          theme: theme,
          config: QuadrantConfig.fromSource(source),
        );
      case DiagramType.journey:
        return layoutJourney(
          parseJourney(source),
          measurer: measurer,
          theme: theme,
          config: JourneyConfig.fromSource(source),
        );
      case DiagramType.timeline:
        return layoutTimeline(
          parseTimeline(source),
          measurer: measurer,
          theme: theme,
          config: TimelineConfig.fromSource(source),
        );
      case DiagramType.xychart:
        return layoutXyChart(
          parseXyChart(source),
          measurer: measurer,
          theme: theme,
        );
      case DiagramType.mindmap:
        return layoutMindmap(
          parseMindmap(source),
          measurer: measurer,
          theme: theme,
          engine: resolveLayout(
            source,
            defaultLayout: 'cose-bilkent',
            flowchartRenderer: false,
          ),
          config: MindmapConfig.fromSource(source),
        );
      case DiagramType.requirement:
        return layoutRequirementDiagram(
          parseRequirementDiagram(source),
          measurer: measurer,
          theme: theme,
          engine: _layoutFor(source, flowchartRenderer: false),
          elkOptions: resolveElkConfig(source),
          straightenElkEdges: resolveElkStraightenEdges(source),
          orientFeedbackEdges: resolveElkOrientFeedbackEdges(source),
          lineHops: resolveElkLineHops(source),
          config: RequirementConfig.fromSource(source),
        );
      case DiagramType.c4:
        return layoutC4Diagram(
          parseC4Diagram(source),
          measurer: measurer,
          theme: theme,
          config: C4Config.fromSource(source),
        );
      case DiagramType.gitGraph:
        final config = GitGraphConfig.fromSource(source);
        return layoutGitGraph(
          parseGitGraph(source, config: config),
          measurer: measurer,
          theme: theme,
          config: config,
        );
      case DiagramType.sankey:
        return layoutSankey(
          parseSankey(source),
          measurer: measurer,
          theme: theme,
          config: SankeyConfig.fromSource(source),
        );
      case DiagramType.packet:
        return layoutPacket(
          parsePacket(source),
          measurer: measurer,
          theme: theme,
          config: PacketConfig.fromSource(source),
        );
      case DiagramType.block:
        return layoutBlock(
          parseBlock(source),
          measurer: measurer,
          theme: theme,
          config: BlockConfig.fromSource(source),
        );
      case DiagramType.radar:
        return layoutRadar(
          parseRadar(source),
          measurer: measurer,
          theme: theme,
          config: RadarConfig.fromSource(source),
        );
      case DiagramType.treemap:
        return layoutTreemap(
          parseTreemap(source),
          measurer: measurer,
          theme: theme,
          config: TreemapConfig.fromSource(source),
        );
      case DiagramType.kanban:
        return layoutKanban(
          parseKanban(source),
          measurer: measurer,
          theme: theme,
          config: KanbanConfig.fromSource(source),
        );
      case DiagramType.architecture:
        return layoutArchitecture(
          parseArchitecture(source),
          measurer: measurer,
          theme: theme,
          config: ArchitectureConfig.fromSource(source),
        );
      case DiagramType.cynefin:
        return layoutCynefin(
          parseCynefin(source),
          measurer: measurer,
          theme: theme,
          config: CynefinConfig.fromSource(source),
        );
      case DiagramType.venn:
        return layoutVenn(
          parseVenn(source),
          measurer: measurer,
          theme: theme,
          config: VennConfig.fromSource(source),
        );
      case DiagramType.ishikawa:
        return layoutIshikawa(
          parseIshikawa(source),
          measurer: measurer,
          theme: theme,
          config: IshikawaConfig.fromSource(source),
        );
      case DiagramType.wardley:
        return layoutWardley(
          parseWardley(source),
          measurer: measurer,
          theme: theme,
          config: WardleyConfig.fromSource(source),
        );
      case DiagramType.eventModeling:
        return layoutEventModeling(
          parseEventModeling(source),
          measurer: measurer,
          theme: theme,
          config: EventModelingConfig.fromSource(source),
        );
      case DiagramType.railroad:
        return layoutRailroad(
          parseRailroad(source),
          measurer: measurer,
          theme: theme,
          config: RailroadConfig.fromSource(source),
        );
      case DiagramType.unknown:
        throw UnsupportedError(
          'Unrecognized or not-yet-supported diagram type. Currently '
          'supported: flowchart, sequence, class, state, er, pie, gantt, '
          'quadrantChart, journey, timeline, xychart, mindmap, '
          'requirementDiagram, C4, gitGraph, sankey, packet, block, radar, '
          'treemap, kanban, architecture.',
        );
    }
  }
}
