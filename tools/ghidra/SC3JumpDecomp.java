import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import ghidra.program.model.pcode.JumpTable;
import java.io.*;
import java.nio.file.*;
import java.util.*;

// Decompiles functions whose switch Ghidra could not follow, after an override of the jump table's targets (run it on a copy of the
// project).  args: infile outfile; a line of infile: <function> <address of the jr> <target> <target> ... (hex)
public class SC3JumpDecomp extends GhidraScript {
    public void run() throws Exception {
        String[] a = getScriptArgs();
        LinkedHashSet<Function> fs = new LinkedHashSet<>();
        for (String l : Files.readAllLines(Paths.get(a[0]))) {
            String[] p = l.trim().split(" ");
            Function f = getFunctionAt(toAddr(Long.parseLong(p[0], 16)));
            ArrayList<Address> t = new ArrayList<>();
            for (int i = 2; i < p.length; i++) t.add(toAddr(Long.parseLong(p[i], 16)));
            new JumpTable(toAddr(Long.parseLong(p[1], 16)), t, true, 0).writeOverride(f);
            fs.add(f);
        }
        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);
        PrintWriter w = new PrintWriter(new FileWriter(a[1]));
        for (Function f : fs) {
            DecompileResults r = d.decompileFunction(f, 120, monitor);
            w.println("// ===== " + f.getName() + " @ " + f.getEntryPoint());
            w.println(r.getDecompiledFunction() == null ? "FAILED " + r.getErrorMessage() : r.getDecompiledFunction().getC());
        }
        w.close();
    }
}
