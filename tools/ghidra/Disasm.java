import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import java.io.*;

// args: outfile addr1 addr2 ...   (addr hex): the instruction listing of the function containing each address
// (address, mnemonic and operands; where Ghidra knows no function, 400 instructions from the address).  An argument
// start-end (end excluded) lists that range word by word, disassembling what Ghidra left out (jump table cases); the
// run is read-only, so the project keeps nothing of it.
public class Disasm extends GhidraScript {
    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        PrintWriter pw = new PrintWriter(new FileWriter(args[0]));
        AddressSpace sp = currentProgram.getAddressFactory().getDefaultAddressSpace();
        Listing listing = currentProgram.getListing();
        for (int i = 1; i < args.length; i++) {
            if (args[i].contains("-")) {
                String[] r = args[i].split("-");
                Address a = sp.getAddress(Long.parseLong(r[0].replace("0x", ""), 16));
                Address z = sp.getAddress(Long.parseLong(r[1].replace("0x", ""), 16));
                pw.println("// ===== range " + a + " .. " + z);
                for (Address p = a; p.compareTo(z) < 0; p = p.add(4)) {
                    if (listing.getInstructionAt(p) == null) disassemble(p);
                    Instruction ins = listing.getInstructionAt(p);
                    pw.println(p + "  " + (ins != null ? ins.toString() : "??"));
                }
                continue;
            }
            Address ad = sp.getAddress(Long.parseLong(args[i].replace("0x", ""), 16));
            Function f = currentProgram.getFunctionManager().getFunctionContaining(ad);
            pw.println("// ===== " + (f != null ? f.getName() + " @ " + f.getEntryPoint() : "no function at " + ad));
            InstructionIterator it = f != null ? listing.getInstructions(f.getBody(), true) : listing.getInstructions(ad, true);
            int n = 0;
            while (it.hasNext() && (f != null || n < 400)) {
                Instruction ins = it.next();
                pw.println(ins.getAddress() + "  " + ins.toString());
                n++;
            }
        }
        pw.close();
    }
}
