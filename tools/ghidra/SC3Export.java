import ghidra.app.script.GhidraScript;
import ghidra.program.model.listing.*;
import ghidra.program.model.address.*;
import ghidra.program.model.symbol.*;
import java.io.*;

public class SC3Export extends GhidraScript {
  @Override
  public void run() throws Exception {
    String out = getScriptArgs().length > 0 ? getScriptArgs()[0] : "/tmp/ghidra_out";
    new File(out).mkdirs();
    PrintWriter fw = new PrintWriter(new FileWriter(out + "/functions.csv"));
    FunctionIterator it = currentProgram.getFunctionManager().getFunctions(true);
    int n = 0;
    while (it.hasNext()) {
      Function f = it.next();
      fw.println(String.format("%08x,%08x,%s", f.getEntryPoint().getOffset(), f.getBody().getNumAddresses(), f.getName()));
      n++;
    }
    fw.close();
    println("functions: " + n);
  }
}
