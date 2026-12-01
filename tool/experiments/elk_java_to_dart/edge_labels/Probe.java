package comparison;
import java.io.*;
import java.util.*;
import com.google.gson.*;
import org.eclipse.elk.alg.layered.graph.*;
import static org.eclipse.elk.alg.layered.options.InternalProperties.*;
public final class Probe {
    static final int[] counts = new int[4];
    static final LabelCases tests = new LabelCases();
    static String fixture;
    static final Gson JSON=new GsonBuilder().registerTypeAdapter(Double.class,(JsonSerializer<Double>)(v,t,c)->Double.isFinite(v)?new JsonPrimitive(v):new JsonPrimitive(v.toString())).create();
    static Process worker;
    static BufferedReader receiver;
    static PrintWriter sender;
    public static void run(int stage,LGraph g,Runnable stock) {
        try {
            if(worker==null){
                worker=new ProcessBuilder(System.getProperty("label.worker")).redirectError(ProcessBuilder.Redirect.INHERIT).start();
                sender=new PrintWriter(worker.getOutputStream(),true);
                receiver=new BufferedReader(new InputStreamReader(worker.getInputStream()));
            }
            State state=new State(g);
            var input=JSON.toJsonTree(List.of(stage,state.settings(),state.record()));
            sender.println(input);
            stock.run();
            var expected=JSON.toJsonTree(state.record());
            var actual=JsonParser.parseString(receiver.readLine());
            if(!expected.equals(actual)){
                var diff=new JsonObject();diff.add("input",input);diff.add("expected",expected);diff.add("actual",actual);
                java.nio.file.Files.writeString(java.nio.file.Path.of(System.getProperty("label.mismatch")),new GsonBuilder().setPrettyPrinting().create().toJson(diff));
                throw new AssertionError(fixture+" stage "+stage);
            }
            state.applyAssertions(stage,actual.getAsJsonArray(),tests);
            counts[stage]++;
        }catch(IOException e){throw new RuntimeException(e);}
    }
}
