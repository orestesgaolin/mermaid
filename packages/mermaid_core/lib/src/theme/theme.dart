/// Mermaid theme variables (subset relevant to currently supported diagrams),
/// with defaults matching upstream theme-default.js.
library;

import '../color.dart';

/// xychart `plotColorPalette` for the default/forest/neutral themes
/// (upstream theme-default.js `#ECECFF,#8493A6,…`).
const _defaultXyChartPlotColorPalette = <Color>[
  Color(0xffececff), Color(0xff8493a6), Color(0xffffc3a0), Color(0xffdcdde1),
  Color(0xffb8e994), Color(0xffd1a36f), Color(0xffc3cde6), Color(0xffffb6c1),
  Color(0xff496078), Color(0xfff8f3e3),
];

/// xychart `plotColorPalette` for the dark theme (upstream theme-dark.js).
const _darkXyChartPlotColorPalette = <Color>[
  Color(0xff3498db), Color(0xff2ecc71), Color(0xffe74c3c), Color(0xfff1c40f),
  Color(0xffbdc3c7), Color(0xffffffff), Color(0xff34495e), Color(0xff9b59b6),
  Color(0xff1abc9c), Color(0xffe67e22),
];

const _forestXyChartPlotColorPalette = <Color>[
  Color(0xffcde498), Color(0xffff6b6b), Color(0xffa0d2db), Color(0xffd7bde2),
  Color(0xfff0f0f0), Color(0xffffc3a0), Color(0xff7fd8be), Color(0xffff9a8b),
  Color(0xfffaf3e0), Color(0xfffff176),
];

/// Caches [MermaidTheme.hashCode] per instance.
///
/// The class has a const constructor, so the cache cannot be a `late final`
/// field. Themes are deeply immutable, so an instance's hash never changes.
final Expando<int> _themeHashCodes = Expando<int>('MermaidTheme.hashCode');

bool _sameValues(List<Object> a, List<Object> b) {
  // Not `identical`-guarded: `_equalityValues` builds a fresh list per call,
  // so the two lists are never the same object.
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Visual look of a diagram (upstream `look`).
enum MermaidLook {
  /// The mermaid.js 11 look.
  classic,

  /// The mermaid.js 12 default for flowchart, class, ER, requirement,
  /// sequence, state and venn diagrams: 2 px dark borders, rounded corners
  /// and drop shadows.
  neo,
}

/// Colors, fonts and look of a rendered diagram: the mermaid.js
/// `themeVariables`, with defaults from upstream theme-default.js.
///
/// Use a named theme such as [MermaidTheme.defaultTheme] or
/// [MermaidTheme.named], or [copyWith] to change the base values.
class MermaidTheme {
  /// Creates a theme. Only the base values are required; every palette
  /// defaults to the upstream theme-default.js value.
  const MermaidTheme({
    required this.background,
    required this.primaryColor,
    required this.primaryTextColor,
    required this.primaryBorderColor,
    required this.secondaryColor,
    required this.lineColor,
    required this.arrowheadColor,
    required this.textColor,
    required this.nodeBorder,
    required this.mainBkg,
    required this.clusterBkg,
    required this.clusterBorder,
    required this.titleColor,
    required this.edgeLabelBackground,
    required this.fontFamily,
    required this.fontSize,
    this.cScale0 = const Color(0xff8686ff),
    this.cScale1 = const Color(0xffffff78),
    this.cScale2 = const Color(0xffd7ff86),
    this.cScale3 = const Color(0xffc286ff),
    this.cScale4 = const Color(0xffff86ff),
    this.cScale5 = const Color(0xffff86c2),
    this.cScale6 = const Color(0xffff8686),
    this.cScale7 = const Color(0xffffc286),
    this.cScale8 = const Color(0xffc2ff86),
    this.cScale9 = const Color(0xff86ffc2),
    this.cScale10 = const Color(0xff86ffff),
    this.cScale11 = const Color(0xff86c2ff),
    this.cScaleInv0 = const Color(0xffffffb9),
    this.cScaleInv1 = const Color(0xffababff),
    this.cScaleInv2 = const Color(0xffd0b9ff),
    this.cScaleInv3 = const Color(0xffdcffb9),
    this.cScaleInv4 = const Color(0xffb9ffb9),
    this.cScaleInv5 = const Color(0xffb9ffdc),
    this.cScaleInv6 = const Color(0xffb9ffff),
    this.cScaleInv7 = const Color(0xffb9dcff),
    this.cScaleInv8 = const Color(0xffdcb9ff),
    this.cScaleInv9 = const Color(0xffffb9dc),
    this.cScaleInv10 = const Color(0xffffb9b9),
    this.cScaleInv11 = const Color(0xffffdcb9),
    this.cScaleLabel0 = const Color(0xffffffff),
    this.cScaleLabel1 = const Color(0xff000000),
    this.cScaleLabel2 = const Color(0xff000000),
    this.cScaleLabel3 = const Color(0xffffffff),
    this.cScaleLabel4 = const Color(0xff000000),
    this.cScaleLabel5 = const Color(0xff000000),
    this.cScaleLabel6 = const Color(0xff000000),
    this.cScaleLabel7 = const Color(0xff000000),
    this.cScaleLabel8 = const Color(0xff000000),
    this.cScaleLabel9 = const Color(0xff000000),
    this.cScaleLabel10 = const Color(0xff000000),
    this.cScaleLabel11 = const Color(0xff000000),
    this.cScalePeer0 = const Color(0xff3939ff),
    this.cScalePeer1 = const Color(0xfff7f700),
    this.cScalePeer2 = const Color(0xffb5ff20),
    this.cScalePeer3 = const Color(0xff9c39ff),
    this.cScalePeer4 = const Color(0xffff39ff),
    this.cScalePeer5 = const Color(0xffff399c),
    this.cScalePeer6 = const Color(0xffff3939),
    this.cScalePeer7 = const Color(0xffff9c39),
    this.cScalePeer8 = const Color(0xff9cff39),
    this.cScalePeer9 = const Color(0xff39ff9c),
    this.cScalePeer10 = const Color(0xff39ffff),
    this.cScalePeer11 = const Color(0xff399cff),
    this.pie1 = const Color(0xffececff),
    this.pie2 = const Color(0xffffffde),
    this.pie3 = const Color(0xffb9ff20),
    this.pie4 = const Color(0xffb9b9ff),
    this.pie5 = const Color(0xffffff45),
    this.pie6 = const Color(0xffd9ff86),
    this.pie7 = const Color(0xffff86ff),
    this.pie8 = const Color(0xff20ffff),
    this.pie9 = const Color(0xffff2020),
    this.pie10 = const Color(0xffff20ff),
    this.pie11 = const Color(0xff20ff90),
    this.pie12 = const Color(0xffff5353),
    this.pieStrokeColor = const Color(0xff000000),
    this.pieOuterStrokeColor = const Color(0xff000000),
    this.pieSectionTextColor = const Color(0xff333333),
    this.pieLegendTextColor = const Color(0xff000000),
    this.pieTitleTextColor = const Color(0xff000000),
    // mermaid.js theme-default darkens `git0..7` twice (updateColors runs in
    // the constructor and again after the overrides), so the rendered colours
    // are primaryColor/secondaryColor/... darkened by 50, e.g. git0
    // hsl(240, 100%, 46.27%). Read from mermaid.js 11.17.2 SVG output.
    this.git0 = const Color(0xff0000ec),
    this.git1 = const Color(0xffdede00),
    this.git2 = const Color(0xff9dec00),
    this.git3 = const Color(0xff0076ec),
    this.git4 = const Color(0xff00ecec),
    this.git5 = const Color(0xff00ec76),
    this.git6 = const Color(0xffec00ec),
    this.git7 = const Color(0xffec0000),
    this.gitInv0 = const Color(0xff131300),
    this.gitInv1 = const Color(0xff0000a1),
    this.gitInv2 = const Color(0xff310093),
    this.gitInv3 = const Color(0xff934900),
    this.gitInv4 = const Color(0xff930000),
    this.gitInv5 = const Color(0xff930049),
    this.gitInv6 = const Color(0xff009300),
    this.gitInv7 = const Color(0xff009393),
    this.gitBranchLabel0 = const Color(0xffffffff),
    this.gitBranchLabel1 = const Color(0xff000000),
    this.gitBranchLabel2 = const Color(0xff000000),
    this.gitBranchLabel3 = const Color(0xffffffff),
    this.gitBranchLabel4 = const Color(0xff000000),
    this.gitBranchLabel5 = const Color(0xff000000),
    this.gitBranchLabel6 = const Color(0xff000000),
    this.gitBranchLabel7 = const Color(0xff000000),
    this.commitLabelColor = const Color(0xff000021),
    this.commitLabelBackground = const Color(0xffffffde),
    this.tagLabelColor = const Color(0xff131300),
    this.tagLabelBackground = const Color(0xffececff),
    this.tagLabelBorder = const Color(0xffc7c7f1),
    this.actorBkg = const Color(0xffececff),
    this.actorBorder = const Color(0xff9370db),
    this.actorTextColor = const Color(0xff000000),
    this.actorLineColor = const Color(0xff9370db),
    this.signalColor = const Color(0xff333333),
    this.signalTextColor = const Color(0xff333333),
    this.labelBoxBkgColor = const Color(0xffececff),
    this.labelBoxBorderColor = const Color(0xff9370db),
    this.labelTextColor = const Color(0xff000000),
    this.loopTextColor = const Color(0xff000000),
    this.noteBkgColor = const Color(0xfffff5ad),
    this.noteBorderColor = const Color(0xffaaaa33),
    this.noteTextColor = const Color(0xff000000),
    this.activationBkgColor = const Color(0xfff4f4f4),
    this.activationBorderColor = const Color(0xff666666),
    this.fillType0 = const Color(0xffececff),
    this.fillType1 = const Color(0xffffffde),
    this.fillType2 = const Color(0xffffecfe),
    this.fillType3 = const Color(0xffdeffe0),
    this.fillType4 = const Color(0xffecfffe),
    this.fillType5 = const Color(0xffffdee0),
    this.fillType6 = const Color(0xffffefec),
    this.fillType7 = const Color(0xffdefbff),
    this.quadrant1Fill = const Color(0xffececff),
    this.quadrant2Fill = const Color(0xfff1f1ff),
    this.quadrant3Fill = const Color(0xfff6f6ff),
    this.quadrant4Fill = const Color(0xfffbfbff),
    this.quadrant1TextFill = const Color(0xff131300),
    this.quadrant2TextFill = const Color(0xff0e0e00),
    this.quadrant3TextFill = const Color(0xff090900),
    this.quadrant4TextFill = const Color(0xff040400),
    this.quadrantPointFill = const Color(0xffb9b9ff),
    this.quadrantPointTextFill = const Color(0xff131300),
    this.quadrantXAxisTextFill = const Color(0xff131300),
    this.quadrantYAxisTextFill = const Color(0xff131300),
    this.quadrantInternalBorderStrokeFill = const Color(0xffc7c7f1),
    this.quadrantExternalBorderStrokeFill = const Color(0xffc7c7f1),
    this.quadrantTitleFill = const Color(0xff131300),
    this.attributeBackgroundColorOdd = const Color(0xffffffff),
    this.attributeBackgroundColorEven = const Color(0xfff2f2f2),
    this.rowOdd = const Color(0xffffffff),
    this.rowEven = const Color(0xfff1f1ff),
    this.venn1 = const Color(0xff5353ff),
    this.venn2 = const Color(0xffffff45),
    this.venn3 = const Color(0xffb9ff20),
    this.venn4 = const Color(0xffff53ff),
    this.venn5 = const Color(0xff53ffff),
    this.venn6 = const Color(0xff45ff45),
    this.venn7 = const Color(0xffff5353),
    this.venn8 = const Color(0xff45ffff),
    this.vennTitleTextColor = const Color(0xff333333),
    this.vennSetTextColor = const Color(0xff333333),
    this.requirementBackground = const Color(0xffececff),
    this.requirementBorderColor = const Color(0xffc7c7f1),
    this.requirementTextColor = const Color(0xff131300),
    this.relationColor = const Color(0xff333333),
    this.relationLabelBackground = const Color(0xcce8e8e8),
    this.relationLabelColor = const Color(0xff000000),
    this.xyChartPlotColorPalette = _defaultXyChartPlotColorPalette,
    this.look = MermaidLook.classic,
    this.strokeWidth = 1,
    this.nodeRadius = 0,
    this.nodeShadow = false,
    this.borderColorArray = const [],
    this.bkgColorArray = const [],
    this.compositeBackground,
    this.compositeTitleBackground,
    this.compositeBorder,
    this.stateEdgeLabelBackground,
    this.erEdgeLabelBackground,
    this.requirementEdgeLabelBackground,
    this.textLineHeight,
  });

  /// Diagram background color (`background`).
  final Color background;
  /// Main fill color that upstream derives most node fills from
  /// (`primaryColor`).
  final Color primaryColor;
  /// Text color on [primaryColor] fills (`primaryTextColor`).
  final Color primaryTextColor;
  /// Border color derived from [primaryColor] (`primaryBorderColor`).
  final Color primaryBorderColor;
  /// Secondary fill color, for example railroad terminal fills
  /// (`secondaryColor`).
  final Color secondaryColor;
  /// Color of edges and connector lines (`lineColor`).
  final Color lineColor;
  /// Fill of edge arrowheads (`arrowheadColor`).
  final Color arrowheadColor;
  /// General text color, for example edge labels and diagram text
  /// (`textColor`).
  final Color textColor;
  /// Border color of flowchart, class, state and ER nodes (`nodeBorder`).
  final Color nodeBorder;
  /// Fill of flowchart, class, state and ER nodes (`mainBkg`).
  final Color mainBkg;
  /// Fill of flowchart subgraphs and other clusters (`clusterBkg`).
  final Color clusterBkg;
  /// Border color of flowchart subgraphs and other clusters (`clusterBorder`).
  final Color clusterBorder;
  /// Color of diagram and cluster titles (`titleColor`).
  final Color titleColor;
  /// Background behind edge labels (`edgeLabelBackground`).
  final Color edgeLabelBackground;
  /// CSS font family list for diagram text (`fontFamily`).
  final String fontFamily;
  /// Base font size in pixels (`fontSize`; upstream uses a CSS string such as
  /// `16px`).
  final double fontSize;

  // General ordinal color scale (mindmap, treemap, radar, timeline, etc.).
  /// Section color 0 of the color scale (`cScale0`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale0;
  /// Section color 1 of the color scale (`cScale1`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale1;
  /// Section color 2 of the color scale (`cScale2`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale2;
  /// Section color 3 of the color scale (`cScale3`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale3;
  /// Section color 4 of the color scale (`cScale4`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale4;
  /// Section color 5 of the color scale (`cScale5`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale5;
  /// Section color 6 of the color scale (`cScale6`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale6;
  /// Section color 7 of the color scale (`cScale7`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale7;
  /// Section color 8 of the color scale (`cScale8`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale8;
  /// Section color 9 of the color scale (`cScale9`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale9;
  /// Section color 10 of the color scale (`cScale10`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale10;
  /// Section color 11 of the color scale (`cScale11`): fills mindmap, timeline,
  /// kanban, treemap and radar sections.
  final Color cScale11;
  /// Inverse of section color 0 (`cScaleInv0`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv0;
  /// Inverse of section color 1 (`cScaleInv1`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv1;
  /// Inverse of section color 2 (`cScaleInv2`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv2;
  /// Inverse of section color 3 (`cScaleInv3`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv3;
  /// Inverse of section color 4 (`cScaleInv4`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv4;
  /// Inverse of section color 5 (`cScaleInv5`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv5;
  /// Inverse of section color 6 (`cScaleInv6`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv6;
  /// Inverse of section color 7 (`cScaleInv7`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv7;
  /// Inverse of section color 8 (`cScaleInv8`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv8;
  /// Inverse of section color 9 (`cScaleInv9`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv9;
  /// Inverse of section color 10 (`cScaleInv10`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv10;
  /// Inverse of section color 11 (`cScaleInv11`): edge and underline color of
  /// mindmap, timeline and kanban sections.
  final Color cScaleInv11;
  /// Text color on section color 0 (`cScaleLabel0`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel0;
  /// Text color on section color 1 (`cScaleLabel1`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel1;
  /// Text color on section color 2 (`cScaleLabel2`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel2;
  /// Text color on section color 3 (`cScaleLabel3`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel3;
  /// Text color on section color 4 (`cScaleLabel4`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel4;
  /// Text color on section color 5 (`cScaleLabel5`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel5;
  /// Text color on section color 6 (`cScaleLabel6`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel6;
  /// Text color on section color 7 (`cScaleLabel7`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel7;
  /// Text color on section color 8 (`cScaleLabel8`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel8;
  /// Text color on section color 9 (`cScaleLabel9`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel9;
  /// Text color on section color 10 (`cScaleLabel10`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel10;
  /// Text color on section color 11 (`cScaleLabel11`): labels of mindmap,
  /// timeline, kanban and treemap sections.
  final Color cScaleLabel11;
  /// Darker peer of section color 0 (`cScalePeer0`): border of treemap
  /// sections.
  final Color cScalePeer0;
  /// Darker peer of section color 1 (`cScalePeer1`): border of treemap
  /// sections.
  final Color cScalePeer1;
  /// Darker peer of section color 2 (`cScalePeer2`): border of treemap
  /// sections.
  final Color cScalePeer2;
  /// Darker peer of section color 3 (`cScalePeer3`): border of treemap
  /// sections.
  final Color cScalePeer3;
  /// Darker peer of section color 4 (`cScalePeer4`): border of treemap
  /// sections.
  final Color cScalePeer4;
  /// Darker peer of section color 5 (`cScalePeer5`): border of treemap
  /// sections.
  final Color cScalePeer5;
  /// Darker peer of section color 6 (`cScalePeer6`): border of treemap
  /// sections.
  final Color cScalePeer6;
  /// Darker peer of section color 7 (`cScalePeer7`): border of treemap
  /// sections.
  final Color cScalePeer7;
  /// Darker peer of section color 8 (`cScalePeer8`): border of treemap
  /// sections.
  final Color cScalePeer8;
  /// Darker peer of section color 9 (`cScalePeer9`): border of treemap
  /// sections.
  final Color cScalePeer9;
  /// Darker peer of section color 10 (`cScalePeer10`): border of treemap
  /// sections.
  final Color cScalePeer10;
  /// Darker peer of section color 11 (`cScalePeer11`): border of treemap
  /// sections.
  final Color cScalePeer11;

  // Pie chart palette and text/stroke colors.
  /// Fill of pie slice 1 (`pie1`); slices take the colors in order.
  final Color pie1;
  /// Fill of pie slice 2 (`pie2`); slices take the colors in order.
  final Color pie2;
  /// Fill of pie slice 3 (`pie3`); slices take the colors in order.
  final Color pie3;
  /// Fill of pie slice 4 (`pie4`); slices take the colors in order.
  final Color pie4;
  /// Fill of pie slice 5 (`pie5`); slices take the colors in order.
  final Color pie5;
  /// Fill of pie slice 6 (`pie6`); slices take the colors in order.
  final Color pie6;
  /// Fill of pie slice 7 (`pie7`); slices take the colors in order.
  final Color pie7;
  /// Fill of pie slice 8 (`pie8`); slices take the colors in order.
  final Color pie8;
  /// Fill of pie slice 9 (`pie9`); slices take the colors in order.
  final Color pie9;
  /// Fill of pie slice 10 (`pie10`); slices take the colors in order.
  final Color pie10;
  /// Fill of pie slice 11 (`pie11`); slices take the colors in order.
  final Color pie11;
  /// Fill of pie slice 12 (`pie12`); slices take the colors in order.
  final Color pie12;
  /// Border color of each pie slice (`pieStrokeColor`).
  final Color pieStrokeColor;
  /// Color of the outer circle around the pie (`pieOuterStrokeColor`).
  final Color pieOuterStrokeColor;
  /// Color of the percentage text on pie slices (`pieSectionTextColor`).
  final Color pieSectionTextColor;
  /// Color of the pie legend text (`pieLegendTextColor`).
  final Color pieLegendTextColor;
  /// Color of the pie title (`pieTitleTextColor`).
  final Color pieTitleTextColor;

  // Git graph branch/commit/tag colors.
  /// Color of git graph branch 0, its commits and lines (`git0`); branches
  /// cycle through 8 colors.
  final Color git0;
  /// Color of git graph branch 1, its commits and lines (`git1`); branches
  /// cycle through 8 colors.
  final Color git1;
  /// Color of git graph branch 2, its commits and lines (`git2`); branches
  /// cycle through 8 colors.
  final Color git2;
  /// Color of git graph branch 3, its commits and lines (`git3`); branches
  /// cycle through 8 colors.
  final Color git3;
  /// Color of git graph branch 4, its commits and lines (`git4`); branches
  /// cycle through 8 colors.
  final Color git4;
  /// Color of git graph branch 5, its commits and lines (`git5`); branches
  /// cycle through 8 colors.
  final Color git5;
  /// Color of git graph branch 6, its commits and lines (`git6`); branches
  /// cycle through 8 colors.
  final Color git6;
  /// Color of git graph branch 7, its commits and lines (`git7`); branches
  /// cycle through 8 colors.
  final Color git7;
  /// Highlight color of commits on git graph branch 0 (`gitInv0`).
  final Color gitInv0;
  /// Highlight color of commits on git graph branch 1 (`gitInv1`).
  final Color gitInv1;
  /// Highlight color of commits on git graph branch 2 (`gitInv2`).
  final Color gitInv2;
  /// Highlight color of commits on git graph branch 3 (`gitInv3`).
  final Color gitInv3;
  /// Highlight color of commits on git graph branch 4 (`gitInv4`).
  final Color gitInv4;
  /// Highlight color of commits on git graph branch 5 (`gitInv5`).
  final Color gitInv5;
  /// Highlight color of commits on git graph branch 6 (`gitInv6`).
  final Color gitInv6;
  /// Highlight color of commits on git graph branch 7 (`gitInv7`).
  final Color gitInv7;
  /// Text color of the git graph branch 0 label (`gitBranchLabel0`); also the
  /// mindmap, timeline and kanban root text.
  final Color gitBranchLabel0;
  /// Text color of the git graph branch 1 label (`gitBranchLabel1`).
  final Color gitBranchLabel1;
  /// Text color of the git graph branch 2 label (`gitBranchLabel2`).
  final Color gitBranchLabel2;
  /// Text color of the git graph branch 3 label (`gitBranchLabel3`).
  final Color gitBranchLabel3;
  /// Text color of the git graph branch 4 label (`gitBranchLabel4`).
  final Color gitBranchLabel4;
  /// Text color of the git graph branch 5 label (`gitBranchLabel5`).
  final Color gitBranchLabel5;
  /// Text color of the git graph branch 6 label (`gitBranchLabel6`).
  final Color gitBranchLabel6;
  /// Text color of the git graph branch 7 label (`gitBranchLabel7`).
  final Color gitBranchLabel7;
  /// Text color of git graph commit labels (`commitLabelColor`).
  final Color commitLabelColor;
  /// Background of git graph commit labels, drawn at 50% opacity
  /// (`commitLabelBackground`).
  final Color commitLabelBackground;
  /// Text color of git graph tag labels (`tagLabelColor`).
  final Color tagLabelColor;
  /// Fill of git graph tag labels (`tagLabelBackground`).
  final Color tagLabelBackground;
  /// Border color of git graph tag labels (`tagLabelBorder`).
  final Color tagLabelBorder;

  // Sequence diagram actor/signal/note/activation colors.
  /// Fill of sequence diagram actor boxes (`actorBkg`).
  final Color actorBkg;
  /// Border color of sequence diagram actor boxes (`actorBorder`).
  final Color actorBorder;
  /// Text color of sequence diagram actor names (`actorTextColor`).
  final Color actorTextColor;
  /// Color of the sequence diagram actor lifelines (`actorLineColor`).
  final Color actorLineColor;
  /// Color of sequence diagram message lines and arrowheads (`signalColor`).
  final Color signalColor;
  /// Text color of sequence diagram message labels (`signalTextColor`).
  final Color signalTextColor;
  /// Fill of the label box of sequence diagram loop, alt and opt blocks
  /// (`labelBoxBkgColor`).
  final Color labelBoxBkgColor;
  /// Border color of sequence diagram block label boxes and the dashed block
  /// lines (`labelBoxBorderColor`).
  final Color labelBoxBorderColor;
  /// Text color in sequence diagram block label boxes (`labelTextColor`).
  final Color labelTextColor;
  /// Color of the condition text of sequence diagram blocks (`loopTextColor`).
  final Color loopTextColor;
  /// Fill of notes in sequence, state and class diagrams (`noteBkgColor`).
  final Color noteBkgColor;
  /// Border color of notes in sequence, state and class diagrams
  /// (`noteBorderColor`).
  final Color noteBorderColor;
  /// Text color of notes in sequence, state and class diagrams
  /// (`noteTextColor`).
  final Color noteTextColor;
  /// Fill of sequence diagram activation bars (`activationBkgColor`).
  final Color activationBkgColor;
  /// Border color of sequence diagram activation bars
  /// (`activationBorderColor`).
  final Color activationBorderColor;

  // User-journey section fill colors.
  /// Fill of user journey section 0 and its tasks (`fillType0`); sections cycle
  /// through 8 colors.
  final Color fillType0;
  /// Fill of user journey section 1 and its tasks (`fillType1`); sections cycle
  /// through 8 colors.
  final Color fillType1;
  /// Fill of user journey section 2 and its tasks (`fillType2`); sections cycle
  /// through 8 colors.
  final Color fillType2;
  /// Fill of user journey section 3 and its tasks (`fillType3`); sections cycle
  /// through 8 colors.
  final Color fillType3;
  /// Fill of user journey section 4 and its tasks (`fillType4`); sections cycle
  /// through 8 colors.
  final Color fillType4;
  /// Fill of user journey section 5 and its tasks (`fillType5`); sections cycle
  /// through 8 colors.
  final Color fillType5;
  /// Fill of user journey section 6 and its tasks (`fillType6`); sections cycle
  /// through 8 colors.
  final Color fillType6;
  /// Fill of user journey section 7 and its tasks (`fillType7`); sections cycle
  /// through 8 colors.
  final Color fillType7;

  // Quadrant chart fills and axis/point/title text colors.
  /// Fill of quadrant 1 (top-right) of a quadrant chart (`quadrant1Fill`).
  final Color quadrant1Fill;
  /// Fill of quadrant 2 (top-left) of a quadrant chart (`quadrant2Fill`).
  final Color quadrant2Fill;
  /// Fill of quadrant 3 (bottom-left) of a quadrant chart (`quadrant3Fill`).
  final Color quadrant3Fill;
  /// Fill of quadrant 4 (bottom-right) of a quadrant chart (`quadrant4Fill`).
  final Color quadrant4Fill;
  /// Text color of the quadrant 1 (top-right) label of a quadrant chart
  /// (`quadrant1TextFill`).
  final Color quadrant1TextFill;
  /// Text color of the quadrant 2 (top-left) label of a quadrant chart
  /// (`quadrant2TextFill`).
  final Color quadrant2TextFill;
  /// Text color of the quadrant 3 (bottom-left) label of a quadrant chart
  /// (`quadrant3TextFill`).
  final Color quadrant3TextFill;
  /// Text color of the quadrant 4 (bottom-right) label of a quadrant chart
  /// (`quadrant4TextFill`).
  final Color quadrant4TextFill;
  /// Fill of quadrant chart points without their own color
  /// (`quadrantPointFill`).
  final Color quadrantPointFill;
  /// Text color of quadrant chart point labels (`quadrantPointTextFill`).
  final Color quadrantPointTextFill;
  /// Text color of the quadrant chart x-axis labels (`quadrantXAxisTextFill`).
  final Color quadrantXAxisTextFill;
  /// Text color of the quadrant chart y-axis labels (`quadrantYAxisTextFill`).
  final Color quadrantYAxisTextFill;
  /// Color of the quadrant chart lines between the quadrants
  /// (`quadrantInternalBorderStrokeFill`).
  final Color quadrantInternalBorderStrokeFill;
  /// Color of the quadrant chart outer border
  /// (`quadrantExternalBorderStrokeFill`).
  final Color quadrantExternalBorderStrokeFill;
  /// Color of the quadrant chart title (`quadrantTitleFill`).
  final Color quadrantTitleFill;

  // Entity-relationship attribute/row background colors.
  /// Legacy ER attribute row fill for odd rows (`attributeBackgroundColorOdd`).
  /// Not read by any renderer; ER rows use [rowOdd].
  final Color attributeBackgroundColorOdd;
  /// Legacy ER attribute row fill for even rows
  /// (`attributeBackgroundColorEven`). Not read by any renderer; ER rows use
  /// [rowEven].
  final Color attributeBackgroundColorEven;
  /// Fill of odd attribute rows in ER diagram entities (`rowOdd`).
  final Color rowOdd;
  /// Fill of even attribute rows in ER diagram entities (`rowEven`).
  final Color rowEven;

  // Venn diagram set fills and text colors.
  /// Fill of venn diagram set 1 (`venn1`); sets take the colors in order.
  final Color venn1;
  /// Fill of venn diagram set 2 (`venn2`); sets take the colors in order.
  final Color venn2;
  /// Fill of venn diagram set 3 (`venn3`); sets take the colors in order.
  final Color venn3;
  /// Fill of venn diagram set 4 (`venn4`); sets take the colors in order.
  final Color venn4;
  /// Fill of venn diagram set 5 (`venn5`); sets take the colors in order.
  final Color venn5;
  /// Fill of venn diagram set 6 (`venn6`); sets take the colors in order.
  final Color venn6;
  /// Fill of venn diagram set 7 (`venn7`); sets take the colors in order.
  final Color venn7;
  /// Fill of venn diagram set 8 (`venn8`); sets take the colors in order.
  final Color venn8;
  /// Color of the venn diagram title (`vennTitleTextColor`).
  final Color vennTitleTextColor;
  /// Text color of venn diagram set labels (`vennSetTextColor`).
  final Color vennSetTextColor;

  // Requirement diagram fill/border/text and relation colors.
  /// Fill of requirement diagram boxes (`requirementBackground`).
  final Color requirementBackground;
  /// Border color of requirement diagram boxes (`requirementBorderColor`).
  final Color requirementBorderColor;
  /// Text color in requirement diagram boxes (`requirementTextColor`).
  final Color requirementTextColor;
  /// Color of requirement diagram relation lines and arrowheads
  /// (`relationColor`).
  final Color relationColor;
  /// Background of requirement diagram relation labels
  /// (`relationLabelBackground`).
  final Color relationLabelBackground;
  /// Text color of requirement diagram relation labels (`relationLabelColor`).
  final Color relationLabelColor;

  /// xychart plot (bar/line) ordinal palette; upstream
  /// `xyChart.plotColorPalette`.
  final List<Color> xyChartPlotColorPalette;

  /// The visual look (upstream `look`): [MermaidLook.neo] is the mermaid.js
  /// 12 default for flowchart, class, ER, requirement, sequence, state and
  /// venn diagrams. `handDrawn` is applied to the finished scene and is not
  /// part of the theme.
  final MermaidLook look;

  /// Node border width (upstream `strokeWidth`; `redux-color` uses 2).
  final double strokeWidth;

  /// Node corner radius under [MermaidLook.neo] (upstream `radius`). 0 keeps
  /// each diagram's own radius.
  final double nodeRadius;

  /// Whether nodes cast a drop shadow (upstream `nodeShadow`).
  final bool nodeShadow;

  /// Per-item border and background palettes (upstream `borderColorArray` /
  /// `bkgColorArray`): `redux-color` gives each subgraph, class, entity,
  /// actor, composite state and venn set the next colour. Empty for the
  /// classic themes.
  final List<Color> borderColorArray;
  /// Per-item fills that pair with [borderColorArray] (upstream
  /// `bkgColorArray`). Empty for the classic themes.
  final List<Color> bkgColorArray;

  /// State diagram composite body, title band and outline (upstream
  /// `compositeBackground`, `compositeTitleBackground`, `compositeBorder`).
  /// Null keeps each diagram's classic colour.
  final Color? compositeBackground;
  /// Fill of the state diagram composite title band
  /// (`compositeTitleBackground`). Null keeps the classic colour.
  final Color? compositeTitleBackground;
  /// Outline of state diagram composite states (`compositeBorder`). Null keeps
  /// the classic colour.
  final Color? compositeBorder;

  /// Edge label backgrounds of state, ER and requirement diagrams in
  /// `redux-color` (`#FFFFFF`; flowchart labels use [edgeLabelBackground]).
  /// Null keeps each diagram's classic colour.
  final Color? stateEdgeLabelBackground;
  /// Background of ER diagram relation labels (`erEdgeLabelBackground`). Null
  /// falls back to [mainBkg].
  final Color? erEdgeLabelBackground;
  /// Background of requirement diagram edge labels in `redux-color`
  /// (`requirementEdgeLabelBackground`). Null keeps the classic colour.
  final Color? requirementEdgeLabelBackground;

  /// Line height of label text as a multiple of the font size (`redux-color`
  /// labels use CSS `line-height: 1.5`). Null keeps the measurer's default.
  final double? textLineHeight;

  /// Whether this theme colours items from [borderColorArray].
  bool get hasItemPalette => borderColorArray.isNotEmpty;

  // --- Convenience list views over the indexed palette fields. ---
  /// The 12 [cScale0]..[cScale11] section colors as a list.
  List<Color> get cScale => [cScale0, cScale1, cScale2, cScale3, cScale4, cScale5, cScale6, cScale7, cScale8, cScale9, cScale10, cScale11];
  /// The 12 [cScaleInv0]..[cScaleInv11] colors as a list.
  List<Color> get cScaleInv => [cScaleInv0, cScaleInv1, cScaleInv2, cScaleInv3, cScaleInv4, cScaleInv5, cScaleInv6, cScaleInv7, cScaleInv8, cScaleInv9, cScaleInv10, cScaleInv11];
  /// The 12 [cScaleLabel0]..[cScaleLabel11] colors as a list.
  List<Color> get cScaleLabel => [cScaleLabel0, cScaleLabel1, cScaleLabel2, cScaleLabel3, cScaleLabel4, cScaleLabel5, cScaleLabel6, cScaleLabel7, cScaleLabel8, cScaleLabel9, cScaleLabel10, cScaleLabel11];
  /// The 12 [cScalePeer0]..[cScalePeer11] colors as a list.
  List<Color> get cScalePeer => [cScalePeer0, cScalePeer1, cScalePeer2, cScalePeer3, cScalePeer4, cScalePeer5, cScalePeer6, cScalePeer7, cScalePeer8, cScalePeer9, cScalePeer10, cScalePeer11];
  /// The 12 [pie1]..[pie12] slice colors as a list.
  List<Color> get pie => [pie1, pie2, pie3, pie4, pie5, pie6, pie7, pie8, pie9, pie10, pie11, pie12];
  /// The 8 [git0]..[git7] branch colors as a list.
  List<Color> get git => [git0, git1, git2, git3, git4, git5, git6, git7];
  /// The 8 [gitInv0]..[gitInv7] highlight colors as a list.
  List<Color> get gitInv => [gitInv0, gitInv1, gitInv2, gitInv3, gitInv4, gitInv5, gitInv6, gitInv7];
  /// The 8 [gitBranchLabel0]..[gitBranchLabel7] label colors as a list.
  List<Color> get gitBranchLabel => [gitBranchLabel0, gitBranchLabel1, gitBranchLabel2, gitBranchLabel3, gitBranchLabel4, gitBranchLabel5, gitBranchLabel6, gitBranchLabel7];
  /// The 8 [fillType0]..[fillType7] section fills as a list.
  List<Color> get fillType => [fillType0, fillType1, fillType2, fillType3, fillType4, fillType5, fillType6, fillType7];
  /// The 8 [venn1]..[venn8] set fills as a list.
  List<Color> get venn => [venn1, venn2, venn3, venn4, venn5, venn6, venn7, venn8];

  /// A copy of this theme with the given base values replaced.
  ///
  /// Only the sixteen constructor-required base fields are settable here. Every
  /// other palette (`cScale*`, `pie*`, `git*`, `fillType*`, `quadrant*`,
  /// `venn*`, `xyChartPlotColorPalette`, the sequence and requirement colors,
  /// ...) is carried over from this theme unchanged — including palettes that a
  /// named theme customized. A null argument keeps the current value.
  MermaidTheme copyWith({
    Color? background,
    Color? primaryColor,
    Color? primaryTextColor,
    Color? primaryBorderColor,
    Color? secondaryColor,
    Color? lineColor,
    Color? arrowheadColor,
    Color? textColor,
    Color? nodeBorder,
    Color? mainBkg,
    Color? clusterBkg,
    Color? clusterBorder,
    Color? titleColor,
    Color? edgeLabelBackground,
    String? fontFamily,
    double? fontSize,
    MermaidLook? look,
  }) =>
      MermaidTheme(
        background: background ?? this.background,
        primaryColor: primaryColor ?? this.primaryColor,
        primaryTextColor: primaryTextColor ?? this.primaryTextColor,
        primaryBorderColor: primaryBorderColor ?? this.primaryBorderColor,
        secondaryColor: secondaryColor ?? this.secondaryColor,
        lineColor: lineColor ?? this.lineColor,
        arrowheadColor: arrowheadColor ?? this.arrowheadColor,
        textColor: textColor ?? this.textColor,
        nodeBorder: nodeBorder ?? this.nodeBorder,
        mainBkg: mainBkg ?? this.mainBkg,
        clusterBkg: clusterBkg ?? this.clusterBkg,
        clusterBorder: clusterBorder ?? this.clusterBorder,
        titleColor: titleColor ?? this.titleColor,
        edgeLabelBackground: edgeLabelBackground ?? this.edgeLabelBackground,
        fontFamily: fontFamily ?? this.fontFamily,
        fontSize: fontSize ?? this.fontSize,
        cScale0: cScale0,
        cScale1: cScale1,
        cScale2: cScale2,
        cScale3: cScale3,
        cScale4: cScale4,
        cScale5: cScale5,
        cScale6: cScale6,
        cScale7: cScale7,
        cScale8: cScale8,
        cScale9: cScale9,
        cScale10: cScale10,
        cScale11: cScale11,
        cScaleInv0: cScaleInv0,
        cScaleInv1: cScaleInv1,
        cScaleInv2: cScaleInv2,
        cScaleInv3: cScaleInv3,
        cScaleInv4: cScaleInv4,
        cScaleInv5: cScaleInv5,
        cScaleInv6: cScaleInv6,
        cScaleInv7: cScaleInv7,
        cScaleInv8: cScaleInv8,
        cScaleInv9: cScaleInv9,
        cScaleInv10: cScaleInv10,
        cScaleInv11: cScaleInv11,
        cScaleLabel0: cScaleLabel0,
        cScaleLabel1: cScaleLabel1,
        cScaleLabel2: cScaleLabel2,
        cScaleLabel3: cScaleLabel3,
        cScaleLabel4: cScaleLabel4,
        cScaleLabel5: cScaleLabel5,
        cScaleLabel6: cScaleLabel6,
        cScaleLabel7: cScaleLabel7,
        cScaleLabel8: cScaleLabel8,
        cScaleLabel9: cScaleLabel9,
        cScaleLabel10: cScaleLabel10,
        cScaleLabel11: cScaleLabel11,
        cScalePeer0: cScalePeer0,
        cScalePeer1: cScalePeer1,
        cScalePeer2: cScalePeer2,
        cScalePeer3: cScalePeer3,
        cScalePeer4: cScalePeer4,
        cScalePeer5: cScalePeer5,
        cScalePeer6: cScalePeer6,
        cScalePeer7: cScalePeer7,
        cScalePeer8: cScalePeer8,
        cScalePeer9: cScalePeer9,
        cScalePeer10: cScalePeer10,
        cScalePeer11: cScalePeer11,
        pie1: pie1,
        pie2: pie2,
        pie3: pie3,
        pie4: pie4,
        pie5: pie5,
        pie6: pie6,
        pie7: pie7,
        pie8: pie8,
        pie9: pie9,
        pie10: pie10,
        pie11: pie11,
        pie12: pie12,
        pieStrokeColor: pieStrokeColor,
        pieOuterStrokeColor: pieOuterStrokeColor,
        pieSectionTextColor: pieSectionTextColor,
        pieLegendTextColor: pieLegendTextColor,
        pieTitleTextColor: pieTitleTextColor,
        git0: git0,
        git1: git1,
        git2: git2,
        git3: git3,
        git4: git4,
        git5: git5,
        git6: git6,
        git7: git7,
        gitInv0: gitInv0,
        gitInv1: gitInv1,
        gitInv2: gitInv2,
        gitInv3: gitInv3,
        gitInv4: gitInv4,
        gitInv5: gitInv5,
        gitInv6: gitInv6,
        gitInv7: gitInv7,
        gitBranchLabel0: gitBranchLabel0,
        gitBranchLabel1: gitBranchLabel1,
        gitBranchLabel2: gitBranchLabel2,
        gitBranchLabel3: gitBranchLabel3,
        gitBranchLabel4: gitBranchLabel4,
        gitBranchLabel5: gitBranchLabel5,
        gitBranchLabel6: gitBranchLabel6,
        gitBranchLabel7: gitBranchLabel7,
        commitLabelColor: commitLabelColor,
        commitLabelBackground: commitLabelBackground,
        tagLabelColor: tagLabelColor,
        tagLabelBackground: tagLabelBackground,
        tagLabelBorder: tagLabelBorder,
        actorBkg: actorBkg,
        actorBorder: actorBorder,
        actorTextColor: actorTextColor,
        actorLineColor: actorLineColor,
        signalColor: signalColor,
        signalTextColor: signalTextColor,
        labelBoxBkgColor: labelBoxBkgColor,
        labelBoxBorderColor: labelBoxBorderColor,
        labelTextColor: labelTextColor,
        loopTextColor: loopTextColor,
        noteBkgColor: noteBkgColor,
        noteBorderColor: noteBorderColor,
        noteTextColor: noteTextColor,
        activationBkgColor: activationBkgColor,
        activationBorderColor: activationBorderColor,
        fillType0: fillType0,
        fillType1: fillType1,
        fillType2: fillType2,
        fillType3: fillType3,
        fillType4: fillType4,
        fillType5: fillType5,
        fillType6: fillType6,
        fillType7: fillType7,
        quadrant1Fill: quadrant1Fill,
        quadrant2Fill: quadrant2Fill,
        quadrant3Fill: quadrant3Fill,
        quadrant4Fill: quadrant4Fill,
        quadrant1TextFill: quadrant1TextFill,
        quadrant2TextFill: quadrant2TextFill,
        quadrant3TextFill: quadrant3TextFill,
        quadrant4TextFill: quadrant4TextFill,
        quadrantPointFill: quadrantPointFill,
        quadrantPointTextFill: quadrantPointTextFill,
        quadrantXAxisTextFill: quadrantXAxisTextFill,
        quadrantYAxisTextFill: quadrantYAxisTextFill,
        quadrantInternalBorderStrokeFill: quadrantInternalBorderStrokeFill,
        quadrantExternalBorderStrokeFill: quadrantExternalBorderStrokeFill,
        quadrantTitleFill: quadrantTitleFill,
        attributeBackgroundColorOdd: attributeBackgroundColorOdd,
        attributeBackgroundColorEven: attributeBackgroundColorEven,
        rowOdd: rowOdd,
        rowEven: rowEven,
        venn1: venn1,
        venn2: venn2,
        venn3: venn3,
        venn4: venn4,
        venn5: venn5,
        venn6: venn6,
        venn7: venn7,
        venn8: venn8,
        vennTitleTextColor: vennTitleTextColor,
        vennSetTextColor: vennSetTextColor,
        requirementBackground: requirementBackground,
        requirementBorderColor: requirementBorderColor,
        requirementTextColor: requirementTextColor,
        relationColor: relationColor,
        relationLabelBackground: relationLabelBackground,
        relationLabelColor: relationLabelColor,
        xyChartPlotColorPalette: xyChartPlotColorPalette,
        look: look ?? this.look,
        strokeWidth: strokeWidth,
        nodeRadius: nodeRadius,
        nodeShadow: nodeShadow,
        borderColorArray: borderColorArray,
        bkgColorArray: bkgColorArray,
        compositeBackground: compositeBackground,
        compositeTitleBackground: compositeTitleBackground,
        compositeBorder: compositeBorder,
        stateEdgeLabelBackground: stateEdgeLabelBackground,
        erEdgeLabelBackground: erEdgeLabelBackground,
        requirementEdgeLabelBackground: requirementEdgeLabelBackground,
        textLineHeight: textLineHeight,
      );

  List<Object> get _equalityValues => [
        background,
        primaryColor,
        primaryTextColor,
        primaryBorderColor,
        secondaryColor,
        lineColor,
        arrowheadColor,
        textColor,
        nodeBorder,
        mainBkg,
        clusterBkg,
        clusterBorder,
        titleColor,
        edgeLabelBackground,
        fontFamily,
        fontSize,
        ...cScale,
        ...cScaleInv,
        ...cScaleLabel,
        ...cScalePeer,
        ...pie,
        pieStrokeColor,
        pieOuterStrokeColor,
        pieSectionTextColor,
        pieLegendTextColor,
        pieTitleTextColor,
        ...git,
        ...gitInv,
        ...gitBranchLabel,
        commitLabelColor,
        commitLabelBackground,
        tagLabelColor,
        tagLabelBackground,
        tagLabelBorder,
        actorBkg,
        actorBorder,
        actorTextColor,
        actorLineColor,
        signalColor,
        signalTextColor,
        labelBoxBkgColor,
        labelBoxBorderColor,
        labelTextColor,
        loopTextColor,
        noteBkgColor,
        noteBorderColor,
        noteTextColor,
        activationBkgColor,
        activationBorderColor,
        ...fillType,
        quadrant1Fill,
        quadrant2Fill,
        quadrant3Fill,
        quadrant4Fill,
        quadrant1TextFill,
        quadrant2TextFill,
        quadrant3TextFill,
        quadrant4TextFill,
        quadrantPointFill,
        quadrantPointTextFill,
        quadrantXAxisTextFill,
        quadrantYAxisTextFill,
        quadrantInternalBorderStrokeFill,
        quadrantExternalBorderStrokeFill,
        quadrantTitleFill,
        attributeBackgroundColorOdd,
        attributeBackgroundColorEven,
        rowOdd,
        rowEven,
        ...venn,
        vennTitleTextColor,
        vennSetTextColor,
        requirementBackground,
        requirementBorderColor,
        requirementTextColor,
        relationColor,
        relationLabelBackground,
        relationLabelColor,
        ...xyChartPlotColorPalette,
        look,
        strokeWidth,
        nodeRadius,
        nodeShadow,
        borderColorArray.length,
        ...borderColorArray,
        ...bkgColorArray,
        ?compositeBackground,
        ?compositeTitleBackground,
        ?compositeBorder,
        ?stateEdgeLabelBackground,
        ?erEdgeLabelBackground,
        ?requirementEdgeLabelBackground,
        ?textLineHeight,
      ];

  /// Two themes are equal when every palette value matches, not just the base
  /// colors. Building the comparison lists is O(number of fields), so the
  /// common `theme == theme` case short-circuits on identity — Flutter
  /// compares themes on every widget update.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MermaidTheme &&
          _sameValues(other._equalityValues, _equalityValues);

  @override
  int get hashCode => _themeHashCodes[this] ??= Object.hashAll(_equalityValues);

  /// Values from upstream theme-default.js.
  static const MermaidTheme defaultTheme = MermaidTheme(
    background: Color(0xffffffff),
    primaryColor: Color(0xffececff),
    primaryTextColor: Color(0xff131300),
    primaryBorderColor: Color(0xff9370db),
    secondaryColor: Color(0xffffffde),
    lineColor: Color(0xff333333),
    arrowheadColor: Color(0xff333333),
    textColor: Color(0xff333333),
    nodeBorder: Color(0xff9370db),
    mainBkg: Color(0xffececff),
    clusterBkg: Color(0xffffffde),
    clusterBorder: Color(0xffaaaa33),
    titleColor: Color(0xff333333),
    edgeLabelBackground: Color(0xcce8e8e8),
    fontFamily: '"trebuchet ms", verdana, arial, sans-serif',
    fontSize: 16,
  );

  /// Values from upstream theme-dark.js (approximate core subset). Like
  /// upstream, the dark theme paints no background of its own.
  static const MermaidTheme darkTheme = MermaidTheme(
    xyChartPlotColorPalette: _darkXyChartPlotColorPalette,
    background: Color(0x00000000),
    primaryColor: Color(0xff1f2020),
    primaryTextColor: Color(0xffe0dfdf),
    primaryBorderColor: Color(0xff81b1db),
    secondaryColor: Color(0xff182028),
    lineColor: Color(0xffd3d3d3),
    arrowheadColor: Color(0xffd3d3d3),
    textColor: Color(0xffcccccc),
    nodeBorder: Color(0xff81b1db),
    mainBkg: Color(0xff1f2020),
    clusterBkg: Color(0xff182028),
    clusterBorder: Color(0xff7c0000),
    titleColor: Color(0xfff9fffe),
    edgeLabelBackground: Color(0xff5a5a5a),
    fontFamily: '"trebuchet ms", verdana, arial, sans-serif',
    fontSize: 16,
    cScale0: Color(0xff1f2020),
    cScale1: Color(0xff0b0000),
    cScale2: Color(0xff4d1037),
    cScale3: Color(0xff3f5258),
    cScale4: Color(0xff4f2f1b),
    cScale5: Color(0xff6e0a0a),
    cScale6: Color(0xff3b0048),
    cScale7: Color(0xff995a01),
    cScale8: Color(0xff154706),
    cScale9: Color(0xff161722),
    cScale10: Color(0xff00296f),
    cScale11: Color(0xff01629c),
    cScaleInv0: Color(0xffe0dfdf),
    cScaleInv1: Color(0xfff4ffff),
    cScaleInv2: Color(0xffb2efc8),
    cScaleInv3: Color(0xffc0ada7),
    cScaleInv4: Color(0xffb0d0e4),
    cScaleInv5: Color(0xff91f5f5),
    cScaleInv6: Color(0xffc4ffb7),
    cScaleInv7: Color(0xff66a5fe),
    cScaleInv8: Color(0xffeab8f9),
    cScaleInv9: Color(0xffe9e8dd),
    cScaleInv10: Color(0xffffd690),
    cScaleInv11: Color(0xfffe9d63),
    cScaleLabel0: Color(0xffd3d3d3),
    cScaleLabel1: Color(0xffd3d3d3),
    cScaleLabel2: Color(0xffd3d3d3),
    cScaleLabel3: Color(0xffd3d3d3),
    cScaleLabel4: Color(0xffd3d3d3),
    cScaleLabel5: Color(0xffd3d3d3),
    cScaleLabel6: Color(0xffd3d3d3),
    cScaleLabel7: Color(0xffd3d3d3),
    cScaleLabel8: Color(0xffd3d3d3),
    cScaleLabel9: Color(0xffd3d3d3),
    cScaleLabel10: Color(0xffd3d3d3),
    cScaleLabel11: Color(0xffd3d3d3),
    cScalePeer0: Color(0xff383a3a),
    cScalePeer1: Color(0xff3e0000),
    cScalePeer2: Color(0xff771955),
    cScalePeer3: Color(0xff546e76),
    cScalePeer4: Color(0xff754628),
    cScalePeer5: Color(0xff9d0e0e),
    cScalePeer6: Color(0xff65007b),
    cScalePeer7: Color(0xffcc7801),
    cScalePeer8: Color(0xff23760a),
    cScalePeer9: Color(0xff2a2c41),
    cScalePeer10: Color(0xff003ca2),
    cScalePeer11: Color(0xff0182cf),
    pie1: Color(0xff0b0000),
    pie2: Color(0xff4d1037),
    pie3: Color(0xff3f5258),
    pie4: Color(0xff4f2f1b),
    pie5: Color(0xff6e0a0a),
    pie6: Color(0xff3b0048),
    pie7: Color(0xff995a01),
    pie8: Color(0xff154706),
    pie9: Color(0xff161722),
    pie10: Color(0xff00296f),
    pie11: Color(0xff01629c),
    pie12: Color(0xff1f2020),
    pieStrokeColor: Color(0xff000000),
    pieOuterStrokeColor: Color(0xff000000),
    pieSectionTextColor: Color(0xffcccccc),
    pieLegendTextColor: Color(0xffd3d3d3),
    pieTitleTextColor: Color(0xffd3d3d3),
    git0: Color(0xff797d7d),
    git1: Color(0xffa12273),
    git2: Color(0xff6a8993),
    git3: Color(0xff9b5c35),
    git4: Color(0xffcb1313),
    git5: Color(0xff65007b),
    git6: Color(0xffcc7801),
    git7: Color(0xff31a50e),
    gitInv0: Color(0xff868282),
    gitInv1: Color(0xff5edd8c),
    gitInv2: Color(0xff95766c),
    gitInv3: Color(0xff64a3ca),
    gitInv4: Color(0xff34eded),
    gitInv5: Color(0xff9aff84),
    gitInv6: Color(0xff3387fe),
    gitInv7: Color(0xffce5af1),
    gitBranchLabel0: Color(0xff2c2c2c),
    gitBranchLabel1: Color(0xffd3d3d3),
    gitBranchLabel2: Color(0xffd3d3d3),
    gitBranchLabel3: Color(0xff2c2c2c),
    gitBranchLabel4: Color(0xffd3d3d3),
    gitBranchLabel5: Color(0xffd3d3d3),
    gitBranchLabel6: Color(0xffd3d3d3),
    gitBranchLabel7: Color(0xffd3d3d3),
    commitLabelColor: Color(0xffb8b6b6),
    commitLabelBackground: Color(0xff474949),
    tagLabelColor: Color(0xffe0dfdf),
    tagLabelBackground: Color(0xff1f2020),
    tagLabelBorder: Color(0xffcccccc),
    actorBkg: Color(0xff1f2020),
    actorBorder: Color(0xffcccccc),
    actorTextColor: Color(0xffd3d3d3),
    actorLineColor: Color(0xffcccccc),
    signalColor: Color(0xffd3d3d3),
    signalTextColor: Color(0xffd3d3d3),
    labelBoxBkgColor: Color(0xff1f2020),
    labelBoxBorderColor: Color(0xffcccccc),
    labelTextColor: Color(0xffd3d3d3),
    loopTextColor: Color(0xffd3d3d3),
    noteBkgColor: Color(0xff474949),
    noteBorderColor: Color(0xff2f2f2f),
    noteTextColor: Color(0xffb8b6b6),
    activationBkgColor: Color(0xff474949),
    activationBorderColor: Color(0xffcccccc),
    fillType0: Color(0xff1f2020),
    fillType1: Color(0xff474949),
    fillType2: Color(0xff1f1f20),
    fillType3: Color(0xff474749),
    fillType4: Color(0xff1f201f),
    fillType5: Color(0xff474947),
    fillType6: Color(0xff201f20),
    fillType7: Color(0xff494749),
    quadrant1Fill: Color(0xff1f2020),
    quadrant2Fill: Color(0xff242525),
    quadrant3Fill: Color(0xff292a2a),
    quadrant4Fill: Color(0xff2e2f2f),
    quadrant1TextFill: Color(0xffe0dfdf),
    quadrant2TextFill: Color(0xffdbdada),
    quadrant3TextFill: Color(0xffd6d5d5),
    quadrant4TextFill: Color(0xffd1d0d0),
    quadrantPointFill: Color(0xff383a3a),
    quadrantPointTextFill: Color(0xffe0dfdf),
    quadrantXAxisTextFill: Color(0xffe0dfdf),
    quadrantYAxisTextFill: Color(0xffe0dfdf),
    quadrantInternalBorderStrokeFill: Color(0xffcccccc),
    quadrantExternalBorderStrokeFill: Color(0xffcccccc),
    quadrantTitleFill: Color(0xffe0dfdf),
    attributeBackgroundColorOdd: Color(0xff525252),
    attributeBackgroundColorEven: Color(0xff383838),
    rowOdd: Color(0xff2c2d2d),
    rowEven: Color(0xff060606),
    venn1: Color(0xff6a6e6e),
    venn2: Color(0xffa40000),
    venn3: Color(0xffcc2a91),
    venn4: Color(0xff87a1a9),
    venn5: Color(0xffbf7344),
    venn6: Color(0xffeb2626),
    venn7: Color(0xffb800e1),
    venn8: Color(0xfffeab35),
    vennTitleTextColor: Color(0xfff9fffe),
    vennSetTextColor: Color(0xffcccccc),
    requirementBackground: Color(0xff1f2020),
    requirementBorderColor: Color(0xffcccccc),
    requirementTextColor: Color(0xffe0dfdf),
    relationColor: Color(0xffd3d3d3),
    relationLabelBackground: Color(0xff474949),
    relationLabelColor: Color(0xffd3d3d3),
  );

  /// Values from upstream theme-forest.js.
  static const MermaidTheme forestTheme = MermaidTheme(
    xyChartPlotColorPalette: _forestXyChartPlotColorPalette,
    background: Color(0xffffffff),
    primaryColor: Color(0xffcde498),
    primaryTextColor: Color(0xff333333),
    primaryBorderColor: Color(0xff13540c),
    secondaryColor: Color(0xffcdffb2),
    lineColor: Color(0xff008000),
    arrowheadColor: Color(0xff008000),
    textColor: Color(0xff333333),
    nodeBorder: Color(0xff13540c),
    mainBkg: Color(0xffcde498),
    clusterBkg: Color(0xffcdffb2),
    clusterBorder: Color(0xff6eaa49),
    titleColor: Color(0xff333333),
    edgeLabelBackground: Color(0xcce8e8e8),
    fontFamily: '"trebuchet ms", verdana, arial, sans-serif',
    fontSize: 16,
    cScale0: Color(0xffb9d970),
    cScale1: Color(0xffacff7f),
    cScale2: Color(0xffcde498),
    cScale3: Color(0xff84d970),
    cScale4: Color(0xff70d990),
    cScale5: Color(0xff70d9c5),
    cScale6: Color(0xff70b9d9),
    cScale7: Color(0xff7084d9),
    cScale8: Color(0xffc570d9),
    cScale9: Color(0xffd97084),
    cScale10: Color(0xffd99070),
    cScale11: Color(0xffd9c570),
    cScaleInv0: Color(0xff9070d9),
    cScaleInv1: Color(0xffd27fff),
    cScaleInv2: Color(0xffaf98e4),
    cScaleInv3: Color(0xffc570d9),
    cScaleInv4: Color(0xffd970b9),
    cScaleInv5: Color(0xffd97084),
    cScaleInv6: Color(0xffd99070),
    cScaleInv7: Color(0xffd9c570),
    cScaleInv8: Color(0xff84d970),
    cScaleInv9: Color(0xff70d9c5),
    cScaleInv10: Color(0xff70b9d9),
    cScaleInv11: Color(0xff7084d9),
    cScaleLabel0: Color(0xff000000),
    cScaleLabel1: Color(0xff000000),
    cScaleLabel2: Color(0xff000000),
    cScaleLabel3: Color(0xff000000),
    cScaleLabel4: Color(0xff000000),
    cScaleLabel5: Color(0xff000000),
    cScaleLabel6: Color(0xff000000),
    cScaleLabel7: Color(0xff000000),
    cScaleLabel8: Color(0xff000000),
    cScaleLabel9: Color(0xff000000),
    cScaleLabel10: Color(0xff000000),
    cScaleLabel11: Color(0xff000000),
    cScalePeer0: Color(0xff7ca02a),
    cScalePeer1: Color(0xff47cb00),
    cScalePeer2: Color(0xff8cb42f),
    cScalePeer3: Color(0xff41a02a),
    cScalePeer4: Color(0xff2aa04d),
    cScalePeer5: Color(0xff2aa088),
    cScalePeer6: Color(0xff2a7ca0),
    cScalePeer7: Color(0xff2a41a0),
    cScalePeer8: Color(0xff882aa0),
    cScalePeer9: Color(0xffa02a41),
    cScalePeer10: Color(0xffa04d2a),
    cScalePeer11: Color(0xffa0882a),
    pie1: Color(0xffcde498),
    pie2: Color(0xffcdffb2),
    pie3: Color(0xffe1efc0),
    pie4: Color(0xff8cb42f),
    pie5: Color(0xff6aff19),
    pie6: Color(0xff33b42f),
    pie7: Color(0xff70d990),
    pie8: Color(0xffd99070),
    pie9: Color(0xff98cde4),
    pie10: Color(0xff1a6330),
    pie11: Color(0xff63301a),
    pie12: Color(0xff1a4d63),
    pieStrokeColor: Color(0xff000000),
    pieOuterStrokeColor: Color(0xff000000),
    pieSectionTextColor: Color(0xff000000),
    pieLegendTextColor: Color(0xff000000),
    pieTitleTextColor: Color(0xff000000),
    git0: Color(0xff9bc834),
    git1: Color(0xff7aff32),
    git2: Color(0xffb0d45b),
    git3: Color(0xffc8ab34),
    git4: Color(0xffc86134),
    git5: Color(0xffc83452),
    git6: Color(0xff34c861),
    git7: Color(0xff349bc8),
    gitInv0: Color(0xff6437cb),
    gitInv1: Color(0xff8500cd),
    gitInv2: Color(0xff4f2ba4),
    gitInv3: Color(0xff3754cb),
    gitInv4: Color(0xff379ecb),
    gitInv5: Color(0xff37cbad),
    gitInv6: Color(0xffcb379e),
    gitInv7: Color(0xffcb6437),
    gitBranchLabel0: Color(0xffffffff),
    gitBranchLabel1: Color(0xff000000),
    gitBranchLabel2: Color(0xff000000),
    gitBranchLabel3: Color(0xffffffff),
    gitBranchLabel4: Color(0xff000000),
    gitBranchLabel5: Color(0xff000000),
    gitBranchLabel6: Color(0xff000000),
    gitBranchLabel7: Color(0xff000000),
    commitLabelColor: Color(0xff32004d),
    commitLabelBackground: Color(0xffcdffb2),
    tagLabelColor: Color(0xff321b67),
    tagLabelBackground: Color(0xffcde498),
    tagLabelBorder: Color(0xffabb594),
    actorBkg: Color(0xffcde498),
    actorBorder: Color(0xffa6cf47),
    actorTextColor: Color(0xff000000),
    actorLineColor: Color(0xffa6cf47),
    signalColor: Color(0xff333333),
    signalTextColor: Color(0xff333333),
    labelBoxBkgColor: Color(0xffcde498),
    labelBoxBorderColor: Color(0xff326932),
    labelTextColor: Color(0xff000000),
    loopTextColor: Color(0xff000000),
    noteBkgColor: Color(0xfffff5ad),
    noteBorderColor: Color(0xff6eaa49),
    noteTextColor: Color(0xff000000),
    activationBkgColor: Color(0xfff4f4f4),
    activationBorderColor: Color(0xff666666),
    fillType0: Color(0xffcde498),
    fillType1: Color(0xffcdffb2),
    fillType2: Color(0xff98e4b4),
    fillType3: Color(0xffb2ffe9),
    fillType4: Color(0xffe4aa98),
    fillType5: Color(0xffffdfb2),
    fillType6: Color(0xff98c3e4),
    fillType7: Color(0xffb2c3ff),
    quadrant1Fill: Color(0xffcde498),
    quadrant2Fill: Color(0xffd2e99d),
    quadrant3Fill: Color(0xffd7eea2),
    quadrant4Fill: Color(0xffdcf3a7),
    quadrant1TextFill: Color(0xff321b67),
    quadrant2TextFill: Color(0xff2d1662),
    quadrant3TextFill: Color(0xff28115d),
    quadrant4TextFill: Color(0xff230c58),
    quadrantPointFill: Color(0xffb9d970),
    quadrantPointTextFill: Color(0xff321b67),
    quadrantXAxisTextFill: Color(0xff321b67),
    quadrantYAxisTextFill: Color(0xff321b67),
    quadrantInternalBorderStrokeFill: Color(0xffabb594),
    quadrantExternalBorderStrokeFill: Color(0xffabb594),
    quadrantTitleFill: Color(0xff321b67),
    attributeBackgroundColorOdd: Color(0xffffffff),
    attributeBackgroundColorEven: Color(0xfff2f2f2),
    rowOdd: Color(0xffffffff),
    rowEven: Color(0xfff4f9e9),
    venn1: Color(0xff8cb42f),
    venn2: Color(0xff6aff19),
    venn3: Color(0xffa6cf47),
    venn4: Color(0xff2fb457),
    venn5: Color(0xffb4572f),
    venn6: Color(0xff19ffae),
    venn7: Color(0xff2f8cb4),
    venn8: Color(0xff196aff),
    vennTitleTextColor: Color(0xff333333),
    vennSetTextColor: Color(0xff000000),
    requirementBackground: Color(0xffcde498),
    requirementBorderColor: Color(0xffabb594),
    requirementTextColor: Color(0xff321b67),
    relationColor: Color(0xff000000),
    relationLabelBackground: Color(0xffe8e8e8),
    relationLabelColor: Color(0xff000000),
  );

  /// Values from upstream theme-neutral.js.
  /// mermaid.js 12 `redux-color` (theme-redux-color.js), the default theme
  /// for flowchart, class, ER, requirement, sequence, state and venn
  /// diagrams. White nodes with dark ink borders, the Recursive font, and a
  /// 12-colour per-item palette (Tailwind 400 borders, 50 fills).
  static const MermaidTheme reduxColorTheme = MermaidTheme(
    background: Color(0xffffffff),
    primaryColor: Color(0xffcccccc),
    primaryTextColor: Color(0xff28253d),
    primaryBorderColor: Color(0xff28253d),
    secondaryColor: Color(0xffcccccc),
    // updateColors: lineColor / arrowheadColor = invert(background).
    lineColor: Color(0xff000000),
    arrowheadColor: Color(0xff000000),
    textColor: Color(0xff28253d),
    nodeBorder: Color(0xff28253d),
    mainBkg: Color(0xffffffff),
    clusterBkg: Color(0xfff9f9fb),
    clusterBorder: Color(0xffbdbccc),
    // Resolved values (spec part 1, read from mermaid.js 12.4.1).
    titleColor: Color(0xff000000),
    edgeLabelBackground: Color(0xffcccccc),
    fontFamily: '"Recursive Variable", arial, sans-serif',
    fontSize: 14,
    textLineHeight: 1.5,
    compositeBackground: Color(0xffffffff),
    compositeTitleBackground: Color(0xfff9f9fb),
    compositeBorder: Color(0xff28253d),
    stateEdgeLabelBackground: Color(0xffffffff),
    erEdgeLabelBackground: Color(0xffffffff),
    requirementEdgeLabelBackground: Color(0xffffffff),
    actorBkg: Color(0xffffffff),
    actorBorder: Color(0xff28253d),
    actorLineColor: Color(0xff28253d),
    actorTextColor: Color(0xff28253d),
    signalColor: Color(0xff28253d),
    signalTextColor: Color(0xff28253d),
    labelBoxBkgColor: Color(0xffffffff),
    labelBoxBorderColor: Color(0xff28253d),
    labelTextColor: Color(0xff28253d),
    loopTextColor: Color(0xff28253d),
    activationBkgColor: Color(0xffcccccc),
    activationBorderColor: Color(0xffb3b3b3),
    relationColor: Color(0xff000000),
    relationLabelBackground: Color(0xffffffff),
    relationLabelColor: Color(0xff28253d),
    requirementBackground: Color(0xffffffff),
    requirementBorderColor: Color(0xff28253d),
    requirementTextColor: Color(0xff28253d),
    vennTitleTextColor: Color(0xff000000),
    vennSetTextColor: Color(0xff28253d),
    // venn1..8 = borderColorArray[0..7].
    venn1: Color(0xffe879f9),
    venn2: Color(0xff2dd4bf),
    venn3: Color(0xfffb923c),
    venn4: Color(0xff22d3ee),
    venn5: Color(0xff4ade80),
    venn6: Color(0xffa78bfa),
    venn7: Color(0xfff87171),
    venn8: Color(0xfffacc15),
    noteBkgColor: Color(0xfffff5ad),
    noteTextColor: Color(0xff28253d),
    noteBorderColor: Color(0xfffacc15),
    look: MermaidLook.neo,
    strokeWidth: 2,
    nodeRadius: 12,
    nodeShadow: true,
    borderColorArray: [
      Color(0xffe879f9), // fuchsia-400
      Color(0xff2dd4bf), // teal-400
      Color(0xfffb923c), // orange-400
      Color(0xff22d3ee), // cyan-400
      Color(0xff4ade80), // green-400
      Color(0xffa78bfa), // violet-400
      Color(0xfff87171), // red-400
      Color(0xfffacc15), // yellow-400
      Color(0xff818cf8), // indigo-400
      Color(0xffa3e635), // lime-400
      Color(0xff38bdf8), // sky-400
      Color(0xfffb7185), // rose-400
    ],
    bkgColorArray: [
      Color(0xfffdf4ff), // fuchsia-50
      Color(0xfff0fdfa), // teal-50
      Color(0xfffff7ed), // orange-50
      Color(0xffecfeff), // cyan-50
      Color(0xfff0fdf4), // green-50
      Color(0xfff5f3ff), // violet-50
      Color(0xfffef2f2), // red-50
      Color(0xfffefce8), // yellow-50
      Color(0xffeef2ff), // indigo-50
      Color(0xfff7fee7), // lime-50
      Color(0xfff0f9ff), // sky-50
      Color(0xfffff1f2), // rose-50
    ],
  );

  /// Values from upstream theme-neutral.js: grey nodes, suited to black
  /// and white print.
  static const MermaidTheme neutralTheme = MermaidTheme(
    background: Color(0xffffffff),
    primaryColor: Color(0xffeeeeee),
    primaryTextColor: Color(0xff333333),
    primaryBorderColor: Color(0xff999999),
    secondaryColor: Color(0xfff4f4f4),
    lineColor: Color(0xff666666),
    arrowheadColor: Color(0xff333333),
    textColor: Color(0xff333333),
    nodeBorder: Color(0xff999999),
    mainBkg: Color(0xffeeeeee),
    clusterBkg: Color(0xfff6f6f6),
    clusterBorder: Color(0xffaaaaaa),
    titleColor: Color(0xff333333),
    edgeLabelBackground: Color(0xccffffff),
    fontFamily: '"trebuchet ms", verdana, arial, sans-serif',
    fontSize: 16,
    cScale0: Color(0xff555555),
    cScale1: Color(0xfff4f4f4),
    cScale2: Color(0xff555555),
    cScale3: Color(0xffbbbbbb),
    cScale4: Color(0xff777777),
    cScale5: Color(0xff999999),
    cScale6: Color(0xffdddddd),
    cScale7: Color(0xffffffff),
    cScale8: Color(0xffdddddd),
    cScale9: Color(0xffbbbbbb),
    cScale10: Color(0xff999999),
    cScale11: Color(0xff777777),
    cScaleInv0: Color(0xffaaaaaa),
    cScaleInv1: Color(0xff0b0b0b),
    cScaleInv2: Color(0xffaaaaaa),
    cScaleInv3: Color(0xff444444),
    cScaleInv4: Color(0xff888888),
    cScaleInv5: Color(0xff666666),
    cScaleInv6: Color(0xff222222),
    cScaleInv7: Color(0xff000000),
    cScaleInv8: Color(0xff222222),
    cScaleInv9: Color(0xff444444),
    cScaleInv10: Color(0xff666666),
    cScaleInv11: Color(0xff888888),
    cScaleLabel0: Color(0xfff4f4f4),
    cScaleLabel1: Color(0xff333333),
    cScaleLabel2: Color(0xfff4f4f4),
    cScaleLabel3: Color(0xff333333),
    cScaleLabel4: Color(0xff333333),
    cScaleLabel5: Color(0xff333333),
    cScaleLabel6: Color(0xff333333),
    cScaleLabel7: Color(0xff333333),
    cScaleLabel8: Color(0xff333333),
    cScaleLabel9: Color(0xff333333),
    cScaleLabel10: Color(0xff333333),
    cScaleLabel11: Color(0xff333333),
    cScalePeer0: Color(0xff3b3b3b),
    cScalePeer1: Color(0xffdadada),
    cScalePeer2: Color(0xff3b3b3b),
    cScalePeer3: Color(0xffa1a1a1),
    cScalePeer4: Color(0xff5e5e5e),
    cScalePeer5: Color(0xff7f7f7f),
    cScalePeer6: Color(0xffc4c4c4),
    cScalePeer7: Color(0xffe5e5e5),
    cScalePeer8: Color(0xffc4c4c4),
    cScalePeer9: Color(0xffa1a1a1),
    cScalePeer10: Color(0xff7f7f7f),
    cScalePeer11: Color(0xff5e5e5e),
    pie1: Color(0xfff4f4f4),
    pie2: Color(0xff555555),
    pie3: Color(0xffbbbbbb),
    pie4: Color(0xff777777),
    pie5: Color(0xff999999),
    pie6: Color(0xffdddddd),
    pie7: Color(0xffffffff),
    pie8: Color(0xffdddddd),
    pie9: Color(0xffbbbbbb),
    pie10: Color(0xff999999),
    pie11: Color(0xff777777),
    pie12: Color(0xff555555),
    pieStrokeColor: Color(0xff000000),
    pieOuterStrokeColor: Color(0xff000000),
    pieSectionTextColor: Color(0xff000000),
    pieLegendTextColor: Color(0xff333333),
    pieTitleTextColor: Color(0xff333333),
    git0: Color(0xffb4b4b4),
    git1: Color(0xff555555),
    git2: Color(0xffbbbbbb),
    git3: Color(0xff777777),
    git4: Color(0xff999999),
    git5: Color(0xffdddddd),
    git6: Color(0xffffffff),
    git7: Color(0xffdddddd),
    gitInv0: Color(0xff4b4b4b),
    gitInv1: Color(0xffaaaaaa),
    gitInv2: Color(0xff444444),
    gitInv3: Color(0xff888888),
    gitInv4: Color(0xff666666),
    gitInv5: Color(0xff222222),
    gitInv6: Color(0xff000000),
    gitInv7: Color(0xff222222),
    gitBranchLabel0: Color(0xff333333),
    gitBranchLabel1: Color(0xffffffff),
    gitBranchLabel2: Color(0xff333333),
    gitBranchLabel3: Color(0xffffffff),
    gitBranchLabel4: Color(0xff333333),
    gitBranchLabel5: Color(0xff333333),
    gitBranchLabel6: Color(0xff333333),
    gitBranchLabel7: Color(0xff333333),
    commitLabelColor: Color(0xff030303),
    commitLabelBackground: Color(0xfffcfcfc),
    tagLabelColor: Color(0xff111111),
    tagLabelBackground: Color(0xffeeeeee),
    tagLabelBorder: Color(0xffd4d4d4),
    actorBkg: Color(0xffeeeeee),
    actorBorder: Color(0xffd4d4d4),
    actorTextColor: Color(0xff333333),
    actorLineColor: Color(0xffd4d4d4),
    signalColor: Color(0xff333333),
    signalTextColor: Color(0xff333333),
    labelBoxBkgColor: Color(0xffeeeeee),
    labelBoxBorderColor: Color(0xffd4d4d4),
    labelTextColor: Color(0xff333333),
    loopTextColor: Color(0xff333333),
    noteBkgColor: Color(0xff666666),
    noteBorderColor: Color(0xff999999),
    noteTextColor: Color(0xffffffff),
    activationBkgColor: Color(0xfff4f4f4),
    activationBorderColor: Color(0xff666666),
    fillType0: Color(0xffeeeeee),
    fillType1: Color(0xfffcfcfc),
    fillType2: Color(0xffeeeeee),
    fillType3: Color(0xfffcfcfc),
    fillType4: Color(0xffeeeeee),
    fillType5: Color(0xfffcfcfc),
    fillType6: Color(0xffeeeeee),
    fillType7: Color(0xfffcfcfc),
    quadrant1Fill: Color(0xffeeeeee),
    quadrant2Fill: Color(0xfff3f3f3),
    quadrant3Fill: Color(0xfff8f8f8),
    quadrant4Fill: Color(0xfffdfdfd),
    quadrant1TextFill: Color(0xff111111),
    quadrant2TextFill: Color(0xff0c0c0c),
    quadrant3TextFill: Color(0xff070707),
    quadrant4TextFill: Color(0xff020202),
    quadrantPointFill: Color(0xffd4d4d4),
    quadrantPointTextFill: Color(0xff111111),
    quadrantXAxisTextFill: Color(0xff111111),
    quadrantYAxisTextFill: Color(0xff111111),
    quadrantInternalBorderStrokeFill: Color(0xffd4d4d4),
    quadrantExternalBorderStrokeFill: Color(0xffd4d4d4),
    quadrantTitleFill: Color(0xff111111),
    attributeBackgroundColorOdd: Color(0xffffffff),
    attributeBackgroundColorEven: Color(0xfff2f2f2),
    rowOdd: Color(0xffffffff),
    rowEven: Color(0xfff4f4f4),
    venn1: Color(0xff555555),
    venn2: Color(0xfff4f4f4),
    venn3: Color(0xff555555),
    venn4: Color(0xffbbbbbb),
    venn5: Color(0xff777777),
    venn6: Color(0xff999999),
    venn7: Color(0xffdddddd),
    venn8: Color(0xffffffff),
    vennTitleTextColor: Color(0xff333333),
    vennSetTextColor: Color(0xff000000),
    requirementBackground: Color(0xffeeeeee),
    requirementBorderColor: Color(0xffd4d4d4),
    requirementTextColor: Color(0xff111111),
    relationColor: Color(0xff666666),
    relationLabelBackground: Color(0xffffffff),
    relationLabelColor: Color(0xff333333),
  );

  /// Theme by its mermaid name; unknown names return [defaultTheme].
  static MermaidTheme named(String name) => switch (name) {
        'dark' => darkTheme,
        'forest' => forestTheme,
        'neutral' => neutralTheme,
        'redux-color' => reduxColorTheme,
        _ => defaultTheme,
      };
}
