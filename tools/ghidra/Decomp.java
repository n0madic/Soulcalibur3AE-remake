import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import java.io.*;
import java.util.*;

// args: outfile addr1 addr2 ...   (addr hex; if starts with "@" read addresses from file; "range:lo-hi" decompiles all fns in range)
public class Decomp extends GhidraScript {
    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        String out = args[0];
        DecompInterface di = new DecompInterface();
        di.openProgram(currentProgram);
        PrintWriter pw = new PrintWriter(new FileWriter(out));
        List<Address> addrs = new ArrayList<>();
        AddressSpace sp = currentProgram.getAddressFactory().getDefaultAddressSpace();
        for (int i = 1; i < args.length; i++) {
            String a = args[i];
            if (a.startsWith("@")) {
                for (String l : java.nio.file.Files.readAllLines(new File(a.substring(1)).toPath())) {
                    l = l.trim(); if (l.isEmpty()) continue;
                    addrs.add(sp.getAddress(Long.parseLong(l.replace("0x",""), 16)));
                }
            } else if (a.startsWith("range:")) {
                String[] r = a.substring(6).split("-");
                long lo = Long.parseLong(r[0], 16), hi = Long.parseLong(r[1], 16);
                FunctionIterator it = currentProgram.getFunctionManager().getFunctions(sp.getAddress(lo), true);
                while (it.hasNext()) { Function f = it.next(); if (f.getEntryPoint().getOffset() > hi) break; addrs.add(f.getEntryPoint()); }
            } else addrs.add(sp.getAddress(Long.parseLong(a.replace("0x",""), 16)));
        }
        for (Address ad : addrs) {
            Function f = currentProgram.getFunctionManager().getFunctionContaining(ad);
            if (f == null) { disassemble(ad); f = createFunction(ad, null); }
            if (f == null) { pw.println("// no function at " + ad); continue; }
            DecompileResults r = di.decompileFunction(f, 120, monitor);
            pw.println("// ===== " + f.getName() + " @ " + f.getEntryPoint() + " size " + f.getBody().getNumAddresses());
            if (r.decompileCompleted()) pw.println(r.getDecompiledFunction().getC());
            else pw.println("// decompile failed: " + r.getErrorMessage());
        }
        pw.close();
    }
}
