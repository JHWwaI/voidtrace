import argparse
import os
import requests

# Gemini API 호출 함수
def ask_gemini(api_key, input_file, output_file):
    with open(input_file, "r", encoding="utf-8") as f:
        candidates = f.read().strip().splitlines()

    prompt = (
    "다음 문자열 목록은 Kubernetes 보안 진단 로그에서 추출한 값들입니다.\n"
    "이 중에서 개인정보로 판단되는 항목만 선별해 주세요.\n"
    "\n"
    "※ 반드시 아래 기준을 모두 적용해서 판단하세요.\n"
    "\n"
    "■ 개인정보란 다음을 포함합니다:\n"
    "- 한글 또는 영문 실명(예: 2~4자 한글 이름, 일반적 영문 이름)\n"
    "- 사람이름, 실명, 실명에서 유래된 문자열(예: 이름 기반 계정명, 네임스페이스명, 서비스계정명 등)\n"
    "- 사람이름을 포함하거나 사람이름처럼 보이는 모든 문자열 (네임스페이스, 서비스계정, 리소스 명칭 등 포함)\n"
    "- 이메일 주소,전화번호, 사용자 계정ID, 별명 등\n"
    "\n"
    "특히 아래 사항을 지켜야 합니다:\n"
    "- 시스템/조직/서비스의 명칭이라도, 사람이름이나 사람이름에서 유래된 경우(예: 네임스페이스, 서비스계정, ConfigMap, RoleBinding 등 Kubernetes 리소스 명칭)에 해당하면 반드시 개인정보로 간주하여 결과에 포함하세요.\n"
    "- 즉, 사람이름이나 사람이름 기반으로 보이는 값은 그 용도(네임스페이스, 서비스계정, 리소스 등)에 상관없이 전부 개인정보로 처리해야 합니다.\n"
    "- 기술 용어, 시스템 계정(admin, root 등), 팀/조직명, 서비스명(예: kube-system, default, monitoring, dev 등)은 제외합니다.\n"
    "\n"
    "결과는 반드시 JSON 배열만 출력하세요. 설명, 주석, 코드블럭(```) 등은 포함하지 마세요.\n"
    "개인정보가 없다면 빈 배열([])만 출력하세요.\n"
    f"[문자열 후보 목록]\n{candidates}"
    )

    headers = {"Content-Type": "application/json"}
    body = {
        "contents": [{"parts": [{"text": prompt}]}]
    }

    url = f"https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-pro-preview-05-06:generateContent?key={api_key}"
    response = requests.post(url, headers=headers, json=body)

    if response.status_code != 200:
        raise Exception(f"Gemini API 호출 실패: {response.status_code} - {response.text}")

    result_text = response.json()["candidates"][0]["content"]["parts"][0]["text"]
    result_text = result_text.strip()

    # 코드블럭 제거
    if result_text.startswith("```json"):
        result_text = result_text.removeprefix("```json").strip()
    if result_text.endswith("```"):
        result_text = result_text.removesuffix("```").strip()

    with open(output_file, "w", encoding="utf-8") as f:
        f.write(result_text)

    print(f"✅ 사용자 이름 후보 {output_file}에 저장 완료")

# 메인 함수
def main():
    parser = argparse.ArgumentParser(description="Gemini API로 사용자 이름 후보 추출")
    parser.add_argument("--input", required=True, help="입력 텍스트 파일 (한 줄당 하나의 문자열)")
    parser.add_argument("--output", required=True, help="출력 JSON 파일 (후보 목록)")
    parser.add_argument("--api_key", required=False, help="Gemini API 키 (환경변수 GEMINI_API_KEY가 기본)")
    args = parser.parse_args()

    api_key = args.api_key or os.environ.get("GEMINI_API_KEY")
    if not api_key:
        raise ValueError("Gemini API 키가 필요합니다. --api_key 또는 환경변수 GEMINI_API_KEY 설정")

    ask_gemini(api_key, args.input, args.output)

if __name__ == "__main__":
    main()
