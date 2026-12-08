import subprocess, re, json

print("Parsing objdump --macho --objc-meta-data...")
p = subprocess.Popen(["objdump", "--macho", "--objc-meta-data", "/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
stdout, stderr = p.communicate()

classes = {}
current_class = None
lines = stdout.splitlines()

for i, line in enumerate(lines):
    # Match class name: "        name           0x1004d8a40 _TtC19WindowManager_macOS11AppDelegate"
    m_cls = re.search(r"^\s{8}name\s+0x[0-9a-f]+\s+([a-zA-Z0-9_\$]+)", line)
    if m_cls:
        cname = m_cls.group(1)
        current_class = cname
        if current_class not in classes:
            classes[current_class] = {"ivars": []}
        continue
    
    # Match ivar name: "            name      0x1004e15b4 environment"
    m_ivar = re.search(r"^\s{12}name\s+0x[0-9a-f]+\s+([a-zA-Z0-9_]+)", line)
    if m_ivar and current_class:
        classes[current_class]["ivars"].append(m_ivar.group(1))

print(f"Parsed {len(classes)} classes.")

# Demangle class names using swift-demangle
p_demangle = subprocess.Popen(["xcrun", "swift-demangle"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
demangled_text, _ = p_demangle.communicate("\n".join(classes.keys()))
demangled_names = demangled_text.splitlines()

demangled_dict = {}
for (raw, d), (_, data) in zip(zip(classes.keys(), demangled_names), classes.items()):
    demangled_dict[d] = {
        "raw_name": raw,
        "ivars": data["ivars"]
    }

with open("/Users/barut/OmniBlack/.agents/teamwork/explorer_wm_survey_binaries_1/wm_app_classes_ivars.json", "w") as f:
    json.dump(demangled_dict, f, indent=2)

print("Saved wm_app_classes_ivars.json")
for c, d in sorted(demangled_dict.items()):
    ivs = d["ivars"]
    if ivs:
        print(f"\nClass: {c} ({len(ivs)} ivars)")
        for iv in ivs:
            print(f"   - {iv}")
