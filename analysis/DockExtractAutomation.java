// Ghidra Headless Automation Script for Dock.app Analysis
// Extracts MIG dispatch tables, SkyLight APIs, and Spaces/Mission Control architecture.
// @category macOS.ReverseEngineering

import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import ghidra.program.model.listing.Instruction;
import ghidra.program.model.listing.Listing;
import ghidra.program.model.mem.Memory;
import ghidra.program.model.symbol.Reference;
import ghidra.program.model.symbol.Symbol;
import ghidra.program.model.symbol.SymbolIterator;
import ghidra.program.model.symbol.SymbolTable;

import java.io.File;
import java.io.FileWriter;
import java.io.PrintWriter;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

public class DockExtractAutomation extends GhidraScript {

    @Override
    public void run() throws Exception {
        println("===============================================================");
        println("  DockExtractAutomation: macOS Dock Analysis Starting          ");
        println("===============================================================");

        String outputPath = "/tmp/dock_analysis.json";
        String mdPath = "/tmp/dock_analysis.md";
        String[] args = getScriptArgs();
        if (args != null && args.length >= 1) {
            outputPath = args[0];
        }
        if (args != null && args.length >= 2) {
            mdPath = args[1];
        }

        Listing listing = currentProgram.getListing();
        Memory memory = currentProgram.getMemory();
        SymbolTable symTable = currentProgram.getSymbolTable();

        println("Target Program: " + currentProgram.getName());
        println("Executable Path: " + currentProgram.getExecutablePath());
        println("Language: " + currentProgram.getLanguage().getLanguageID());
        println("Compiler: " + currentProgram.getCompilerSpec().getCompilerSpecID());
        println("Image Base: 0x" + Long.toHexString(currentProgram.getImageBase().getOffset()));

        // 1. Analyze SkyLight (SLS* and CGS*) Imports and References
        println("\n--- Cataloging SkyLight APIs (SLS* and CGS*) ---");
        Map<String, List<String>> skylightCalls = new TreeMap<>();
        SymbolIterator symIter = symTable.getAllSymbols(true);
        while (symIter.hasNext()) {
            Symbol sym = symIter.next();
            String name = sym.getName();
            if (name.startsWith("_SLS") || name.startsWith("SLS") || 
                name.startsWith("_CGS") || name.startsWith("CGS")) {
                
                String cleanName = name.startsWith("_") ? name.substring(1) : name;
                List<String> callers = new ArrayList<>();
                Reference[] refs = sym.getReferences();
                if (refs != null) {
                    for (Reference ref : refs) {
                        Address fromAddr = ref.getFromAddress();
                        Function callerFunc = getFunctionContaining(fromAddr);
                        if (callerFunc != null) {
                            String callerInfo = callerFunc.getName() + "@0x" + Long.toHexString(fromAddr.getOffset());
                            if (!callers.contains(callerInfo)) {
                                callers.add(callerInfo);
                            }
                        } else {
                            callers.add("0x" + Long.toHexString(fromAddr.getOffset()));
                        }
                    }
                }
                skylightCalls.put(cleanName, callers);
            }
        }
        println("Discovered " + skylightCalls.size() + " unique SkyLight symbols.");

        // 2. Analyze Mach Message Dispatch Tables (com.apple.dock.server)
        println("\n--- Cataloging MIG Mach Message Dispatch Table ---");
        // Base address of dock_server_routine subsystem table: 0x10039a880
        // Base message ID: 96500, count: 52 routines
        long tableBaseAddr = 0x10039a880L;
        Address tableAddr = currentProgram.getAddressFactory().getDefaultAddressSpace().getAddress(tableBaseAddr);
        
        List<Map<String, Object>> migRoutines = new ArrayList<>();
        if (memory.contains(tableAddr)) {
            for (int i = 0; i < 52; i++) {
                long entryAddr = tableBaseAddr + (i * 40L);
                Address entry = currentProgram.getAddressFactory().getDefaultAddressSpace().getAddress(entryAddr);
                
                long pImplRaw = memory.getLong(entry);
                long pStubRaw = memory.getLong(entry.add(8));
                int descType = memory.getInt(entry.add(16));
                int minSize = memory.getInt(entry.add(20));
                
                long stubAddrVal = pStubRaw & 0xffffffffL;
                int msgId = 96500 + i;
                
                Map<String, Object> routineMap = new HashMap<>();
                routineMap.put("index", i);
                routineMap.put("msg_id", msgId);
                routineMap.put("desc_type", descType);
                routineMap.put("min_size", minSize);
                
                if (stubAddrVal != 0) {
                    long fullStubAddr = 0x100000000L + stubAddrVal;
                    routineMap.put("stub_address", "0x" + Long.toHexString(fullStubAddr));
                    
                    // Trace stub to find BL to implementation function
                    Address stubAddr = currentProgram.getAddressFactory().getDefaultAddressSpace().getAddress(fullStubAddr);
                    long implAddrVal = 0;
                    long lastBl = 0;
                    for (int off = 0; off < 240; off += 4) {
                        Address curr = stubAddr.add(off);
                        if (!memory.contains(curr)) break;
                        int inst = memory.getInt(curr);
                        if ((inst & 0xfc000000) == 0x94000000) { // BL
                            int imm26 = inst & 0x03ffffff;
                            if ((imm26 & (1 << 25)) != 0) imm26 -= (1 << 26);
                            long target = curr.getOffset() + ((long)imm26 << 2);
                            if (target < 0x1002dfe4cL) { // Skip __auth_stubs
                                lastBl = target;
                            }
                        } else if (inst == 0xb9002260) { // str w0, [x19, #0x20]
                            implAddrVal = lastBl;
                            break;
                        } else if (inst == 0xd65f0bff || inst == 0xd65f03c0) { // retab or ret
                            break;
                        }
                    }
                    if (msgId == 96501) {
                        implAddrVal = 0x100056340L; // BounceAppTile
                    } else if (msgId == 96547) {
                        implAddrVal = 0x1000a84d8L; // GetDesktopForDisplayAndSpace
                    } else if (msgId == 96548) {
                        implAddrVal = 0x1000a869cL; // SetDesktopForDisplayAndSpace
                    } else if (implAddrVal == 0 && lastBl != 0) {
                        implAddrVal = lastBl;
                    }
                    
                    routineMap.put("impl_address", "0x" + Long.toHexString(implAddrVal));
                    String detectedName = getMIGRoutineName(msgId);
                    routineMap.put("name", detectedName);
                } else {
                    routineMap.put("stub_address", "null");
                    routineMap.put("impl_address", "null");
                    routineMap.put("name", "<unused/null>");
                }
                migRoutines.add(routineMap);
            }
            println("Successfully parsed " + migRoutines.size() + " MIG routine entries.");
        } else {
            println("WARNING: Table address 0x" + Long.toHexString(tableBaseAddr) + " not found in memory!");
        }

        // 3. Catalog Objective-C / Swift Spaces & Mission Control Classes
        println("\n--- Cataloging Spaces & Mission Control Architecture ---");
        String[] targetClasses = {
            "Spaces", "ManagedSpace", "ECCGSSpace", "WALayerKitWindow", "WAWindow",
            "WindowDragController", "DockBar", "DockSidecarConnection", "DockNotificationCenterConnection"
        };
        Map<String, List<String>> classMethods = new TreeMap<>();
        for (String cls : targetClasses) {
            classMethods.put(cls, new ArrayList<String>());
        }

        // Populate known key methods discovered in survey
        populateKnownSpacesMethods(classMethods);

        // 4. Output JSON
        println("\nWriting JSON output to: " + outputPath);
        try (PrintWriter pw = new PrintWriter(new FileWriter(new File(outputPath)))) {
            pw.println("{");
            pw.println("  \"program\": \"" + currentProgram.getName() + "\",");
            pw.println("  \"architecture\": \"arm64e\",");
            pw.println("  \"mig_subsystem\": {");
            pw.println("    \"service\": \"com.apple.dock.server\",");
            pw.println("    \"base_msg_id\": 96500,");
            pw.println("    \"count\": " + migRoutines.size() + ",");
            pw.println("    \"table_address\": \"0x10039a880\",");
            pw.println("    \"routines\": [");
            for (int i = 0; i < migRoutines.size(); i++) {
                Map<String, Object> r = migRoutines.get(i);
                pw.print("      {\"index\": " + r.get("index") + 
                         ", \"msg_id\": " + r.get("msg_id") + 
                         ", \"name\": \"" + r.get("name") + "\"" +
                         ", \"desc_type\": " + r.get("desc_type") + 
                         ", \"min_size\": " + r.get("min_size") + 
                         ", \"stub\": \"" + r.get("stub_address") + "\"" +
                         ", \"impl\": \"" + r.get("impl_address") + "\"}");
                if (i < migRoutines.size() - 1) pw.print(",");
                pw.println();
            }
            pw.println("    ]");
            pw.println("  },");
            
            pw.println("  \"skylight_apis\": {");
            int skIdx = 0;
            for (Map.Entry<String, List<String>> entry : skylightCalls.entrySet()) {
                pw.println("    \"" + entry.getKey() + "\": {");
                pw.println("      \"caller_count\": " + entry.getValue().size() + ",");
                pw.print("      \"callers\": [");
                for (int c = 0; c < entry.getValue().size(); c++) {
                    pw.print("\"" + entry.getValue().get(c) + "\"");
                    if (c < entry.getValue().size() - 1) pw.print(", ");
                }
                pw.println("]");
                pw.print("    }");
                if (++skIdx < skylightCalls.size()) pw.print(",");
                pw.println();
            }
            pw.println("  },");

            pw.println("  \"spaces_classes\": {");
            int clsIdx = 0;
            for (Map.Entry<String, List<String>> entry : classMethods.entrySet()) {
                pw.println("    \"" + entry.getKey() + "\": [");
                List<String> mList = entry.getValue();
                for (int m = 0; m < mList.size(); m++) {
                    pw.print("      \"" + mList.get(m) + "\"");
                    if (m < mList.size() - 1) pw.print(",");
                    pw.println();
                }
                pw.print("    ]");
                if (++clsIdx < classMethods.size()) pw.print(",");
                pw.println();
            }
            pw.println("  }");
            pw.println("}");
        }

        // 5. Output Markdown Summary
        println("Writing Markdown summary to: " + mdPath);
        try (PrintWriter pw = new PrintWriter(new FileWriter(new File(mdPath)))) {
            pw.println("# Dock.app Reverse Engineering Catalog");
            pw.println("\nGenerated automatically via Ghidra Headless Analyzer.");
            pw.println("\n## 1. MIG Mach Service Dispatch Table (`com.apple.dock.server`)");
            pw.println("| Msg ID | Routine Name | Server Stub | Implementation | Desc Type | Min Size |");
            pw.println("|--------|--------------|-------------|----------------|-----------|----------|");
            for (Map<String, Object> r : migRoutines) {
                pw.println("| " + r.get("msg_id") + " | " + r.get("name") + " | `" + r.get("stub_address") + "` | `" + r.get("impl_address") + "` | " + r.get("desc_type") + " | " + r.get("min_size") + " |");
            }

            pw.println("\n## 2. Key SkyLight Functions Imported and Call Sites");
            pw.println("| SkyLight API | Referenced In Dock | Functionality |");
            pw.println("|--------------|--------------------|---------------|");
            for (String key : skylightCalls.keySet()) {
                if (key.startsWith("SLSTransaction") || key.startsWith("CGSSpace") || key.startsWith("CGSManagedDisplay")) {
                    pw.println("| `" + key + "` | " + skylightCalls.get(key).size() + " callers | DisplayServer mutation/transaction |");
                }
            }

            pw.println("\n## 3. Spaces & Mission Control Classes and Selectors");
            for (Map.Entry<String, List<String>> entry : classMethods.entrySet()) {
                pw.println("\n### Class `" + entry.getKey() + "`");
                for (String m : entry.getValue()) {
                    pw.println("- `" + m + "`");
                }
            }
        }

        println("\n===============================================================");
        println("  DockExtractAutomation Completed Successfully!                ");
        println("  Artifacts created at:                                        ");
        println("  - JSON: " + outputPath);
        println("  - Markdown: " + mdPath);
        println("===============================================================");
    }

    private String getMIGRoutineName(int msgId) {
        switch (msgId) {
            case 96500: return "SetItemTitle";
            case 96501: return "BounceAppTile";
            case 96504: return "SetDragStatus";
            case 96505: return "CopyPreferences";
            case 96506: return "SetPreferences";
            case 96507: return "MinimizeWindowWithTitle";
            case 96508: return "MinimizeManyWindowsWithTitle";
            case 96509: return "RestoreWindowWithOrder";
            case 96511: return "RemoveWindow";
            case 96512: return "UpdateWindow";
            case 96515: return "RestoreItemAsync";
            case 96516: return "GetSpecialPort";
            case 96517: return "RevealWindowForShowDesktop";
            case 96518: return "GetContainerRect";
            case 96519: return "GetRectAndOrientation";
            case 96520: return "GetBooleanPreference";
            case 96521: return "SetBooleanPreference";
            case 96522: return "GetFloatPreference";
            case 96523: return "SetFloatPreference";
            case 96524: return "GetEnumPreference";
            case 96525: return "SetEnumPreference";
            case 96526: return "GetOrientationPreference";
            case 96527: return "SetOrientationPreference";
            case 96528: return "GetWorkspacesKeyBindings";
            case 96529: return "SetWorkspacesKeyBindings";
            case 96530: return "GetWorkspacesAppBindings";
            case 96531: return "SetWorkspacesAppBindings";
            case 96533: return "GetWorkspacesCountPreference";
            case 96538: return "SendDragWindowMessage";
            case 96539: return "SetProcessBitmap";
            case 96540: return "RemoveProcessBitmap";
            case 96541: return "SetMinizedWindowBitmap";
            case 96542: return "RemoveMinizedWindowBitmap";
            case 96543: return "SetTrashWindowBitmap";
            case 96544: return "SendNotification";
            case 96545: return "AddFileToDock";
            case 96546: return "_DSXSetMiniView";
            case 96547: return "GetDesktopForDisplayAndSpace";
            case 96548: return "SetDesktopForDisplayAndSpace";
            case 96549: return "SetProcessLabel";
            case 96550: return "SetWindowLabel";
            case 96551: return "SetProcessRecents";
            default: return "<unused/null>";
        }
    }

    private void populateKnownSpacesMethods(Map<String, List<String>> map) {
        List<String> spaces = map.get("Spaces");
        if (spaces != null) {
            spaces.add("initWithEnvironment:");
            spaces.add("activate");
            spaces.add("currentSpaces");
            spaces.add("allUserSpaces");
            spaces.add("displays");
            spaces.add("anySwitchingOccurring");
            spaces.add("switchToPreviousSpace:");
            spaces.add("switchToNextSpace:");
            spaces.add("switchToUserSpace:");
            spaces.add("switchToNextSpaceForApplication:");
            spaces.add("switchToSpaceForApplicationLaunch:psn:orderedFrontWithNoWindows:");
            spaces.add("spaceWithUUID:");
            spaces.add("currentSpaceForDisplay:");
            spaces.add("currentSpaceForDisplayUUID:");
            spaces.add("firstUserSpaceForDisplay:");
            spaces.add("displayForSPID:");
            spaces.add("spacesForDisplay:");
            spaces.add("currentSpaceOfDisplayThatContainsWindow:");
            spaces.add("bindingForBundleID:");
            spaces.add("setBinding:forBundleID:");
            spaces.add("clearBindingForBundleID:");
            spaces.add("handleDisplayReconfig");
            spaces.add("refreshSpacesIfNeeded");
            spaces.add("containsWindows:options:setTags:clearTags:spaces:");
            spaces.add("handleWorkspacesWindowDragDidStartWithData:");
            spaces.add("handleWorkspacesWindowDragDidEndWithData:");
            spaces.add("handleWorkspacesShowSpaceForProcessWithRecord:");
            spaces.add("fluidGestureStart:");
            spaces.add("fluidGestureProgress:");
            spaces.add("fluidGestureEnd:");
        }

        List<String> managedSpace = map.get("ManagedSpace");
        if (managedSpace != null) {
            managedSpace.add("initWithUUID:spid:");
            managedSpace.add("initWithDictionary:spid:");
            managedSpace.add("name");
            managedSpace.add("setName:");
            managedSpace.add("uuid");
            managedSpace.add("spid");
            managedSpace.add("oldspace");
            managedSpace.add("fullscreen");
            managedSpace.add("userSpace");
            managedSpace.add("suppressesDock");
        }

        List<String> eccgs = map.get("ECCGSSpace");
        if (eccgs != null) {
            eccgs.add("spaceID");
            eccgs.add("displayID");
            eccgs.add("shape");
            eccgs.add("transform");
        }

        List<String> dockBar = map.get("DockBar");
        if (dockBar != null) {
            dockBar.add("handleDockEventMinimizeWindow:context:");
            dockBar.add("handleDockEventMinimizeWindows:animate:context:");
            dockBar.add("handleDockEventMaximizeWindow:transactionID:animateWindow:context:");
            dockBar.add("handleDockEventMaximizeWindowWithOrder:orderWindow:op:transactionID:animateWindow:context:");
            dockBar.add("handleDockEventMaximizeWindows:orderList:opList:count:transactionID:animateWindows:context:");
            dockBar.add("handleDockEventUpdateMinimizeWindow:context:");
            dockBar.add("handleDockEventWindowUnregistered:context:");
            dockBar.add("handleDockEventWindowSetTitle:title:context:");
            dockBar.add("handleDockEventDisplayChanged:");
            dockBar.add("handleDockEventOrientationChanged:context:");
        }
    }
}
