package comparison;

import java.io.*;
import java.util.StringTokenizer;
import org.eclipse.elk.alg.layered.graph.*;
import org.eclipse.elk.alg.layered.options.*;
import org.eclipse.elk.core.math.*;

public final class NativeRouting {
    static Process process;
    static PrintWriter input;
    static BufferedReader output;
    static int calls;

    static double number(StringTokenizer row) { return Double.parseDouble(row.nextToken()); }
    static void vector(KVector v, StringTokenizer row) { v.x = number(row); v.y = number(row); }
    static KVectorChain chain(StringTokenizer row) {
        int n = Integer.parseInt(row.nextToken());
        if (n < 0) return null;
        var points = new KVectorChain();
        for (int i=0; i<n; i++) points.add(new KVector(number(row),number(row)));
        return points;
    }
    public static void run(LGraph graph) {
        try {
            if (process==null) {
                process=new ProcessBuilder(System.getProperty("native.routing"),"--phase")
                        .redirectError(ProcessBuilder.Redirect.INHERIT).start();
                input=new PrintWriter(process.getOutputStream(),true);
                output=process.inputReader();
            }
            var snapshot=new Snapshot(graph);
            input.println(snapshot.input());
            String line=output.readLine();
            if (line==null) throw new EOFException("Incomplete native routing response");
            var row=new StringTokenizer(line);
            graph.getProperty(InternalProperties.RANDOM).setSeed(Long.parseLong(row.nextToken()));
            vector(graph.getSize(),row);
            for (LNode node:snapshot.nodes) vector(node.getPosition(),row);
            for (LEdge e:snapshot.edges) {
                e.getBendPoints().clear();
                var bends=chain(row);
                if (Boolean.getBoolean("damage.bends") && !bends.isEmpty()) bends.getFirst().add(3,5);
                e.getBendPoints().addAll(bends);
                e.setProperty(LayeredOptions.JUNCTION_POINTS,chain(row));
            }
            if (row.hasMoreTokens()) throw new IllegalArgumentException("Invalid native routing response");
            calls++;
        } catch (IOException e) { throw new UncheckedIOException(e); }
    }
    static void close() throws Exception {
        if (process!=null) {
            input.close();
            if (process.waitFor()!=0) throw new IllegalStateException("Native routing process failed");
        }
    }
}
