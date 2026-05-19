#!/bin/bash
set -euo pipefail

# ===== [컬러/이모지/스타일] =====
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

divider() { echo -e "${CYAN}-------------------------------------------------------------${RESET}"; }
box() {
    echo -e "${BOLD}${BLUE}╔═══════════════════════════════════════════════════════════╗${RESET}"
    echo -e "${BOLD}${BLUE}║ $1${RESET}"
    echo -e "${BOLD}${BLUE}╚═══════════════════════════════════════════════════════════╝${RESET}"
}

box " Kubernetes 정적 분석 자동화 스크립트 (by VoidTrace) "
divider

# --------- [권한 체크 및 환경 점검] ---------
if [[ $EUID -ne 0 ]]; then
   echo -e "${RED}${CROSS} [!] 이 스크립트는 root (sudo) 권한이 필요합니다.${RESET}"
   echo -e "${YELLOW}${ARROW} 관리자 계정으로 다음과 같이 실행하세요:${RESET}"
   echo -e "${BOLD}    sudo $0${RESET}"
   divider
   exit 1
fi

echo -e "${GREEN}${CHECK} root 권한 확인 완료 (UID: $EUID)${RESET}"

if ! command -v kubectl &> /dev/null; then
    echo -e "${RED}${CROSS} [!] kubectl 명령어가 시스템에 설치되어 있지 않습니다.${RESET}"
    echo -e "${YELLOW}[!] 설치 후 다시 시도하세요.${RESET}"
    divider
    exit 1
fi

divider
echo -e "${BOLD}${YELLOW}실행 사용자:${RESET} $(whoami)"
echo -e "${BOLD}${YELLOW}호스트 이름 :${RESET} $(hostname)"
echo -e "${BOLD}${YELLOW}실행 시각   :${RESET} $(date)"
divider

# --------- [결과 저장 경로 설정] ---------
BASE_DIR="$(pwd)"
FINAL_DIR="${BASE_DIR}/k8s_analysis"

echo -e "${BOLD}${INFO} 현재 디렉토리: ${BASE_DIR}${RESET}"
echo -e "${BOLD}${INFO} 결과 저장 디렉토리: ${FINAL_DIR}${RESET}"
divider

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
RESULT_DIR="${FINAL_DIR}/analysis_$TIMESTAMP"
SYFT_DIR="${RESULT_DIR}/syft"
GRYPE_DIR="${RESULT_DIR}/grype"
KUBESCAPE_DIR="${RESULT_DIR}/kubescape"
KUBEBENCH_DIR="${RESULT_DIR}/kube-bench"

mkdir -p "$RESULT_DIR"

sanitize_filename() {
  echo "$1" | sed -E 's/[^a-zA-Z0-9._-]/_/g'
}

print_dependency_check() {
  local REQUIRED_TOOLS=(python3 pip3 jq curl lsof kubectl)
  local OPTIONAL_TOOLS=(kubescape syft grype)
  declare -A TOOL_DESC=(
    [python3]="Python 기반 스크립트 실행 (필수)"
    [pip3]="Python 패키지 설치 도구"
    [jq]="JSON 파일 파싱용 CLI 도구"
    [curl]="API 통신 및 리소스 다운로드 도구"
    [lsof]="파일 및 포트 사용 정보 확인"
    [kubectl]="Kubernetes 클러스터 제어 CLI"
    [kubescape]="K8s 정책 구성 점검 도구"
    [syft]="이미지 SBOM 생성 도구"
    [grype]="컨테이너 이미지 취약점 분석 도구"
  )
  declare -A APT_PACKAGE_NAME=( [pip3]="python3-pip" )
  local MISSING_REQUIRED=()
  local INSTALLED_OPTIONAL=()

  echo -e "${CYAN}🔍 [1] 필수 시스템 도구 점검 중...${RESET}\n"
  for TOOL in "${REQUIRED_TOOLS[@]}"; do
    if ! command -v "$TOOL" &>/dev/null; then
      MISSING_REQUIRED+=("$TOOL")
    fi
  done
  if [[ ${#MISSING_REQUIRED[@]} -eq 0 ]]; then
    echo -e "${GREEN}${CHECK} 모든 필수 도구가 설치되어 있습니다.${RESET}"
  else
    echo -e "${YELLOW}${WARN} 누락된 필수 도구:${RESET}"
    for TOOL in "${MISSING_REQUIRED[@]}"; do
      echo -e "   - ${RED}$TOOL${RESET} : ${TOOL_DESC[$TOOL]:-설명없음}"
    done
    echo ""
    while true; do
      read -rp "$(echo -e "${BOLD}❓ 누락된 도구를 설치하시겠습니까? (yes/no): ${RESET}")" CONFIRM
      case "$CONFIRM" in
        yes)
          echo -e "${INFO} 🔧 설치 중...${RESET}"
          local APT_INSTALL_LIST=()
          for TOOL in "${MISSING_REQUIRED[@]}"; do
            APT_INSTALL_LIST+=("${APT_PACKAGE_NAME[$TOOL]:-$TOOL}")
          done
          sudo apt update && sudo apt install -y "${APT_INSTALL_LIST[@]}"
          break
          ;;
        no)
          echo -e "${RED}⛔ 설치를 건너뜁니다. 일부 기능이 작동하지 않을 수 있습니다.${RESET}"
          break
          ;;
        *)
          echo -e "${YELLOW}⚠️ 'yes' 또는 'no'로 입력해주세요.${RESET}"
          ;;
      esac
    done
  fi

  echo ""
  echo -e "${CYAN}🛠️  [2] 선택 도구 상태:${RESET}"
  for TOOL in "${OPTIONAL_TOOLS[@]}"; do
    if command -v "$TOOL" &>/dev/null; then
      echo -e "   ${GREEN}${CHECK} $TOOL${RESET} : ${TOOL_DESC[$TOOL]:-설명없음}"
    else
      echo -e "   ${RED}⛔ $TOOL${RESET} : ${TOOL_DESC[$TOOL]:-설명없음} (선택 사항)"
    fi
  done
  echo ""
  echo -e "${INFO} 참고: 선택 도구(kubescape, syft, grype)는 실제 실행 시 자동으로 설치됩니다.${RESET}"
  echo -e "      위 목록은 현재 설치 상태만 나타냅니다.\n"
}

check_and_install_tool() {
  local TOOL=$1
  local URL=$2
  if ! command -v "$TOOL" &>/dev/null; then
    echo -e "${YELLOW}[+] $TOOL 설치 중...${RESET}"
    curl -sSfL "$URL" | sh -s -- -b /usr/local/bin
    echo -e "${GREEN}[✓] $TOOL 설치 완료${RESET}"
  else
    echo -e "${GREEN}[✓] $TOOL 이미 설치됨${RESET}"
  fi
}

run_kubebench() {
  mkdir -p "$KUBEBENCH_DIR"
  echo -e "${BLUE}[+] kube-bench DaemonSet을 배포할 네임스페이스를 입력하세요 (기본값: kube-system)${RESET}"
  read -rp "$(echo -e "${BOLD}[?] 네임스페이스 입력: ${RESET}")" NAMESPACE
  NAMESPACE="${NAMESPACE:-kube-system}"
  echo -e "${GREEN}[+] 사용된 네임스페이스: $NAMESPACE${RESET}"

  KUBEBENCH_YAML="${RESULT_DIR}/kube-bench-daemonset.yaml"
cat <<EOF > "$KUBEBENCH_YAML"
apiVersion: v1
kind: ServiceAccount
metadata:
  name: kube-bench
  namespace: $NAMESPACE
---
apiVersion: apps/v1
kind: DaemonSet
metadata:
  name: kube-bench
  namespace: $NAMESPACE
  labels:
    app: kube-bench
spec:
  selector:
    matchLabels:
      app: kube-bench
  template:
    metadata:
      labels:
        app: kube-bench
    spec:
      serviceAccountName: kube-bench
      tolerations:
        - operator: Exists
      hostPID: true
      restartPolicy: Always
      containers:
      - name: kube-bench
        image: aquasec/kube-bench:latest
        command:
          - /bin/bash
          - -c
          - |
            ROLE=""
            if [ ! -f /etc/kubernetes/manifests/kube-apiserver.yaml ]; then
              ROLE="node"
            else
              ROLE="master"
            fi
            export KUBEBENCH_NODE_ROLE="\$ROLE"
            kube-bench run
        securityContext:
          privileged: true
        volumeMounts:
          - name: etc-kubernetes
            mountPath: /etc/kubernetes
            readOnly: true
          - name: var-lib-etcd
            mountPath: /var/lib/etcd
            readOnly: true
          - name: etc-systemd
            mountPath: /etc/systemd
            readOnly: true
          - name: var-lib-kubelet
            mountPath: /var/lib/kubelet
            readOnly: true
          - name: usr-bin
            mountPath: /usr/local/mount-from-host/bin
            readOnly: true
          - name: etc-containerd
            mountPath: /etc/containerd
            readOnly: true
      volumes:
        - name: etc-kubernetes
          hostPath: { path: /etc/kubernetes }
        - name: var-lib-etcd
          hostPath: { path: /var/lib/etcd }
        - name: etc-systemd
          hostPath: { path: /etc/systemd }
        - name: var-lib-kubelet
          hostPath: { path: /var/lib/kubelet }
        - name: usr-bin
          hostPath: { path: /usr/local/bin }
        - name: etc-containerd
          hostPath: { path: /etc/containerd }
EOF

  echo -e "${BLUE}[+] kube-bench DaemonSet 배포 중...${RESET}"
  kubectl apply -f "$KUBEBENCH_YAML"
  sleep 20

  PODS=$(kubectl get pods -n "$NAMESPACE" -l app=kube-bench -o jsonpath='{.items[*].metadata.name}')
  for POD in $PODS; do
    NODE=$(kubectl get pod -n "$NAMESPACE" "$POD" -o jsonpath='{.spec.nodeName}' 2>/dev/null || true)
    if [[ -z "$NODE" ]]; then
      echo -e "${YELLOW}[!] 노드 이름 확인 실패. Pod 이름으로 로그 저장: $POD${RESET}"
      NODE="$POD"
    fi

    LOG_FILE="$KUBEBENCH_DIR/${NODE}.log"
    echo -e "${BLUE}[+] 로그 저장: $LOG_FILE${RESET}"
    kubectl logs -n "$NAMESPACE" "$POD" > "$LOG_FILE"
  done

  kubectl delete -f "$KUBEBENCH_YAML"
  echo -e "${GREEN}[✓] kube-bench 결과 저장 완료${RESET}"
}

run_kubescape() {
  mkdir -p "$KUBESCAPE_DIR"

  if ! command -v kubescape &> /dev/null; then
    echo -e "${YELLOW}[+] kubescape 설치 중...${RESET}"
    curl -s https://raw.githubusercontent.com/armosec/kubescape/master/install.sh | /bin/bash
    echo -e "${GREEN}[✓] kubescape 설치 완료${RESET}"
  fi

  echo -e "${BLUE}[+] Kubescape 실행 중...${RESET}"
  if kubescape scan --format json --output "$KUBESCAPE_DIR/kubescape_result.json"; then
    echo -e "${GREEN}[✓] Kubescape JSON 결과 저장 완료${RESET}"
    jq . "$KUBESCAPE_DIR/kubescape_result.json" > "$KUBESCAPE_DIR/kubescape_result_pretty.json"
    echo -e "${GREEN}[✓] 포맷된 결과 저장 완료: $KUBESCAPE_DIR/kubescape_result_pretty.json${RESET}"
  else
    echo -e "${RED}[!] Kubescape 실행 실패${RESET}" | tee -a "$RESULT_DIR/error.log"
  fi
}

run_grype() {
  mkdir -p "$SYFT_DIR" "$GRYPE_DIR"
  check_and_install_tool syft https://raw.githubusercontent.com/anchore/syft/main/install.sh
  check_and_install_tool grype https://raw.githubusercontent.com/anchore/grype/main/install.sh

  echo -e "${BLUE}[+] Syft + Grype 이미지 목록 수집 중...${RESET}"
  IMAGES=$(kubectl get pods --all-namespaces -o jsonpath='{..image}' | tr ' ' '\n' | sort | uniq)
  TOTAL=$(echo "$IMAGES" | wc -l)
  echo -e "${GREEN}[+] $TOTAL개 이미지 발견됨${RESET}"
  echo ""

  i=0
  for IMAGE in $IMAGES; do
    i=$((i+1))
    SAFE_NAME=$(sanitize_filename "$IMAGE")
    echo -e "${BLUE}[${i}/${TOTAL}] 이미지 분석: $IMAGE${RESET}"

    echo -e "  ${CYAN}[>] Syft 분석...${RESET}"
    if timeout 180 syft "$IMAGE" -o table > "$SYFT_DIR/$SAFE_NAME.txt" 2>/dev/null; then
      echo -e "    ${GREEN}[✓] Syft 완료${RESET}"
    else
      echo -e "    ${RED}[!] Syft 실패: $IMAGE${RESET}" | tee -a "$RESULT_DIR/error.log"
    fi

    echo -e "  ${CYAN}[>] Grype 분석...${RESET}"
    if timeout 300 grype "$IMAGE" -o table > "$GRYPE_DIR/$SAFE_NAME.txt" 2>/dev/null; then
      echo -e "    ${GREEN}[✓] Grype 완료${RESET}"
    else
      echo -e "    ${RED}[!] Grype 실패: $IMAGE${RESET}" | tee -a "$RESULT_DIR/error.log"
    fi

    CRITICAL=$(grep -c " Critical" "$GRYPE_DIR/$SAFE_NAME.txt" || true)
    HIGH=$(grep -c " High" "$GRYPE_DIR/$SAFE_NAME.txt" || true)
    MEDIUM=$(grep -c " Medium" "$GRYPE_DIR/$SAFE_NAME.txt" || true)
    LOW=$(grep -c " Low" "$GRYPE_DIR/$SAFE_NAME.txt" || true)
    NEGLIGIBLE=$(grep -c " Negligible" "$GRYPE_DIR/$SAFE_NAME.txt" || true)
    TOTAL_VULN=$((CRITICAL + HIGH + MEDIUM + LOW + NEGLIGIBLE))
    echo -e "    요약: 총 $TOTAL_VULN 개의 취약점 (Critical: $CRITICAL, High: $HIGH, Medium: $MEDIUM, Low: $LOW, Negligible: $NEGLIGIBLE)"
    echo ""
  done
}

generate_combined_logs_json() {
  while read -r -t 0; do read -r; done
  local OUTFILE="${RESULT_DIR}/result_combined_logs.json"
  echo "{}" > "$OUTFILE"

  # 타임스탬프
  jq --arg ts "$TIMESTAMP" '. + {timestamp: $ts}' "$OUTFILE" > "$OUTFILE.new" && mv "$OUTFILE.new" "$OUTFILE"

  # kube-bench 로그 통합
  for FILE in "$KUBEBENCH_DIR"/*.log; do
    NODE=$(basename "$FILE" .log)
    CONTENTS=$(jq -R -s 'split("\n") | map(select(length > 0))' "$FILE")
    jq --arg node "$NODE" --argjson lines "$CONTENTS" \
      '.["kube-bench"] += {($node): $lines}' "$OUTFILE" > "$OUTFILE.new" && mv "$OUTFILE.new" "$OUTFILE"
  done

  # Kubescape 결과 통합
  if [[ -f "$KUBESCAPE_DIR/kubescape_result.json" ]]; then
    jq --slurpfile kube "$KUBESCAPE_DIR/kubescape_result.json" \
      '. + {kubescape: $kube[0]}' "$OUTFILE" > "$OUTFILE.new" && mv "$OUTFILE.new" "$OUTFILE"
  fi

  # Grype 결과 table(txt) 통합
  # for FILE in "$GRYPE_DIR"/*.txt; do
  #   [[ "$FILE" == *"summary"* ]] && continue
  #   IMG=$(basename "$FILE" .txt)
  #   SAFE_IMG=$(sanitize_filename "$IMG")
  #   jq --arg img "$SAFE_IMG" --rawfile content "$FILE" \
  #     '.["grype"] += {($img): $content}' "$OUTFILE" > "$OUTFILE.new" && mv "$OUTFILE.new" "$OUTFILE"
  # done

  python3 parse_and_merge_grype.py "$GRYPE_DIR" "$RESULT_DIR/result_combined_logs.json"

  rm -rf "$RESULT_DIR/kube-bench" \
        "$RESULT_DIR/syft" \
        "$RESULT_DIR/grype" \
        "$RESULT_DIR/kubescape"
        
  echo -e "${GREEN}[✓] 전체 로그 통합 JSON 저장 완료: $OUTFILE${RESET}"
}

check_and_mask_sensitive_info() {
  set -a
  source .env 2>/dev/null || true
  set +a

  MASK_DIR="masked_file/masked_file_output"
  mkdir -p "$MASK_DIR"

  local COMBINED_JSON="$1/result_combined_logs.json"
  local CANDIDATE_TXT="$MASK_DIR/candidate_strings.txt"
  local USERNAME_JSON="$MASK_DIR/username_candidates.json"
  local MASKED_JSON="$MASK_DIR/result_combined_logs_masked.json"

  echo ""
  echo -e "${YELLOW}⚠️ 보안 진단 로그에는 실수로 입력한 사용자 이름, 이메일, 홈 디렉토리 경로 등이 포함되어 있을 수 있습니다.${RESET}"
  echo "   예시: gildong-admin, honggildong@corp.com, /home/jaehwan/..."
  echo ""
  echo -e "${YELLOW}📌 이러한 항목들을 자동으로 '***' 형식으로 마스킹 처리할 수 있습니다.${RESET}"
  echo "   단, 마스킹 시 AI 기반 분석 정확도에 일부 영향을 줄 수 있으며,"
  echo "   리소스를 추적하거나 경로를 직접 수정하기 어려워질 수도 있습니다."
  echo ""
  echo "💡 추천: 우선 [no]로 분석한 후, 민감한 정보가 실제 포함되어 있다면 수동 수정 후 마스킹을 진행하는 것이 좋습니다."
  echo ""
  read -rp "$(echo -e "${BOLD}[?] 개인정보 비식별 처리를 진행할까요? (yes/no): ${RESET}")" MASK_CHOICE

  if [[ "$MASK_CHOICE" == "yes" ]]; then
    echo -e "${YELLOW}[+] 문자열 후보 추출 중...${RESET}"
    python3 masked_file/extract_string_candidates.py --input "$COMBINED_JSON" --output "$CANDIDATE_TXT"

    echo -e "${YELLOW}[+] Gemini로 사용자 이름 후보 판별 중...${RESET}"
    python3 masked_file/ask_llm_is_username.py --input "$CANDIDATE_TXT" --output "$USERNAME_JSON"
    rm -f "$CANDIDATE_TXT"

    MATCHED_COUNT=$(jq 'length' "$USERNAME_JSON" 2>/dev/null || echo 0)
    echo ""
    echo -e "${CYAN}🔍 Gemini가 식별한 사용자/개인정보 키워드 수: $MATCHED_COUNT 개${RESET}"

    if (( MATCHED_COUNT > 0 )); then
      echo -e "${YELLOW}[!] 아래 항목이 개인정보(이름/계정 등)로 식별됨:${RESET}"
      jq -r '.[]' "$USERNAME_JSON" | nl
    else
      echo -e "${GREEN}[!] 개인정보로 식별된 문자열이 없습니다.${RESET}"
    fi

    # 마스킹 재선택
    echo ""
    while read -r -t 0; do read -r; done
    read -rp "$(echo -e "${BOLD}[?] 해당 항목들을 실제로 마스킹 처리할까요? (yes/no): ${RESET}")" FINAL_MASK_CHOICE

    if [[ "$FINAL_MASK_CHOICE" == "yes" ]]; then
      echo -e "${YELLOW}[+] 민감 문자열 마스킹 적용 중...${RESET}"
      python3 masked_file/apply_mask_from_list.py --input "$COMBINED_JSON" --keywords "$USERNAME_JSON" --output "$MASKED_JSON"
      echo -e "${GREEN}[✓] 비식별 완료: $MASKED_JSON${RESET}"
      echo -e "${INFO}[→] Gemini 분석은 마스킹된 파일을 기준으로 진행됩니다.${RESET}"
      rm -f "$RESULT_DIR/result_combined_logs.json"
      rm -f "$MASK_DIR/username_candidates.json"
      echo -e "${INFO}[+] Gemini 자동 분석 스크립트 실행 중...${RESET}"
      bash auto_report.sh "$MASKED_JSON"
      return
    else
      echo -e "${INFO}[!] 마스킹 없이 원본 파일로 AI 분석을 진행합니다.${RESET}"
      rm -f "$USERNAME_JSON"
      bash auto_report.sh "$COMBINED_JSON"
      return
    fi
  else
    echo -e "${INFO}[!] 마스킹 없이 원본 파일로 AI 분석을 진행합니다.${RESET}"
    bash auto_report.sh "$COMBINED_JSON"
    return
  fi
}

# --------- [명령줄 옵션 파싱] ---------
AUTO_YES="no"
for arg in "$@"; do
  case "$arg" in
    --yes|-y)
      AUTO_YES="yes"
      ;;
  esac
done

# --------- [분석 모드 선택] ---------
main() {
  echo ""
  box "  보안 분석 항목 선택  "
  echo -e "${CYAN}🔍 실행할 보안 분석 항목을 선택하세요:${RESET}\n"
  echo -e "${BOLD}  [1]${RESET} kube-bench      ${INFO}- 노드 및 클러스터 설정이 CIS Benchmark 기준에 부합하는지 점검"
  echo -e "${BOLD}  [2]${RESET} Kubescape       ${INFO}- 네임스페이스, RBAC, 보안컨텍스트 등 리소스 구성 정책 적합성 분석"
  echo -e "${BOLD}  [3]${RESET} Syft + Grype    ${INFO}- 컨테이너 이미지 내부 구성 및 취약점 스캔"
  echo -e "${BOLD}  [4]${RESET} 전체 실행       ${INFO}- 1 → 2 → 3 순서 전체 분석 및 보고서 자동화"
  echo ""
  read -rp "$(echo -e "${BOLD}번호 입력 [1|2|3|4]: ${RESET}")" SELECTED
  echo ""

  case "$SELECTED" in
    1) run_kubebench ;;
    2) run_kubescape ;;
    3) run_grype ;;
    4)
      echo -e "${BLUE}========== [1번 실행 중] ==========${RESET}"; run_kubebench
      echo -e "${BLUE}========== [2번 실행 중] ==========${RESET}"; run_kubescape
      echo -e "${BLUE}========== [3번 실행 중] ==========${RESET}"; run_grype
      echo ""
      if [[ "$AUTO_YES" == "yes" ]]; then
        echo -e "${GREEN}[+] --yes 플래그 감지됨: 자동으로 통합 JSON 생성${RESET}"
        generate_combined_logs_json
      else
        while read -r -t 0; do read -r; done
        while :; do
          read -rp "$(echo -e "${BOLD}❓ 모든 로그를 하나의 JSON 파일로 합치시겠습니까? (yes/no): ${RESET}")" COMBINE
          [[ "$COMBINE" == "yes" || "$COMBINE" == "no" ]] && break
          echo -e "${YELLOW}[!] 'yes' 또는 'no'만 입력하세요.${RESET}"
        done
        if [[ "$COMBINE" == "yes" ]]; then
          generate_combined_logs_json
        else
          echo -e "${RED}[!] 통합 JSON 파일 생성을 건너뜁니다.${RESET}"
        fi
      fi
      # LLM 기반 분석 여부 확인
      while read -r -t 0; do read -r; done
      echo ""
      read -rp "$(echo -e "${BOLD}❓ Gemini 기반 자동 분석 리포트를 생성하시겠습니까? (yes/no): ${RESET}")" RUN_LLM
      if [[ "$RUN_LLM" == "yes" ]]; then
        echo -e "${GREEN}[+] 개인정보 마스킹 여부 확인 후 분석 진행...${RESET}"
        check_and_mask_sensitive_info "$RESULT_DIR"
      else
        echo -e "${RED}[!] Gemini 분석을 생략합니다.${RESET}"
      fi
      ;;
    *) echo -e "${RED}[!] 잘못된 입력입니다.${RESET}" && exit 1 ;;
  esac

  echo ""
  echo -e "${GREEN}[+] 완료 - 결과 디렉토리: $RESULT_DIR${RESET}"
  [[ -f "$RESULT_DIR/error.log" ]] && echo -e "${YELLOW}[!] 오류 발생: $RESULT_DIR/error.log${RESET}"
}

print_dependency_check
main "$@"
