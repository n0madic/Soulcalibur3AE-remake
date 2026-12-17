import ghidra.app.script.GhidraScript;
import ghidra.program.model.listing.*;
import ghidra.program.model.address.*;
import ghidra.program.model.symbol.*;
import java.io.*;

public class SC3AllRefs extends GhidraScript {
  @Override
  public void run() throws Exception {
    String out = getScriptArgs()[0];
    PrintWriter pw = new PrintWriter(new FileWriter(out));
    ReferenceManager rm = currentProgram.getReferenceManager();
    FunctionManager fm = currentProgram.getFunctionManager();
    AddressIterator ai = rm.getReferenceSourceIterator(currentProgram.getMinAddress(), true);
    while (ai.hasNext()) {
      Address a = ai.next();
      for (Reference r : rm.getReferencesFrom(a)) {
        if (!r.getToAddress().isMemoryAddress()) continue;
        Function f = fm.getFunctionContaining(a);
        pw.println(String.format("%08x\t%08x\t%s\t%s", a.getOffset(), r.getToAddress().getOffset(), r.getReferenceType().getName(), f==null?"-":String.format("%08x", f.getEntryPoint().getOffset())));
      }
    }
    pw.close();
  }
}
