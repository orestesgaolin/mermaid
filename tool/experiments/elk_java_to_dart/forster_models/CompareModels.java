package org.eclipse.elk.alg.layered.p3order;

import comparison.Models;

/** Replay the production resolver inside the default Java layout of every pinned model. */
public class CompareModels {
    public static void main(String[] args) throws Exception {
        try {
            Models.main(new String[] {args[0], "greedy"});
        } catch (Exception | AssertionError failure) {
            throw new IllegalStateException("Forster comparison failed on " + Models.currentCase, failure);
        } finally {
            ForsterBridge.close();
        }
        // Check participation against the observed counts from the pinned Java processor.
        if (ForsterBridge.calls != 79385 || ForsterBridge.moved != 7779) {
            throw new AssertionError("Unexpected coverage: " + ForsterBridge.calls
                    + " native calls, " + ForsterBridge.moved + " reordered layers");
        }
        System.out.printf("550 official models: %,d native resolver calls matched Java, "
                + "including %,d calls that reordered nodes.%n", ForsterBridge.calls, ForsterBridge.moved);
    }
}
