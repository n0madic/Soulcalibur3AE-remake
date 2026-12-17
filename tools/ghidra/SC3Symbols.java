import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.symbol.*;
import java.io.*;

// Applies names from a symbols CSV (columns: a10_address,b03_address,name,confidence,port_status,notes).
// args: <csv> <addressColumn: 0 = A10 address, 1 = B03 address>.  Rows with an empty address are skipped.
public class SC3Symbols extends GhidraScript {
  @Override
  public void run() throws Exception {
    String[] args = getScriptArgs();
    int col = Integer.parseInt(args[1]);
    AddressSpace sp = currentProgram.getAddressFactory().getDefaultAddressSpace();
    int n = 0;
    try (BufferedReader r = new BufferedReader(new FileReader(args[0]))) {
      String line = r.readLine();                       // header
      while ((line = r.readLine()) != null) {
        String[] f = line.split(",", 6);
        if (f.length < 5 || f[col].isEmpty()) continue;
        Address a = sp.getAddress(Long.parseLong(f[col].replace("0x", ""), 16));
        String name = f[2];
        Function fn = currentProgram.getFunctionManager().getFunctionAt(a);
        if (fn != null) fn.setName(name, SourceType.USER_DEFINED);
        else currentProgram.getSymbolTable().createLabel(a, name, SourceType.USER_DEFINED);
        n++;
      }
    }
    println("symbols applied: " + n);
  }
}
