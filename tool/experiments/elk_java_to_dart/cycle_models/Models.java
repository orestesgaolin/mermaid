package comparison;

import java.nio.file.*;
import java.util.*;
import org.eclipse.emf.common.util.URI;
import org.eclipse.emf.ecore.resource.impl.ResourceSetImpl;
import org.eclipse.elk.core.*;
import org.eclipse.elk.core.data.LayoutMetaDataService;
import org.eclipse.elk.core.options.CoreOptions;
import org.eclipse.elk.core.util.*;
import org.eclipse.elk.core.util.persistence.ElkGraphResourceFactory;
import org.eclipse.elk.graph.*;
import org.eclipse.elk.alg.layered.options.*;

public class Models {
    public static String currentCase;
    private static void run(Path root, Path file, CycleBreakingStrategy strategy, String name) {
        var resources = new ResourceSetImpl();
        resources.getResourceFactoryRegistry().getExtensionToFactoryMap().put("elkg", new ElkGraphResourceFactory());
        var resource = resources.getResource(URI.createFileURI(file.toAbsolutePath().toString()), true);
        ElkNode graph = (ElkNode) resource.getContents().get(0);
        LayoutConfigurator config = new LayoutConfigurator();
        config.configure(ElkNode.class).setProperty(CoreOptions.ALGORITHM, LayeredOptions.ALGORITHM_ID)
                .setProperty(LayeredOptions.CYCLE_BREAKING_STRATEGY, strategy);
        ElkUtil.applyVisitors(graph, config);
        currentCase = name + "\t" + root.relativize(file);
        new RecursiveGraphLayoutEngine().layout(graph, new BasicProgressMonitor());
    }

    public static void main(String[] args) throws Exception {
        ElkGraphPackage.eINSTANCE.eClass();
        LayoutMetaDataService.getInstance().registerLayoutMetaDataProviders(new LayeredMetaDataProvider());
        Path root = Path.of(args[0]);
        List<Path> models;
        try (var files = Files.walk(root)) {
            models = files.filter(p -> p.toString().endsWith(".elkg")).sorted().toList();
        }
        if (models.size() != 550) throw new IllegalStateException("Expected 550 Ptolemy models");
        List<String> strategies = args.length == 2 ? List.of(args[1])
                : List.of("greedy", "depthFirst", "interactive", "modelOrder", "greedyModelOrder");
        for (String name : strategies) {
            CycleBreakingStrategy strategy = CycleBreakingStrategy.valueOf(
                    name.replaceAll("([a-z])([A-Z])", "$1_$2").toUpperCase(Locale.ROOT));
            for (Path file : models) run(root, file, strategy, name);
        }
    }
}
