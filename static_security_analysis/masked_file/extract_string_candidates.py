import json
import re
import argparse

def extract_strings(obj, results):
    if isinstance(obj, dict):
        for k, v in obj.items():
            if isinstance(k, str) and len(k) >= 4 and not k.startswith("CVE-"):
                results.append(k)
            extract_strings(v, results)
    elif isinstance(obj, list):
        for item in obj:
            extract_strings(item, results)
    elif isinstance(obj, str):
        if len(obj) >= 4 and not obj.startswith("CVE-"):
            results.append(obj)

def main():
    parser = argparse.ArgumentParser(description="JSON 파일에서 문자열 후보 추출")
    parser.add_argument("--input", required=True, help="입력 JSON 파일 경로")
    parser.add_argument("--output", required=True, help="출력 텍스트 파일 경로")
    args = parser.parse_args()

    with open(args.input, "r", encoding="utf-8") as f:
        data = json.load(f)

    string_candidates = []
    extract_strings(data, string_candidates)

    unique_candidates = sorted(set(string_candidates))

    with open(args.output, "w", encoding="utf-8") as f:
        for item in unique_candidates:
            f.write(item + "\n")

    print(f"✅ 문자열 후보 {len(unique_candidates)}건 추출 완료 → {args.output}")

if __name__ == "__main__":
    main()
