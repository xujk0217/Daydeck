"""Asks the compiler for every text in the interface and checks that each has an English translation."""
import glob, json, os, platform, re, subprocess, sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
work = os.path.join(sys.argv[1], "strings")
os.makedirs(work, exist_ok=True)
built = subprocess.run(["xcrun", "swiftc", *os.environ.get("DAYDECK_SWIFT_FLAGS", "").split(), "-swift-version", "5", "-target", platform.machine() + "-apple-macosx15.0",
                "-module-cache-path", os.path.join(sys.argv[1], "cache"), "-module-name", "Daydeck", "-Onone", "-emit-module", "-o", os.path.join(work, "Daydeck.swiftmodule"),
                "-emit-localized-strings", "-emit-localized-strings-path", work, *glob.glob(os.path.join(root, "Sources/*/*.swift"))], stderr=subprocess.PIPE, text=True)
if built.returncode:
    sys.exit("\n".join([line for line in built.stderr.splitlines() if "error:" in line] or [built.stderr[-3000:]]))
chinese = re.compile("[\u4e00-\u9fff]")
used, places = set(), set()
for path in glob.glob(os.path.join(work, "*.stringsdata")):
    report = json.load(open(path))
    for rows in report.get("tables", {}).values():
        for row in rows:
            if chinese.search(row["key"]):
                used.add(row["key"])
                places.add((os.path.basename(report["source"]), row["location"]["startingLine"], row["key"]))
unescape = lambda text: text.replace('\\n', '\n').replace('\\"', '"').replace('\\\\', '\\')
english = {}
for line in open(os.path.join(root, "Resources/en.lproj/Localizable.strings"), encoding="utf-8"):
    match = re.fullmatch(r'"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";\n?', line)
    if match:
        english[unescape(match[1])] = unescape(match[2])

# A plain string the compiler did not recognise as interface text stays in Chinese, even if the same words are translated
# elsewhere. So every place counts, not just every text. Lines that match `data` hold data, not interface.
literal = re.compile(r'(?<![#"\\])"([^"\\\n]*[\u4e00-\u9fff][^"\\\n]*)"')
data = re.compile(r'has\(|pick\(|hints = |shortcut = |logTitles = |static let counties|"嘉義市", "嘉義縣"|"(Asia|Europe|America)/|^\s*//|localizedName')
loose = []
for path in glob.glob(os.path.join(root, "Sources/*/*.swift")):
    if path.endswith("CWAWeather.swift"):
        continue
    for number, line in enumerate(open(path, encoding="utf-8"), 1):
        if not data.search(line):
            loose += [f"{os.path.basename(path)}:{number} {text}" for text in literal.findall(line)
                      if (os.path.basename(path), number, text) not in places]

format_parts = re.compile(r"%(?:lld|@|d|%)")
problems = [f"no English: {key}" for key in sorted(used - set(english))]
problems += [f"placeholders differ: {key}" for key, value in english.items() if format_parts.findall(key) != format_parts.findall(value)]
problems += [f"still Chinese: {key}" for key, value in english.items() if chinese.search(value)]
problems += [f"cannot be translated, wrap it in L(): {text}" for text in loose]
if problems:
    print("FAIL Translations", *problems, sep="\n")
    sys.exit(1)
print(f"Translations  PASS: {len(used)} texts in English")
