// Build-time translator for ELK's crossing counter. Uses the JDK parser.
import com.sun.source.tree.*;
import com.sun.source.util.JavacTask;
import java.nio.file.*;
import java.util.*;
import javax.tools.*;

class GenerateTree {
    private final Set<String> fields = new HashSet<>();

    private String type(Tree t) {
        return switch (t.toString()) {
            case "int", "void" -> t.toString();
            case "int[]" -> "List<int>";
            case "boolean" -> "bool";
            default -> throw new IllegalArgumentException("Unsupported type " + t);
        };
    }

    private String expr(ExpressionTree e) {
        if (e instanceof IdentifierTree id) {
            var name = id.getName().toString();
            return fields.contains(name) ? "_" + name : name;
        }
        if (e instanceof MemberSelectTree m) {
            var member = m.getIdentifier().toString();
            return expr(m.getExpression()) + "." + (m.getExpression().toString().equals("this") ? "_" : "") + member;
        }
        if (e instanceof ParenthesizedTree p) return "(" + expr(p.getExpression()) + ")";
        if (e instanceof LiteralTree n && n.getValue() instanceof Integer) return n.toString();
        if (e instanceof ArrayAccessTree a) return expr(a.getExpression()) + "[" + expr(a.getIndex()) + "]";
        if (e instanceof NewArrayTree a && a.getDimensions().size() == 1 && a.getType().toString().equals("int"))
            return "List<int>.filled(" + expr(a.getDimensions().get(0)) + ", 0)";
        if (e instanceof AssignmentTree a) return expr(a.getVariable()) + " = " + expr(a.getExpression());
        if (e instanceof CompoundAssignmentTree a) {
            var op = switch (a.getKind()) {
                case PLUS_ASSIGNMENT -> " += ";
                case MINUS_ASSIGNMENT -> " -= ";
                default -> throw unsupported(e);
            };
            return expr(a.getVariable()) + op + expr(a.getExpression());
        }
        if (e instanceof BinaryTree b) {
            var op = switch (b.getKind()) {
                case PLUS -> "+"; case MINUS -> "-"; case AND -> "&"; case EQUAL_TO -> "==";
                case GREATER_THAN -> ">"; case LESS_THAN -> "<";
                default -> throw unsupported(e);
            };
            return "(" + expr(b.getLeftOperand()) + " " + op + " " + expr(b.getRightOperand()) + ")";
        }
        if (e instanceof UnaryTree u) {
            return switch (u.getKind()) {
                case POSTFIX_INCREMENT -> expr(u.getExpression()) + "++";
                case UNARY_MINUS -> "-" + expr(u.getExpression());
                default -> throw unsupported(e);
            };
        }
        throw unsupported(e);
    }

    private IllegalArgumentException unsupported(Tree t) {
        return new IllegalArgumentException("Unsupported " + t.getKind() + " in " + t);
    }

    private String stmt(StatementTree s) {
        if (s instanceof BlockTree b) {
            var out = new StringBuilder("{\n");
            for (var child : b.getStatements()) out.append(stmt(child)).append("\n");
            return out.append("}").toString();
        }
        if (s instanceof VariableTree v) return type(v.getType()) + " " + v.getName() + " = " + expr(v.getInitializer()) + ";";
        if (s instanceof ExpressionStatementTree x) return expr(x.getExpression()) + ";";
        if (s instanceof ReturnTree r) return r.getExpression() == null ? "return;" : "return " + expr(r.getExpression()) + ";";
        if (s instanceof WhileLoopTree w) return "while " + expr(w.getCondition()) + " " + stmt(w.getStatement());
        if (s instanceof IfTree i && i.getElseStatement() == null) return "if " + expr(i.getCondition()) + " " + stmt(i.getThenStatement());
        throw unsupported(s);
    }

    private String translate(ClassTree c) {
        var out = new StringBuilder("class " + c.getSimpleName() + " {\n");
        for (var m : c.getMembers()) if (m instanceof VariableTree v) fields.add(v.getName().toString());
        for (var m : c.getMembers()) {
            if (m instanceof VariableTree v && v.getInitializer() == null) {
                out.append("late ").append(type(v.getType())).append(" _").append(v.getName()).append(";\n");
            } else if (m instanceof MethodTree f) {
                var params = new StringJoiner(", ");
                for (var p : f.getParameters()) params.add(type(p.getType()) + " " + p.getName());
                out.append(f.getReturnType() == null ? c.getSimpleName() : type(f.getReturnType()) + " " + f.getName());
                // Local names shadow fields in Java. Explicit this.field is still a field.
                var visible = new HashSet<>(fields);
                for (var p : f.getParameters()) fields.remove(p.getName().toString());
                out.append("(").append(params).append(") ").append(stmt(f.getBody())).append("\n");
                fields.addAll(visible);
            } else throw unsupported(m);
        }
        return out.append("}\n").toString();
    }

    public static void main(String[] args) throws Exception {
        var compiler = ToolProvider.getSystemJavaCompiler();
        try (var files = compiler.getStandardFileManager(null, null, null)) {
            var errors = new DiagnosticCollector<JavaFileObject>();
            var task = (JavacTask) compiler.getTask(null, files, errors, List.of("-proc:none"), null,
                    files.getJavaFileObjects(args[0]));
            var unit = task.parse().iterator().next();
            if (!errors.getDiagnostics().isEmpty()) throw new IllegalArgumentException(errors.getDiagnostics().toString());
            var source = Files.readString(Path.of(args[0]));
            var license = source.substring(0, source.indexOf("*/") + 2).lines()
                    .map(String::stripTrailing).collect(java.util.stream.Collectors.joining("\n"));
            var result = new GenerateTree().translate((ClassTree) unit.getTypeDecls().get(0));
            Files.writeString(Path.of(args[1]), license + "\n// Generated from upstream BinaryIndexedTree.java.\n" + result);
        }
    }
}
