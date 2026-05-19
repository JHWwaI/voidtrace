#!/bin/bash

# ===== 컬러/이모지/스타일 =====
RED='\033[0;31m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
BLUE='\033[1;34m'
CYAN='\033[1;36m'
BOLD='\033[1m'
RESET='\033[0m'

CHECK="✅"
WARN="⚠️"
CROSS="❌"
INFO="ℹ️"
ARROW="➜"

divider() { echo -e "${CYAN}--------------------------------------------------------------${RESET}"; }
box() {
    echo -e "${BOLD}${BLUE}╔════════════════════════════════════════════════════════════╗${RESET}"
    echo -e "${BOLD}${BLUE}║ $1${RESET}"
    echo -e "${BOLD}${BLUE}╚════════════════════════════════════════════════════════════╝${RESET}"
}

# [0] 인자로 전달된 결과 디렉토리 확인
if [ $# -lt 1 ]; then
  echo -e "${RED}${CROSS} [!] 사용법: $0 <결과 디렉토리 경로>${RESET}"
  exit 1
fi

BASE_DIR="$1" 

print_dependency_check() {
  local REQUIRED_TOOLS=(python3 pip3 jq curl lsof)
  local OPTIONAL_TOOLS=()

  local MISSING_REQUIRED=()
  local INSTALLED_OPTIONAL=()

  box " 필수 시스템 도구 점검 중... "

  for TOOL in "${REQUIRED_TOOLS[@]}"; do
    if ! command -v "$TOOL" &>/dev/null; then
      MISSING_REQUIRED+=("$TOOL")
    fi
  done

  if [[ ${#MISSING_REQUIRED[@]} -eq 0 ]]; then
    echo -e "${GREEN}${CHECK} 모든 필수 도구가 설치되어 있습니다.${RESET}"
  else
    echo -e "${YELLOW}${WARN} 누락된 필수 도구: ${RED}${MISSING_REQUIRED[*]}${RESET}"
    while true; do
      read -rp "$(echo -e "${BOLD}❓ 설치하시겠습니까? (yes/no): ${RESET}")" CONFIRM
      case "$CONFIRM" in
        yes)
          echo -e "${INFO} ${ARROW} 설치 중...${RESET}"
          sudo apt update && sudo apt install -y "${MISSING_REQUIRED[@]}"
          break
          ;;
        no)
          echo -e "${RED}⛔ 설치를 건너뜁니다. 일부 기능이 작동하지 않을 수 있습니다.${RESET}"
          break
          ;;
        *)
          echo -e "${YELLOW}${WARN} 'yes' 또는 'no'로 입력해주세요.${RESET}"
          ;;
      esac
    done
  fi

  echo ""
  echo -e "${CYAN}🛠️  [참고] 선택 도구 상태:${RESET}"
  for TOOL in "${OPTIONAL_TOOLS[@]}"; do
    if command -v "$TOOL" &>/dev/null; then
      echo -e "   ${GREEN}${CHECK} $TOOL${RESET}"
    else
      echo -e "   ${RED}⛔ $TOOL${RESET} (선택 사항, 필요 시 수동 설치)"
    fi
  done
  divider
}

check_python_dependencies() {
  box " Python 및 모듈 점검 중... "
  local REQUIRED_PKG=("python3:python3" "python3-pip:pip3" "jq:jq" "lsof:lsof" "nohup:nohup")
  local PYTHON_MODULES=(requests flask)
  local MISSING_PKG=()
  local MISSING_PYMODULES=()

  for pair in "${REQUIRED_PKG[@]}"; do
    PKG="${pair%%:*}"
    CMD="${pair##*:}"
    if ! command -v "$CMD" &>/dev/null; then
      MISSING_PKG+=("$PKG")
    fi
  done

  for module in "${PYTHON_MODULES[@]}"; do
    python3 -c "import $module" 2>/dev/null || MISSING_PYMODULES+=("$module")
  done

  if [[ ${#MISSING_PKG[@]} -eq 0 ]]; then
    echo -e "${GREEN}${CHECK} 모든 시스템 패키지 설치됨${RESET}"
  else
    echo -e "${YELLOW}${WARN} 누락된 시스템 패키지: ${RED}${MISSING_PKG[*]}${RESET}"
    while true; do
      read -rp "$(echo -e "${BOLD}❓ 설치하시겠습니까? (yes/no): ${RESET}")" CONFIRM
      case "$CONFIRM" in
        yes)
          sudo apt update && sudo apt install -y "${MISSING_PKG[@]}"
          break
          ;;
        no)
          echo -e "${RED}⛔ 설치를 건너뜁니다.${RESET}"
          break
          ;;
        *)
          echo -e "${YELLOW}${WARN} 'yes' 또는 'no'로 입력해주세요.${RESET}"
          ;;
      esac
    done
  fi

  if [[ ${#MISSING_PYMODULES[@]} -eq 0 ]]; then
    echo -e "${GREEN}${CHECK} 모든 Python 모듈 설치됨${RESET}"
  else
    echo -e "${YELLOW}${WARN} 누락된 Python 모듈: ${RED}${MISSING_PYMODULES[*]}${RESET}"
    while true; do
      read -rp "$(echo -e "${BOLD}❓ pip로 설치하시겠습니까? (yes/no): ${RESET}")" CONFIRM
      case "$CONFIRM" in
        yes)
          pip3 install "${MISSING_PYMODULES[@]}"
          break
          ;;
        no)
          echo -e "${RED}⛔ 설치를 건너뜁니다.${RESET}"
          break
          ;;
        *)
          echo -e "${YELLOW}${WARN} 'yes' 또는 'no'로 입력해주세요.${RESET}"
          ;;
      esac
    done
  fi
  divider
}

verify_all_dependencies() {
  box " 🚀 의존성 점검 및 설치 여부 확인 "
  print_dependency_check
  check_python_dependencies
  echo -e "${GREEN}${CHECK} 의존성 점검 완료${RESET}\n"
}

# ───── [환경변수 로딩: .env] ─────
verify_all_dependencies

API_KEY="${GEMINI_API_KEY:?환경변수 GEMINI_API_KEY가 설정되지 않았습니다}"
COMBINED_JSON="${BASE_DIR}"
LOG_DIR="auto_report/logs"
RESULT_DIR="auto_report/results"
PROMPT_DIR="auto_report/prompts"
FLASK_DIR="auto_report/security_flask_app"

mkdir -p "$LOG_DIR" "$RESULT_DIR"

divider
box " Gemini 분석 자동화 시작 "
divider

echo -e "${BLUE}[1] 로그 분리 중...${RESET}"
jq '.["kube-bench"]' "$COMBINED_JSON" > "$LOG_DIR/kube_bench_input.json"
jq '.["kubescape"]' "$COMBINED_JSON" > "$LOG_DIR/kubescape_input.json"
jq '.["grype"]' "$COMBINED_JSON" > "$LOG_DIR/grype_input.json"

echo -e "${CYAN}[2] Gemini 분석 시작...${RESET}"

echo -e "${BOLD}${INFO}  [2-1] kube-bench 분석 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$LOG_DIR/kube_bench_input.json" \
  --prompt_file "$PROMPT_DIR/kube_bench_summary_prompt.txt" \
  --output_file "$RESULT_DIR/kube_bench_summary.txt"

echo -e "${YELLOW}  kube-bench 요약 대기중...${RESET}"
sleep 60
echo -e "${BOLD}${INFO}  [2-1] kube-bench 요약 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$RESULT_DIR/kube_bench_summary.txt" \
  --prompt_file "$PROMPT_DIR/kube_bench_prompt.txt" \
  --output_file "$RESULT_DIR/checklist_kubebench.json"

echo -e "${YELLOW}  kubescape 분석 대기중...${RESET}"
sleep 60
echo -e "${BOLD}${INFO}  [2-2] kubescape 분석 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$LOG_DIR/kubescape_input.json" \
  --prompt_file "$PROMPT_DIR/kubescape_summary_prompt.txt" \
  --output_file "$RESULT_DIR/kubescape_summary.txt"

echo -e "${YELLOW}  kubescape 요약 대기중...${RESET}"
sleep 60
echo -e "${BOLD}${INFO}  [2-2] kubescape 요약 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$RESULT_DIR/kubescape_summary.txt" \
  --prompt_file "$PROMPT_DIR/kubescape_prompt.txt" \
  --output_file "$RESULT_DIR/checklist_kubescape.json"

echo -e "${YELLOW}  grype 분석 대기중...${RESET}"
sleep 60
echo -e "${BOLD}${INFO}  [2-3] grype 분석 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$LOG_DIR/grype_input.json" \
  --prompt_file "$PROMPT_DIR/grype_summary_prompt.txt" \
  --output_file "$RESULT_DIR/grype_summary.txt"

echo -e "${YELLOW}  grype 요약 대기중...${RESET}"
sleep 60
echo -e "${BOLD}${INFO}  [2-3] grype 요약 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$RESULT_DIR/grype_summary.txt" \
  --prompt_file "$PROMPT_DIR/grype_prompt.txt" \
  --output_file "$RESULT_DIR/checklist_grype.json"

echo -e "${YELLOW}  ISMS-P 분석 대기중...${RESET}"
sleep 60
echo -e "${BOLD}${INFO}  [2-4] ISMS-P 분석 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$COMBINED_JSON" \
  --prompt_file "$PROMPT_DIR/isms_p_summary_prompt.txt" \
  --output_file "$RESULT_DIR/isms_p_summary.txt"

echo -e "${YELLOW}  ISMS-P 요약 대기중...${RESET}"
sleep 60
echo -e "${BOLD}${INFO}  [2-4] ISMS-P 요약 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$RESULT_DIR/isms_p_summary.txt" \
  --prompt_file "$PROMPT_DIR/isms_p_prompt.txt" \
  --output_file "$RESULT_DIR/checklist_isms_p.json"

echo -e "${YELLOW}  CSAP 분석 대기중...${RESET}"
sleep 60
echo -e "${BOLD}${INFO}  [2-5] CSAP 분석 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$COMBINED_JSON" \
  --prompt_file "$PROMPT_DIR/csap_summary_promt.txt" \
  --output_file "$RESULT_DIR/csap_summary.txt"

echo -e "${YELLOW}  CSAP 요약 대기중...${RESET}"
sleep 60
echo -e "${BOLD}${INFO}  [2-5] CSAP 요약 중...${RESET}"
python3 auto_report/generate_report.py \
  --api_key "$API_KEY" \
  --model "gemini-2.5-pro-preview-05-06" \
  --input_file "$RESULT_DIR/csap_summary.txt" \
  --prompt_file "$PROMPT_DIR/csap_prompt.txt" \
  --output_file "$RESULT_DIR/checklist_csap.json"  

divider
box " Flask 앱 상태 확인 및 실행 "
divider

# IP 유효성 검사 함수
is_valid_ip() {
  local ip=$1
  if [[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
    IFS='.' read -r -a octets <<< "$ip"
    for octet in "${octets[@]}"; do
      if ((octet < 0 || octet > 255)); then
        return 1
      fi
    done
    return 0
  else
    return 1
  fi
}

is_local_ip() {
  local ip=$1
  # 0.0.0.0은 모든 인터페이스 의미 → 예외적으로 허용
  if [[ "$ip" == "0.0.0.0" ]]; then
    return 0
  fi
  # 현재 서버가 가진 IP 중에 있는지 검사
  if hostname -I | tr ' ' '\n' | grep -Fxq "$ip"; then
    return 0
  else
    return 1
  fi
}

# 포트 유효성 검사 함수
is_valid_port() {
  local port=$1
  if [[ "$port" =~ ^[0-9]+$ ]] && ((port >= 1 && port <= 65535)); then
    return 0
  else
    return 1
  fi
}

# 사용자 IP 입력
while true; do
  while read -r -t 0; do read -r; done
  echo -e "${BOLD}${CYAN}[?] Flask 앱을 어떤 IP 주소에 바인딩할까요?${RESET}"
  echo -e "    - 예: 127.0.0.1 (로컬에서만 접속 허용)"
  echo -e "    - 예: 0.0.0.0 (외부 접속 허용, 방화벽 설정 필요)"
  echo -e "    - ${WARN} 반드시 이 서버가 실제 가지고 있는 IP만 입력하세요.${RESET}"
  read -rp "$(echo -e "${BOLD}>> 입력 (기본: 0.0.0.0): ${RESET}")" FLASK_HOST
  FLASK_HOST="${FLASK_HOST:-0.0.0.0}"

  if is_valid_ip "$FLASK_HOST" && is_local_ip "$FLASK_HOST"; then
    echo -e "${GREEN}${CHECK} [Flask] 입력된 IP: $FLASK_HOST${RESET}"
    break
  else
    echo -e "${RED}${WARN} 유효하지 않은 IP 형식입니다. 다시 입력해주세요.${RESET}"
  fi
done

# 사용자 포트 입력 (중복 체크 포함)
while true; do
  while read -r -t 0; do read -r; done
  read -rp "$(echo -e "${BOLD}${CYAN}[?] 사용할 포트 번호를 입력하세요 (1~65535, 기본값: 5000): ${RESET}")" FLASK_PORT
  FLASK_PORT="${FLASK_PORT:-5000}"

  if ! is_valid_port "$FLASK_PORT"; then
    echo -e "${RED}${WARN} 유효하지 않거나, 범위 초과입니다. 다시 입력해주세요.${RESET}"
    continue
  fi

  if lsof -i TCP:"$FLASK_PORT" -sTCP:LISTEN -t >/dev/null; then
    echo -e "${YELLOW}${WARN} 포트 $FLASK_PORT 는 이미 사용 중입니다. 다른 포트를 입력해주세요.${RESET}"
    continue
  fi

  echo -e "${GREEN}${CHECK} [Flask] 사용할 포트: $FLASK_PORT${RESET}"
  break
done

cd "$FLASK_DIR"
echo -e "${GREEN}${INFO} [Flask] 서버 실행 중... (Ctrl+C로 종료)${RESET}"
flask run --host="$FLASK_HOST" --port="$FLASK_PORT"
