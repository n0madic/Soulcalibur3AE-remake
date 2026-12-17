import ghidra.app.script.GhidraScript;
import ghidra.program.model.listing.*;
import ghidra.program.model.address.*;
import ghidra.program.model.symbol.*;
import java.io.*;
import java.util.*;

public class SC3Xrefs extends GhidraScript {
  @Override
  public void run() throws Exception {
    String out = getScriptArgs()[0];
    new File(out).mkdirs();
    Listing l = currentProgram.getListing();
    ReferenceManager rm = currentProgram.getReferenceManager();
    FunctionManager fm = currentProgram.getFunctionManager();
    // strings with xrefs
    PrintWriter pw = new PrintWriter(new FileWriter(out + "/string_xrefs.tsv"));
    DataIterator di = l.getDefinedData(true);
    int n=0;
    while (di.hasNext()) {
      Data d = di.next();
      if (!d.hasStringValue()) continue;
      String s = String.valueOf(d.getValue());
      if (s.length() < 3) continue;
      StringBuilder sb = new StringBuilder();
      ReferenceIterator ri = rm.getReferencesTo(d.getAddress());
      Set<String> seen = new TreeSet<>();
      while (ri.hasNext()) {
        Reference r = ri.next();
        Function f = fm.getFunctionContaining(r.getFromAddress());
        seen.add(String.format("%08x/%s", r.getFromAddress().getOffset(), f==null? "-" : String.format("%08x", f.getEntryPoint().getOffset())));
      }
      pw.println(String.format("%08x\t%s\t%s", d.getAddress().getOffset(), s.replace("\n","\\n").replace("\t"," "), String.join(" ", seen)));
      n++;
    }
    pw.close();
    println("strings " + n);
    // call graph
    PrintWriter cg = new PrintWriter(new FileWriter(out + "/calls.tsv"));
    FunctionIterator it = fm.getFunctions(true);
    while (it.hasNext()) {
      Function f = it.next();
      Set<String> callees = new TreeSet<>();
      for (Function c : f.getCalledFunctions(monitor)) callees.add(String.format("%08x", c.getEntryPoint().getOffset()));
      cg.println(String.format("%08x\t%d\t%s", f.getEntryPoint().getOffset(), f.getBody().getNumAddresses(), String.join(" ", callees)));
    }
    cg.close();
  }
}
