package comparison;

import com.google.gson.Gson;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.util.Map;
import java.util.TreeMap;
import org.eclipse.elk.alg.layered.options.LayeredMetaDataProvider;
import org.eclipse.elk.core.RecursiveGraphLayoutEngine;
import org.eclipse.elk.core.data.LayoutMetaDataService;
import org.eclipse.elk.core.util.BasicProgressMonitor;
import org.eclipse.elk.graph.ElkGraphPackage;
import org.eclipse.elk.graph.json.ElkGraphJson;

public class ParityProbe {
    public static void main(String[] args) throws Exception {
        ElkGraphPackage.eINSTANCE.eClass();
        var service = LayoutMetaDataService.getInstance();
        service.registerLayoutMetaDataProviders(new LayeredMetaDataProvider());
        var gson = new Gson();
        if (args.length > 0 && args[0].equals("--inventory")) {
            var inventory = new TreeMap<String, Object>();
            for (var algorithm : service.getAlgorithmData()) {
                var options = new TreeMap<String, Object>();
                for (String id : algorithm.getKnownOptionIds()) {
                    var option = service.getOptionData(id);
                    Object value = algorithm.getDefaultValue(id);
                    if (value == null) value = option.getDefault();
                    options.put(id, Map.of("type", option.getType(), "choices", option.getChoices(),
                        "targets", option.getTargets(), "default", String.valueOf(value)));
                }
                inventory.put(algorithm.getId(), Map.of("features", algorithm.getSupportedFeatures(), "options", options));
            }
            System.out.println(gson.toJson(inventory));
            return;
        }
        var reader = new BufferedReader(new InputStreamReader(System.in));
        for (String line; (line = reader.readLine()) != null;) {
            try {
                var graph = ElkGraphJson.forGraph(line).toElk();
                new RecursiveGraphLayoutEngine().layout(graph, new BasicProgressMonitor());
                System.out.println(ElkGraphJson.forGraph(graph).omitZeroPositions(false).toJson());
            } catch (RuntimeException | AssertionError | StackOverflowError e) {
                System.out.println(gson.toJson(Map.of("error", e.toString())));
            }
        }
    }
}
