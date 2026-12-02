import java.util.ArrayList;
import java.util.List;
import java.util.Random;
import org.eclipse.elk.alg.layered.p3order.counting.BinaryIndexedTree;

public class TreeOracle {
    static void run(int capacity, long seed, int extra) {
        BinaryIndexedTree tree = new BinaryIndexedTree(capacity);
        Random random = new Random(seed);
        List<String> operations = new ArrayList<>();
        operations.add("clear");
        if (capacity > 0) {
            for (int i : new int[]{0, capacity - 1, capacity / 2, 0, capacity - 1}) {
                operations.add("add " + i);
            }
            operations.add("removeAll 0");
            operations.add("removeAll 0");
            for (int iteration = 0; iteration < extra; iteration++) {
                int choice = random.nextInt(16);
                operations.add(choice == 15 ? "clear" :
                        (choice >= 10 ? "removeAll " : "add ") + random.nextInt(capacity));
            }
        }
        operations.add("clear");
        for (String operation : operations) {
            String[] parts = operation.split(" ");
            int index = parts.length == 1 ? -1 : Integer.parseInt(parts[1]);
            switch(parts[0]) {
                case "add" -> tree.add(index);
                case "removeAll" -> tree.removeAll(index);
                case "clear" -> tree.clear();
                default -> throw new AssertionError();
            }
            ArrayList<Integer> ranks = new ArrayList<>();
            for (int end = 0; end <= capacity; end++) ranks.add(tree.rank(end));
            System.out.printf("{\"capacity\":%d,\"operation\":\"%s\",\"size\":%d,\"empty\":%b,\"ranks\":%s}%n",
                capacity, operation, tree.size(), tree.isEmpty(), ranks);
        }
    }

    public static void main(String[] args) {
        for (int capacity : new int[] {0, 1, 2, 7, 8, 9, 17, 64}) run(capacity, 76519L + capacity, 220);
    }
}
