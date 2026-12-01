import java.nio.file.*;
import java.util.*;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.alg.layered.p3order.*;
import org.eclipse.elk.graph.properties.IProperty;

class Oracle extends ModelOrderBarycenterHeuristic {
  final Map<LNode, BarycenterState> states = new IdentityHashMap<>();
  Oracle() {
    super(null, new Random(42), null, null);
  }
  protected BarycenterState stateOf(LNode n) {
    return states.get(n);
  }
  // Old ELK has no group-order API. Reflection lets the same fixture driver run both binaries.
  @SuppressWarnings({"unchecked", "rawtypes"})
  static void property(LGraphElement e, Class<?> source, String name, Object value)
      throws Exception {
    try {
      IProperty p = (IProperty) source.getField(name).get(null);
      if (name.endsWith("GROUP_ORDER_STRATEGY"))
        value = Enum.valueOf(
            (Class) Class.forName("org.eclipse.elk.alg.layered.options.GroupOrderStrategy"),
            (String) value);
      e.setProperty(p, value);
    } catch (NoSuchFieldException ignored) {
    }
  }
  public static void main(String[] args) throws Exception {
    for (String line : Files.readAllLines(Path.of(args[0]))) {
      String[] fields = line.split("\\|");
      String[] nodes = fields[2].split(";");
      LGraph g = new LGraph();
      List<LNode> layer = new ArrayList<>();
      Oracle h = new Oracle();
      property(g, InternalProperties.class, "MAX_MODEL_ORDER_NODES", nodes.length);
      property(g, LayeredOptions.class,
          "CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CM_GROUP_ORDER_STRATEGY", fields[1]);
      property(g, LayeredOptions.class,
          "CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CM_ENFORCED_GROUP_ORDERS",
          Arrays.asList(0, 1, 2, 3));
      for (String n : nodes) {
        String[] v = n.split(",");
        LNode node = new LNode(g);
        node.id = layer.size();
        layer.add(node);
        BarycenterState s = new BarycenterState(node);
        s.barycenter = v[1].equals("x") ? null : Double.valueOf(v[1]);
        h.states.put(node, s);
        if (!v[0].equals("x"))
          node.setProperty(InternalProperties.MODEL_ORDER, Integer.valueOf(v[0]));
        property(node, LayeredOptions.class,
            "CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CROSSING_MINIMIZATION_ID",
            Integer.valueOf(v[2]));
        if (!v[3].equals("x"))
          node.setProperty(LayeredOptions.LAYERING_LAYER_CONSTRAINT, LayerConstraint.valueOf(v[3]));
      }
      insertionSort(layer, h.barycenterStateComparator, h);
      System.out.println(layer.stream()
              .map(n -> Integer.toString(n.id))
              .collect(java.util.stream.Collectors.joining(",", "[", "]")));
    }
  }
}
