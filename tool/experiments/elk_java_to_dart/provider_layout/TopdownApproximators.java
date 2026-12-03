package comparison;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.util.HashMap;
import java.util.Map;
import org.eclipse.elk.alg.layered.options.LayeredMetaDataProvider;
import org.eclipse.elk.core.RecursiveGraphLayoutEngine;
import org.eclipse.elk.core.data.LayoutMetaDataService;
import org.eclipse.elk.core.options.CoreOptions;
import org.eclipse.elk.core.options.TopdownSizeApproximator;
import org.eclipse.elk.core.util.BasicProgressMonitor;
import org.eclipse.elk.graph.ElkGraphPackage;
import org.eclipse.elk.graph.ElkNode;
import org.eclipse.elk.graph.json.ElkGraphJson;

/** ELK exposes size approximators as Java objects which its JSON importer cannot parse. */
public class TopdownApproximators {
    private static void collect(JsonObject node, Map<String,TopdownSizeApproximator> approximators) {
        JsonObject options = node.getAsJsonObject("layoutOptions");
        if (options != null) {
            for (String prefix : new String[]{"org.eclipse.elk.", "elk.", ""}) {
                JsonElement setting = options.remove(prefix + "topdown.sizeApproximator");
                if (setting != null) {
                    approximators.put(node.get("id").getAsString(),
                        TopdownSizeApproximator.valueOf(setting.getAsString()));
                }
            }
        }
        JsonArray children = node.getAsJsonArray("children");
        if (children != null) for (JsonElement child : children) collect(child.getAsJsonObject(), approximators);
    }

    private static void assign(ElkNode node, Map<String,TopdownSizeApproximator> approximators) {
        TopdownSizeApproximator value = approximators.get(node.getIdentifier());
        if (value != null) node.setProperty(CoreOptions.TOPDOWN_SIZE_APPROXIMATOR, value);
        for (ElkNode child : node.getChildren()) assign(child, approximators);
    }

    public static void main(String[] args) throws Exception {
        ElkGraphPackage.eINSTANCE.eClass();
        LayoutMetaDataService.getInstance().registerLayoutMetaDataProviders(new LayeredMetaDataProvider());
        BufferedReader reader = new BufferedReader(new InputStreamReader(System.in));
        for (String line; (line = reader.readLine()) != null;) {
            JsonObject raw = JsonParser.parseString(line).getAsJsonObject();
            Map<String, TopdownSizeApproximator> approximators = new HashMap<>();
            collect(raw, approximators);
            ElkNode graph = ElkGraphJson.forGraph(raw.toString()).toElk();
            assign(graph, approximators);
            new RecursiveGraphLayoutEngine().layout(graph,new BasicProgressMonitor());
            System.out.println(ElkGraphJson.forGraph(graph).omitZeroPositions(false).toJson());
        }
    }
}
