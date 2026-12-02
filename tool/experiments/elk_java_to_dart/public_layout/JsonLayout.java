package comparison;

import java.io.*;
import com.google.gson.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.RecursiveGraphLayoutEngine;
import org.eclipse.elk.core.data.LayoutMetaDataService;
import org.eclipse.elk.core.util.BasicProgressMonitor;
import org.eclipse.elk.graph.*;
import org.eclipse.elk.graph.json.ElkGraphJson;

public class JsonLayout {
    public static void main(String[] args) throws Exception {
        ElkGraphPackage.eINSTANCE.eClass();
        LayoutMetaDataService.getInstance().registerLayoutMetaDataProviders(new LayeredMetaDataProvider());
        var reader = new BufferedReader(new InputStreamReader(System.in));
        for (String line; (line = reader.readLine()) != null;) {
            ElkNode graph = ElkGraphJson.forGraph(line).toElk();
            new RecursiveGraphLayoutEngine().layout(graph,new BasicProgressMonitor());
            System.out.println(ElkGraphJson.forGraph(graph).omitZeroPositions(false).toJson());
        }
    }
}
