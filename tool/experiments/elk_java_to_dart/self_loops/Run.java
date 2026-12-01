package comparison;

import java.nio.file.*;
import java.util.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.*;
import org.eclipse.elk.core.data.LayoutMetaDataService;
import org.eclipse.elk.core.options.*;
import org.eclipse.elk.core.util.*;
import org.eclipse.elk.graph.*;
import org.eclipse.elk.graph.text.ElkGraphStandaloneSetup;
import org.eclipse.emf.common.util.URI;
import org.eclipse.xtext.resource.XtextResourceSet;
import org.junit.runner.JUnitCore;

public class Run {
    public static void main(String[] args) throws Exception {
        var injector=new ElkGraphStandaloneSetup().createInjectorAndDoEMFRegistration();
        LayoutMetaDataService.getInstance().registerLayoutMetaDataProviders(new LayeredMetaDataProvider());
        var result=JUnitCore.runClasses(org.eclipse.elk.alg.layered.intermediate.SelfLoopPreprocessorTest.class,
            org.eclipse.elk.alg.layered.intermediate.loops.SelfLoopHolderTest.class,
            org.eclipse.elk.alg.layered.intermediate.loops.ordering.PortRestorerTest.class,
            org.eclipse.elk.alg.layered.intermediate.loops.routing.RoutingDirectorTest.class,
            org.eclipse.elk.alg.layered.intermediate.loops.routing.LabelPlacerTest.class);
        if(!result.wasSuccessful()) {for(var failure:result.getFailures())failure.getException().printStackTrace(); throw new AssertionError();}
        System.out.println(result.getRunCount()+" original self-loop tests passed with native processor and helper comparisons");
        for(String file:Arrays.copyOfRange(args,1,args.length)){
            Probe.fixture=Path.of(file).getFileName().toString();
            var set=injector.getInstance(XtextResourceSet.class);
            var resource=set.getResource(URI.createFileURI(file),true);
            org.eclipse.emf.ecore.util.EcoreUtil.resolveAll(resource);
            if(!resource.getErrors().isEmpty())throw new AssertionError(resource.getErrors());
            ElkNode graph=(ElkNode)resource.getContents().get(0);
            var config=new LayoutConfigurator();
            config.configure(ElkNode.class).setProperty(CoreOptions.ALGORITHM,LayeredOptions.ALGORITHM_ID).setProperty(CoreOptions.EDGE_ROUTING,EdgeRouting.ORTHOGONAL);
            ElkUtil.applyVisitors(graph,config);
            new RecursiveGraphLayoutEngine().layout(graph,new BasicProgressMonitor());
        }
        System.out.println((args.length-1)+" official self-loop diagrams, cumulative node phase comparisons "+Arrays.toString(Probe.counts));
        for(int i=0;i<288;i++){Probe.fixture="seed-"+i;try { Seeded.run(i); } catch(IndexOutOfBoundsException ex) { if(!ex.getStackTrace()[0].getClassName().contains("OrthogonalSelfLoopRouter"))throw ex; }}
        System.out.println("288 seeded layouts ("+Probe.matchedBoundsFailures+" matching upstream range errors), cumulative node phase comparisons "+Arrays.toString(Probe.counts));
        Models.main(new String[]{args[0],"greedy"});
        System.out.println("550 official Ptolemy layouts, cumulative node phase comparisons "+Arrays.toString(Probe.counts));
        Probe.sender.close();
        if(Probe.worker.waitFor()!=0)throw new IllegalStateException();
    }
}
