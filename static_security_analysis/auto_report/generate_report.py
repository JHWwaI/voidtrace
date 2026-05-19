import os
import argparse
import json
import requests

def call_gemini(api_key, model, input_file, prompt_file, output_file):
    # [1] 입력 파일 확장자에 따라 처리 분기
    _, ext = os.path.splitext(input_file)
    with open(prompt_file, 'r', encoding='utf-8') as pf:
        prompt = pf.read()

    if ext.lower() == ".json":
        with open(input_file, 'r', encoding='utf-8') as jf:
            data = json.load(jf)
        input_data_str = json.dumps(data, indent=2, ensure_ascii=False)
    else:
        with open(input_file, 'r', encoding='utf-8') as f:
            input_data_str = f.read()

    # [2] 프롬프트 구성
    final_prompt = f"{prompt}\n\n[입력 데이터]\n{input_data_str}"

    # [3] Gemini API 호출 설정
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={api_key}"
    headers = {"Content-Type": "application/json"}
    body = {
        "contents": [{"parts": [{"text": final_prompt}]}],
    }

    # [4] 요청 전송
    response = requests.post(url, headers=headers, json=body)

    # [5] 응답 원본 저장 (디버깅용)
    with open("auto_report/results/debug_gemini_raw.txt", "w", encoding="utf-8") as f:
        f.write(response.text)

    # [6] 에러 코드 핸들링
    if response.status_code != 200:
        raise Exception(f"❌ Gemini API Error {response.status_code} - {response.text}")

    # [7] 결과 파싱
    response_json = response.json()
    try:
        content = response_json["candidates"][0]["content"]
        if "parts" in content and isinstance(content["parts"], list):
            result_text = content["parts"][0]["text"]
        elif "text" in content:
            result_text = content["text"]
        else:
            raise KeyError("content에 'parts' 또는 'text'가 없음")
    except Exception as e:
        raise Exception(f"❌ Gemini 응답 파싱 실패: {e}\n응답 내용:\n{json.dumps(response_json, indent=2)}")

    # [8] JSON 코드블럭 제거
    result_text = result_text.strip()
    if result_text.startswith("```json"):
        result_text = result_text.replace("```json", "").replace("```", "").strip()

    # [9] 결과 저장
    with open(output_file, "w", encoding="utf-8") as f:
        f.write(result_text)

    print(f"✅ 결과 저장 완료: {output_file}")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--api_key', required=True)
    parser.add_argument('--model', required=True, help='사용할 Gemini 모델 ID (예: gemini-1.5-pro)')
    parser.add_argument('--input_file', required=True)
    parser.add_argument('--prompt_file', required=True)
    parser.add_argument('--output_file', required=True)
    args = parser.parse_args()

    print("Gemini API 호출 중...")
    call_gemini(args.api_key, args.model, args.input_file, args.prompt_file, args.output_file)

if __name__ == '__main__':
    main()
