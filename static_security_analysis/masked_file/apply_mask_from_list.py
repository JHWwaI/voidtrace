import json
import argparse
import re

def load_mask_keywords(json_path):
    with open(json_path, "r", encoding="utf-8") as f:
        return json.load(f)

def load_json_data(json_path):
    with open(json_path, "r", encoding="utf-8") as f:
        return json.load(f)

def save_json_data(json_path, data):
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)

def build_regex_pattern(keywords):
    return re.compile(r'\b(' + '|'.join(map(re.escape, keywords)) + r')\b', re.IGNORECASE)

def mask_sensitive_strings(obj, pattern):
    if isinstance(obj, dict):
        return {
            # key도 마스킹, value도 마스킹
            pattern.sub("***", k) if isinstance(k, str) else k: mask_sensitive_strings(v, pattern)
            for k, v in obj.items()
        }
    elif isinstance(obj, list):
        return [mask_sensitive_strings(item, pattern) for item in obj]
    elif isinstance(obj, str):
        return pattern.sub("***", obj)
    else:
        return obj

def main():
    parser = argparse.ArgumentParser(description="선택된 문자열을 JSON 파일 내에서 마스킹")
    parser.add_argument("--input", required=True, help="원본 JSON 파일 경로")
    parser.add_argument("--keywords", required=True, help="마스킹할 키워드 JSON 파일 경로")
    parser.add_argument("--output", required=True, help="마스킹된 JSON 출력 파일 경로")
    args = parser.parse_args()

    data = load_json_data(args.input)
    keywords = load_mask_keywords(args.keywords)

    if not keywords:
        print("⚠️ 마스킹 키워드가 비어 있습니다. 마스킹 없이 종료합니다.")
        save_json_data(args.output, data)
        return

    pattern = build_regex_pattern(keywords)
    masked_data = mask_sensitive_strings(data, pattern)
    save_json_data(args.output, masked_data)

    print(f"✅ 마스킹 완료 → {args.output}")

if __name__ == "__main__":
    main()
