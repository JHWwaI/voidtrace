#!/usr/bin/env python3
import os, re, json, sys

GRYPE_DIR = sys.argv[1]  # 예: "/root/k8s_analysis/grype"
OUTFILE = sys.argv[2]    # 예: "/root/k8s_analysis/result_combined_logs.json"

# 1. 기존 result_combined_logs.json 불러오기 (없으면 {})
if os.path.exists(OUTFILE):
    with open(OUTFILE, "r", encoding="utf-8") as f:
        result = json.load(f)
else:
    result = {}

grype_data = {}

for fname in os.listdir(GRYPE_DIR):
    if not fname.endswith(".txt"):
        continue
    img = os.path.splitext(fname)[0]
    with open(os.path.join(GRYPE_DIR, fname), "r", encoding="utf-8") as f:
        lines = f.readlines()
    # 헤더 찾기
    header_idx = None
    for idx, line in enumerate(lines):
        if line.strip().startswith("NAME"):
            header_idx = idx
            break
    if header_idx is None:
        continue
    fields = re.split(r'\s{2,}', lines[header_idx].strip())
    counts = {"critical":0,"high":0,"medium":0,"low":0,"negligible":0}
    total = 0
    critical = []
    high = []
    for l in lines[header_idx+1:]:
        if not l.strip():
            continue
        items = re.split(r'\s{2,}', l.strip())
        if len(items)<7: continue
        d = dict(zip(fields, items))
        sev = d["SEVERITY"].lower()
        total += 1
        if sev in counts: counts[sev] += 1
        entry = {
            "name": d["NAME"],
            "version": d["INSTALLED"],
            "fixed_in": d.get("FIXED-IN",""),
            "cve": d["VULNERABILITY"]
        }
        if sev == "critical":
            critical.append(entry)
        elif sev == "high":
            high.append(entry)
    grype_data[img] = {
        "total_vuln_count": total,
        "summary": counts,
        "critical": critical,
        "high": high
    }

result["grype"] = grype_data

with open(OUTFILE, "w", encoding="utf-8") as f:
    json.dump(result, f, ensure_ascii=False, indent=2)
