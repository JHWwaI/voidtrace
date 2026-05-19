#!/bin/bash
set -euo pipefail

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m'

# --------- [권한 체크 및 환경 점검] ---------
if [[ $EUID -ne 0 ]]; then
   echo "============================================="
   echo "[!] 이 스크립트는 root (sudo) 권한이 필요합니다."
   echo "[!] 관리자 계정으로 다음과 같이 실행하세요:"
   echo ""
   echo "    sudo $0"
   echo ""
   echo "실행을 중단합니다."
   echo "============================================="
   exit 1
fi

echo "============================================="
echo "[✓] root 권한 확인 완료 (UID: $EUID)"

if ! command -v kubectl &> /dev/null; then
    echo "[!] kubectl 명령어가 시스템에 설치되어 있지 않습니다."
    echo "[!] 설치 후 다시 시도하세요."
    exit 1
fi

echo "---------------------------------------------"
echo "[+] 실행 사용자: $(whoami)"
echo "[+] 호스트 이름: $(hostname)"
echo "[+] 실행 시각 : $(date)"
echo "[+] kubectl 버전:"
if kubectl version --client &> /dev/null; then
    kubectl version --client | grep 'Client Version'
else
    echo "[!] kubectl 버전 확인 실패"
fi
echo "============================================="
echo ""

# --------- [실행 권한 부여 질의] ---------
ask_permission() {
  local FILES=(
    "static_security_analysis/K8s_analysis.sh"
    "static_security_analysis/auto_report.sh"
    "dynamic_threat_detection/K8s_dynamic_threat_detection.sh"
  )

  local NEEDS_PERMISSION=0

  for file in "${FILES[@]}"; do
    if [[ -f "$file" && ! -x "$file" ]]; then
      NEEDS_PERMISSION=1
      break
    fi
  done

  if [[ $NEEDS_PERMISSION -eq 1 ]]; then
    echo -e "${CYAN}[*] 일부 분석 스크립트에 실행 권한이 없습니다.${NC}"
    read -rp "▶ 실행 권한을 자동으로 설정하시겠습니까? (y/n): " grant
    if [[ "$grant" == "y" || "$grant" == "Y" ]]; then
      for file in "${FILES[@]}"; do
        [[ -f "$file" ]] && chmod +x "$file"
      done
      echo -e "${GREEN}[✓] 실행 권한 부여 완료${NC}"
    else
      echo -e "${RED}[!] 실행 권한이 없을 경우 실행 중 오류가 발생할 수 있습니다.${NC}"
    fi
  else
    echo -e "${GREEN}[✓] 모든 분석 스크립트에 이미 실행 권한이 있습니다.${NC}"
  fi
}

# --------- [설명서 출력] ---------
show_help() {
  echo -e "${CYAN}"
  echo "──────────────────────────────────────────────────────────────"
  echo "            VoidTrace 통합 보안 진단 시스템 (v1.0)"
  echo "──────────────────────────────────────────────────────────────"
  echo "📘 정적 분석 (Static Security Analysis)"
  echo " - Kubernetes 클러스터 구성 및 설정(CIS Benchmark 기반)"
  echo " - 이미지 취약점 점검 (SBOM 기반 Grype 분석)"
  echo " - 정책 기반 보안 상태 진단 (Kubescape)"
  echo " - Gemini 기반 AI 자동 보고서 생성"
  echo ""
  echo "🚨 동적 탐지 (Dynamic Threat Detection)"
  echo " - Falco 기반 시스템 호출 및 런타임 이상 행위 탐지"
  echo " - Suricata 기반 네트워크 패킷 침해 탐지 (IDS)"
  echo " - Filebeat 연동을 통한 Elasticsearch/Kibana 시각화 지원"
  echo ""
  echo "🧹 로그 정리"
  echo " - 2일 이상 지난 분석 로그 및 보고서 자동 삭제"
  echo " - 디렉토리: auto_report/logs, results, k8s_analysis, masked_file 등"
  echo ""
  echo "──────────────────────────────────────────────────────────────"
  echo -e "${NC}"
}

# --------- [로그 삭제] ---------
cleanup_old_logs() {
  echo -e "${CYAN}[*] 1일 이상 지난 로그 삭제 중...${NC}"

  TARGETS=(
    "./static_security_analysis/auto_report/logs"
    "./static_security_analysis/masked_file/masked_file_output"
    "./static_security_analysis/k8s_analysis"
    "./static_security_analysis/auto_report/results"
  )

  for DIR in "${TARGETS[@]}"; do
    if [ -d "$DIR" ]; then
      # 오래된 파일 삭제
      find "$DIR" -type f -mtime +0 -exec rm -f {} \;

      # 빈 하위 디렉토리 재귀적으로 삭제
      find "$DIR" -type d -empty -delete
    else
      echo "[*] 디렉토리 없음, 생략: $DIR"
    fi
  done

  echo -e "${GREEN}[✓] 로그 정리 완료${NC}"
}

# --------- [정적 분석 실행] ---------
run_static_analysis() {
  echo -e "${CYAN}[+] 정적 분석 시작${NC}"

  if [[ -f .env ]]; then
    echo -e "${CYAN}[*] .env 파일을 불러옵니다...${NC}"
    set -a
    source .env
    set +a
  else
    echo -e "${RED}[!] .env 파일이 존재하지 않습니다. 일부 변수는 누락될 수 있습니다.${NC}"
  fi

  (
    export $(grep -v '^#' .env | xargs)
    cd static_security_analysis
    bash ./K8s_analysis.sh
  )
}

# --------- [동적 분석 실행] ---------
run_dynamic_analysis() {
  echo -e "${CYAN}[+] 동적 분석 시작${NC}"
  (cd dynamic_threat_detection && bash ./K8s_dynamic_threat_detection.sh)
}

# --------- [메인 메뉴] ---------
main_menu() {
  show_help
  echo ""
  echo -e "${CYAN}무엇을 실행하시겠습니까?${NC}"
  echo "  [1] 정적 분석 (Kubernetes 설정, 이미지 취약점, 정책 진단)"
  echo "  [2] 동적 탐지 (Falco, Suricata 기반 런타임 위협 탐지)"
  echo "  [3] 하루 이상 지난 정적 분석 로그 정리만 수행"
  echo "  [0] 종료"
  echo ""
  while read -r -t 0; do read -r; done
  read -rp ">> 선택 (0-3): " choice

  case "$choice" in
    1)
      echo -e "${CYAN}[*] 정적 분석을 실행합니다...${NC}"
      run_static_analysis
      ;;
    2)
      echo -e "${CYAN}[*] 동적 분석을 실행합니다... (로그 정리는 실행할때마다 자동 수행 됩니다.)${NC}"
      run_dynamic_analysis
      ;;
    3)
      echo -e "${CYAN}[*] 하루 이상 지난 정적 분석 로그만 정리합니다...${NC}"
      cleanup_old_logs
      ;;
    0)
      echo -e "${GREEN}[✓] 종료합니다.${NC}"
      exit 0
      ;;
    *)
      echo -e "${RED}[!] 잘못된 입력입니다. 다시 선택해주세요.${NC}"
      main_menu
      ;;
  esac
}

# --------- [실행 흐름 시작] ---------
ask_permission
while true; do
  main_menu
done
