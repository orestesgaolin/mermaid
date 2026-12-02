import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

import com.google.gson.JsonParser;
import org.eclipse.elk.alg.layered.options.LayeredMetaDataProvider;
import org.eclipse.elk.core.RecursiveGraphLayoutEngine;
import org.eclipse.elk.core.data.LayoutMetaDataService;
import org.eclipse.elk.core.util.BasicProgressMonitor;
import org.eclipse.elk.graph.ElkGraphPackage;
import org.eclipse.elk.graph.json.ElkGraphJson;

public class Corpus {
    record Model(String input, double width, double height, int group) {}

    public static void main(String[] args) throws Exception {
        ElkGraphPackage.eINSTANCE.eClass();
        LayoutMetaDataService.getInstance().registerLayoutMetaDataProviders(new LayeredMetaDataProvider());
        Path root = Path.of(args[0]);
        List<Model> models = new ArrayList<>();
        try (var files = Files.list(root.resolve("in"))) {
            for (var file : files.sorted().toList()) {
                var name = file.getFileName();
                var expected = JsonParser.parseString(Files.readString(root.resolve("java").resolve(name))).getAsJsonObject();
                models.add(new Model(Files.readString(file), expected.get("width").getAsDouble(),
                    expected.get("height").getAsDouble(), name.toString().startsWith("flattened_") ? 0 : 1));
            }
        }
        for (int pass = -2; pass < 5; pass++) {
            long[] nanos = new long[2];
            int[] counts = new int[2];
            for (var model : models) {
                var graph = ElkGraphJson.forGraph(model.input()).toElk();
                var engine = new RecursiveGraphLayoutEngine();
                var monitor = new BasicProgressMonitor();
                long start = System.nanoTime();
                engine.layout(graph, monitor);
                nanos[model.group()] += System.nanoTime() - start;
                counts[model.group()]++;
                if (!(Math.abs(graph.getWidth() - model.width()) <= 1e-6 &&
                        Math.abs(graph.getHeight() - model.height()) <= 1e-6)) {
                    throw new AssertionError("Unexpected layout bounds");
                }
            }
            if (counts[0] != 294 || counts[1] != 256) throw new AssertionError("Incomplete corpus");
            if (pass >= 0) System.out.printf("%d %d %d%n", pass, nanos[0], nanos[1]);
        }
    }
}
