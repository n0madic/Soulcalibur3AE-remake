import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.mem.*;
import ghidra.program.model.lang.*;
import java.math.BigInteger;

// Optional script args (build B03 values, see doc 02 section 6.6): <dataStart> <bssStart> <bssSize> <gp> <entry,entry,...> (hex, no 0x needed).
// No args = build A10.
public class SC3Setup extends GhidraScript {
  private static long hex(String s) { return Long.parseUnsignedLong(s.replace("0x", ""), 16); }

  @Override
  public void run() throws Exception {
    String[] args = getScriptArgs();
    long dataAt = 0x38ca18L, bssAt = 0x4e5080L, bssSize = 0x77310L, gpVal = 0x4ecef0L;
    long[] entries = {0x100000L, 0x100250L, 0x322ea8L};
    if (args.length >= 5) {
      dataAt = hex(args[0]); bssAt = hex(args[1]); bssSize = hex(args[2]); gpVal = hex(args[3]);
      String[] e = args[4].split(",");
      entries = new long[e.length];
      for (int i = 0; i < e.length; i++) entries[i] = hex(e[i]);
    }
    Memory mem = currentProgram.getMemory();
    AddressSpace sp = currentProgram.getAddressFactory().getDefaultAddressSpace();
    MemoryBlock main = mem.getBlock(sp.getAddress(0x100000L));
    println("block " + main.getName() + " " + main.getStart() + " " + main.getEnd());
    // split code/data
    Address dataStart = sp.getAddress(dataAt);
    mem.split(main, dataStart);
    MemoryBlock code = mem.getBlock(main.getStart());
    code.setName(".text");
    code.setExecute(true); code.setWrite(false); code.setRead(true);
    MemoryBlock data = mem.getBlock(dataStart);
    data.setName(".data");
    data.setExecute(false); data.setWrite(true); data.setRead(true);
    MemoryBlock bss = mem.createUninitializedBlock(".bss", sp.getAddress(bssAt), bssSize, false);
    bss.setRead(true); bss.setWrite(true); bss.setExecute(false);
    // gp
    Register gp = currentProgram.getLanguage().getRegister("gp");
    currentProgram.getProgramContext().setValue(gp, sp.getAddress(0x100000L), sp.getAddress(bssAt + bssSize), BigInteger.valueOf(gpVal));
    println("gp set");
    // entry points
    for (long e : entries) {
      Address a = sp.getAddress(e);
      disassemble(a);
      createFunction(a, null);
    }
  }
}
