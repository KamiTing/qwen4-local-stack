import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.DecompInterface;
import ghidra.program.model.symbol.SymbolIterator;
import ghidra.program.model.listing.Function;

public class StaticInventory extends GhidraScript {
    @Override
    protected void run() throws Exception {
        println("FORMAT " + currentProgram.getExecutableFormat());
        println("LANGUAGE " + currentProgram.getLanguageID());
        SymbolIterator imports = currentProgram.getSymbolTable().getExternalSymbols();
        for (int i = 0; i < 100 && imports.hasNext(); i++) {
            println("IMPORT " + imports.next().getName(true));
        }
        DecompInterface decompiler = new DecompInterface();
        try {
            if (!decompiler.openProgram(currentProgram)) return;
            int listed = 0, decompiled = 0;
            for (Function function : currentProgram.getFunctionManager().getFunctions(true)) {
                if (++listed > 150 || monitor.isCancelled()) break;
                println("FUNCTION " + function.getEntryPoint() + " " + function.getName());
                if (decompiled >= 8 || function.isThunk()) continue;
                decompiled++;
                var result = decompiler.decompileFunction(function, 8, monitor);
                if (result.decompileCompleted()) {
                    String code = result.getDecompiledFunction().getC();
                    println(code.substring(0, Math.min(code.length(), 3200)));
                }
            }
        } finally {
            decompiler.dispose();
        }
    }
}
