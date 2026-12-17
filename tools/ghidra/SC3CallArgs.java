import ghidra.app.script.GhidraScript;
import ghidra.program.model.listing.*;
import ghidra.program.model.address.*;
import ghidra.program.model.symbol.*;
import ghidra.program.model.lang.Register;
import ghidra.program.model.scalar.Scalar;
import java.io.*;
import java.util.*;

// args: outfile target1 target2 ...  prints every call site to target with constant args a0..a3 (best effort)
public class SC3CallArgs extends GhidraScript {
  static String rn(Register r){ if(r==null) return "?"; String n=r.getName(); return n.endsWith("_lo")? n.substring(0,n.length()-3): n; }
  Map<String, Long> regs;
  @Override
  public void run() throws Exception {
    String[] args = getScriptArgs();
    PrintWriter pw = new PrintWriter(new FileWriter(args[0]));
    AddressSpace sp = currentProgram.getAddressFactory().getDefaultAddressSpace();
    ReferenceManager rm = currentProgram.getReferenceManager();
    Listing l = currentProgram.getListing();
    FunctionManager fm = currentProgram.getFunctionManager();
    for (int i = 1; i < args.length; i++) {
      Address t = sp.getAddress(Long.parseLong(args[i].replace("0x",""),16));
      ReferenceIterator ri = rm.getReferencesTo(t);
      List<Address> sites = new ArrayList<>();
      while (ri.hasNext()) { Reference r = ri.next(); if (r.getReferenceType().isCall()) sites.add(r.getFromAddress()); }
      Collections.sort(sites);
      for (Address s : sites) {
        Map<String,Long> v = new HashMap<>();
        // walk back
        Instruction cur = l.getInstructionAt(s);
        List<Instruction> back = new ArrayList<>();
        Instruction p = cur == null ? null : cur.getPrevious();
        int n = 0;
        while (p != null && n < 40) {
          // stop at previous call/branch (not delay slot of the call itself)
          if (p.getFlowType().isJump() || p.getFlowType().isCall() || p.getFlowType().isTerminal() || p.getFlowType().isConditional()) break;
          back.add(0, p); p = p.getPrevious(); n++;
        }
        // delay slot
        Instruction ds = cur == null ? null : cur.getNext();
        List<Instruction> seq = new ArrayList<>(back);
        // note: instruction before jal could be the branch-delay; handled loosely
        if (ds != null) seq.add(ds);
        for (Instruction in : seq) {
          String m = in.getMnemonicString(); if (m.startsWith("_")) m = m.substring(1);
          try {
            if ((m.equals("addiu") || m.equals("daddiu") || m.equals("ori")) && in.getNumOperands() == 3) {
              String rd = rn(in.getRegister(0));
              Register rs = in.getRegister(1);
              Scalar sc = in.getScalar(2);
              if (rs != null && sc != null) {
                String rn = rn(rs);
                long base = rn.equals("zero") ? 0 : (v.containsKey(rn) ? v.get(rn) : Long.MIN_VALUE);
                if (base != Long.MIN_VALUE) {
                  long val = m.equals("ori") ? (base | sc.getUnsignedValue()) : base + sc.getSignedValue();
                  v.put(rd, val);
                } else v.remove(rd);
              }
            } else if (m.equals("li")) {
              Scalar sc = in.getScalar(1);
              if (sc != null) v.put(rn(in.getRegister(0)), sc.getSignedValue());
            } else if (m.equals("lui")) {
              v.put(rn(in.getRegister(0)), in.getScalar(1).getUnsignedValue() << 16);
            } else if (m.equals("or") || m.equals("move") || m.equals("daddu") || m.equals("addu")) {
              Register rd = in.getRegister(0);
              if (rd != null) {
                Register a = in.getNumOperands() > 1 ? in.getRegister(1) : null;
                Register b = in.getNumOperands() > 2 ? in.getRegister(2) : null;
                if (a != null && (b == null || rn(b).equals("zero")) && v.containsKey(rn(a))) v.put(rn(rd), v.get(rn(a)));
                else if (a != null && rn(a).equals("zero") && b != null && v.containsKey(rn(b))) v.put(rn(rd), v.get(rn(b)));
                else if (a != null && rn(a).equals("zero") && b == null) v.put(rn(rd), 0L);
                else v.remove(rn(rd));
              }
            } else {
              // other writes to registers: invalidate dest (first operand register) if it's a write
              if (in.getNumOperands() > 0 && in.getRegister(0) != null && !m.startsWith("s") && !m.startsWith("b")) v.remove(rn(in.getRegister(0)));
              else if (m.startsWith("sll")||m.startsWith("srl")||m.startsWith("sra")||m.startsWith("slt")) { if (in.getRegister(0)!=null) v.remove(rn(in.getRegister(0))); }
            }
          } catch (Exception e) {}
        }
        Function f = fm.getFunctionContaining(s);
        StringBuilder sb = new StringBuilder();
        sb.append(String.format("%08x\tcall %08x\tin %s", s.getOffset(), t.getOffset(), f==null?"-":String.format("%08x", f.getEntryPoint().getOffset())));
        for (String r : new String[]{"a0","a1","a2","a3"}) sb.append("\t").append(r).append("=").append(v.containsKey(r)? String.format("0x%x", v.get(r)) : "?");
        pw.println(sb);
      }
    }
    pw.close();
  }
}
