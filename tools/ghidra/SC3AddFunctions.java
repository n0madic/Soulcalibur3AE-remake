import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;

// Creates functions at the given entry points (hex args), for code that auto-analysis missed
// (e.g. functions reached only through tables that the game relocates at run time).  Skips existing functions.
public class SC3AddFunctions extends GhidraScript {
  @Override
  public void run() throws Exception {
    AddressSpace sp = currentProgram.getAddressFactory().getDefaultAddressSpace();
    int n = 0;
    for (String s : getScriptArgs()) {
      Address a = sp.getAddress(Long.parseLong(s.replace("0x", ""), 16));
      if (currentProgram.getFunctionManager().getFunctionAt(a) != null) continue;
      disassemble(a);
      if (createFunction(a, null) != null) n++;
    }
    println("functions added: " + n);
  }
}
