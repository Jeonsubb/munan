#!/usr/bin/env python3
"""String Catalog에 영어 번역을 넣는다.
usage: python3 -I apply.py <Localizable.xcstrings> <en.json> [--dump-missing <out.json>]
en.json은 {"한국어 원문(키)": "English"} 형태다. 키는 String Catalog의 키와 글자 단위로 같아야 한다."""
import json, sys

catalog_path, en_path = sys.argv[1], sys.argv[2]
catalog = json.load(open(catalog_path, encoding="utf-8"))
try:
    en = json.load(open(en_path, encoding="utf-8"))
except FileNotFoundError:
    en = {}
missing = []
for key, entry in catalog["strings"].items():
    if key.strip() == "" or key in ("%@", "%lld", "%@ %@"):
        continue
    text = en.get(key)
    if text is None:
        missing.append(key)
        continue
    entry.setdefault("localizations", {})["en"] = {"stringUnit": {"state": "translated", "value": text}}
json.dump(catalog, open(catalog_path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
print(f"{catalog_path}: {len(catalog['strings'])} keys, {len(missing)} without English")
if "--dump-missing" in sys.argv:
    out = sys.argv[sys.argv.index("--dump-missing") + 1]
    json.dump({k: "" for k in missing}, open(out, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
