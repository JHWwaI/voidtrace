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

divider() {
    echo -e "${CYAN}-----------------------------------------------------------${RESET}"
}

box() {
    echo -e "${BOLD}${BLUE}╔═════════════════════════════════════════════════════════╗${RESET}"
    echo -e "${BOLD}${BLUE}║ $1${RESET}"
    echo -e "${BOLD}${BLUE}╚═════════════════════════════════════════════════════════╝${RESET}"
}

help_section() {
    box "  설치 도움말 / 사용 안내  "
    echo -e "${BOLD}${GREEN}[ Suricata ]${RESET}  : 네트워크 트래픽을 실시간 분석해 악성/비정상 행위를 탐지하는 NIDS(Network IDS)입니다."
    echo -e "${BOLD}${GREEN}[ Filebeat ]${RESET} : Suricata, Falco 등의 탐지 로그를 수집해 외부 중앙서버(211.188.52.0)로 전달합니다."
    echo -e "${BOLD}${GREEN}[ Falco ]${RESET}    : 컨테이너/노드 런타임(실행 중) 보안 위협을 실시간 탐지하는 Host IDS입니다."
    divider
    echo -e "${BOLD}${CYAN}[실행 후 실시간 탐지 로그 확인 방법]${RESET}"
    echo -e "${YELLOW}Suricata 로그:  kubectl logs -n ${NAMESPACE:-kube-system} -l app=suricata -f${RESET}"
    echo -e "${YELLOW}Falco    로그:  kubectl logs -n ${NAMESPACE:-kube-system} -l app=falco -f${RESET}"
    echo -e "${YELLOW}Filebeat 로그:  kubectl logs -n ${NAMESPACE:-kube-system} -l app=filebeat -f${RESET}"
    divider
    echo -e "${BOLD}${CYAN}[Kibana(통합 대시보드) 시각화 안내]${RESET}"
    echo -e " - 브라우저에서 VoidTrace Kibana(통합 대시보드)에 접속하세요."
    echo -e " - 인덱스 패턴: ${GREEN}suricata-*, falco*${RESET}"
    echo -e " - 'Discover'나 'Dashboard' 메뉴에서 시간 필터, 공격 유형 TOP10, 이벤트 지도 등 다양한 시각화 제공"
    divider
    echo -e "${BOLD}${CYAN}[로그 연동 및 알림]${RESET}"
    echo -e " - 모든 탐지 로그는 외부 중앙서버(211.188.52.0)로 자동 전송됩니다."
    echo -e " - 중앙서버에서 일정 위험도 이상의 탐지 로그가 발생하면, 디스코드(Discord)로 실시간 알림을 발송합니다."
    echo -e "   (연동 방식: 중앙 서버가 분석/판단 후 지정된 Discord 채널로 알림 전송)"
    divider
}

help_section
box "  Suricata + Filebeat + Falco 자동 설치 스크립트  "
divider

# --------- [권한 체크 및 환경 점검] ---------
if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}${CROSS} [!] 이 스크립트는 root (sudo) 권한이 필요합니다.${RESET}"
    echo -e "${RED}[!] 관리자 계정으로 다음과 같이 실행하세요:${RESET}"
    echo -e "    sudo $0"
    echo -e "${RED}실행을 중단합니다.${RESET}"
    exit 1
fi

echo -e "${GREEN}${CHECK} root 권한 확인 완료 (UID: $EUID)${RESET}"

# kubectl 점검
if ! command -v kubectl &> /dev/null; then
    echo -e "${RED}${CROSS} [!] kubectl 명령어가 시스템에 설치되어 있지 않습니다.${RESET}"
    echo -e "${RED}[!] 설치 후 다시 시도하세요.${RESET}"
    exit 1
fi

# 현재 사용자, 호스트, 날짜 출력
divider
echo -e "${BOLD}${YELLOW}[실행 사용자]${RESET} $(whoami)"
echo -e "${BOLD}${YELLOW}[호스트 이름]${RESET} $(hostname)"
echo -e "${BOLD}${YELLOW}[실행 시각 ]${RESET} $(date)"
divider

# 에러 핸들링 함수
run_or_exit() {
    "$@"
    local status=$?
    if [ $status -ne 0 ]; then
        echo -e "${RED}${CROSS} [!] 에러 발생: '$*' 명령 실행 실패 (코드 $status)${RESET}" >&2
        echo -e "${RED}${WARN} 다시 시도하세요.${RESET}" >&2
        exit 1
    fi
}

# 기본 변수 설정
DEFAULT_NAMESPACE="kube-system"
DEFAULT_VALUES_FILE="./falco-values.yaml"

box "  설치할 대상을 선택하세요  "
select TARGET in "suricata+filebeat" "falco" "전체 설치" "모든 리소스 삭제"; do
    if [[ -n "$TARGET" ]]; then
        echo -e "${GREEN}${CHECK} 선택한 대상: $TARGET${RESET}"
        break
    else
        echo -e "${RED}[!] 유효한 선택이 아닙니다. 다시 선택하세요.${RESET}"
    fi
done

read -p "$(echo -e "${BOLD}Kubernetes Namespace를 입력하세요 (기본값: $DEFAULT_NAMESPACE): ${RESET}")" NAMESPACE
NAMESPACE=${NAMESPACE:-$DEFAULT_NAMESPACE}
echo -e "${GREEN}${CHECK} 선택된 Namespace: $NAMESPACE${RESET}"

export NAMESPACE

divider

# --------- 전체 리소스 제거 함수 ---------
delete_all_resources() {
    box "  모든 Suricata, Filebeat, Falco 리소스 제거 중...  "
    kubectl delete configmap suricata-config -n "$NAMESPACE" --ignore-not-found
    kubectl delete configmap filebeat-config -n "$NAMESPACE" --ignore-not-found
    kubectl delete daemonset suricata -n "$NAMESPACE" --ignore-not-found
    kubectl delete daemonset filebeat -n "$NAMESPACE" --ignore-not-found
    kubectl delete serviceaccount filebeat -n "$NAMESPACE" --ignore-not-found
    kubectl delete clusterrole filebeat --ignore-not-found
    kubectl delete clusterrolebinding filebeat --ignore-not-found

    helm uninstall falco -n "$NAMESPACE" --wait --timeout 60s || true
    kubectl delete daemonset falco -n "$NAMESPACE" --ignore-not-found

    echo -e "${GREEN}${CHECK} 리소스 삭제 완료!${RESET}"
    divider
}

# --------- Suricata + Filebeat 통합 설치 함수 -----------
install_suricata_filebeat() {
    box "  Suricata + Filebeat 설치 시작...  "

    NODE_IP=$(ip -o -4 addr show | grep -v '127.0.0.1' | awk '{print $4}' | head -n1)
    if [ -z "$NODE_IP" ]; then
        echo -e "${RED}${CROSS} [!] 노드 IP를 가져오지 못했습니다. 관리자에게 문의하세요.${RESET}" >&2
        exit 1
    fi
    HOME_NET=$NODE_IP
    echo -e "${GREEN}${CHECK} HOME_NET 자동 설정: $HOME_NET${RESET}"

    INTERFACE=$(ip -o -4 route show to default | awk '{print $5}' | sort | uniq | head -n1)
    if [ -z "$INTERFACE" ]; then
        echo -e "${RED}${CROSS} [!] 네트워크 인터페이스를 감지하지 못했습니다. 관리자에게 문의하세요.${RESET}" >&2
        exit 1
    fi
    echo -e "${GREEN}${CHECK} 감지된 인터페이스: $INTERFACE${RESET}"

    export HOME_NET
    export INTERFACE

    echo -e "${INFO} 기존 Suricata + Filebeat 리소스 삭제 중...${RESET}"
    kubectl delete configmap suricata-config -n "$NAMESPACE" --ignore-not-found
    kubectl delete configmap filebeat-config -n "$NAMESPACE" --ignore-not-found
    kubectl delete daemonset suricata -n "$NAMESPACE" --ignore-not-found
    kubectl delete daemonset filebeat -n "$NAMESPACE" --ignore-not-found
    kubectl delete serviceaccount filebeat -n "$NAMESPACE" --ignore-not-found
    kubectl delete clusterrole filebeat --ignore-not-found
    kubectl delete clusterrolebinding filebeat --ignore-not-found

    echo -e "${INFO} ConfigMap 및 DaemonSet 생성 및 적용...${RESET}"
    run_or_exit envsubst < combined-suricata-filebeat-template.yaml > combined-suricata-filebeat.yaml
    run_or_exit kubectl apply -f combined-suricata-filebeat.yaml -n "$NAMESPACE"

    echo -e "${INFO} DaemonSet 롤아웃 상태 확인 중...${RESET}"
    kubectl rollout status daemonset/suricata -n "$NAMESPACE" --timeout=60s || true
    kubectl rollout status daemonset/filebeat -n "$NAMESPACE" --timeout=60s || true

    divider
}

# --------- Falco 설치 함수 -----------
install_falco() {
    box "  Falco 설치 시작...  "

    if ! command -v helm &> /dev/null; then
        echo -e "${INFO} Helm 설치 진행 중...${RESET}"
        curl https://raw.githubusercontent.com/helm/helm/master/scripts/get-helm-3 | bash
        if [ $? -ne 0 ]; then
            echo -e "${RED}${CROSS} [!] Helm 설치 실패${RESET}"
            exit 1
        fi
    else
        echo -e "${GREEN}${CHECK} Helm 이미 설치됨.${RESET}"
    fi

    echo -e "${INFO} 기존 Falco 삭제 중...${RESET}"
    helm uninstall falco -n "$NAMESPACE" --wait --timeout 60s || true
    kubectl delete daemonset falco -n "$NAMESPACE" --ignore-not-found

    if ! helm repo list | grep -q falcosecurity; then
        echo -e "${INFO} falcosecurity Helm 리포지토리 추가 중...${RESET}"
        helm repo add falcosecurity https://falcosecurity.github.io/charts
    fi
    echo -e "${INFO} Helm 리포지토리 업데이트 중...${RESET}"
    run_or_exit helm repo update

    NODE_STATUS=$(kubectl get nodes --no-headers | awk '{print $2}' | uniq)
    if [ "$NODE_STATUS" != "Ready" ]; then
        echo -e "${RED}${CROSS} [!] 노드 상태가 Ready가 아닙니다: $NODE_STATUS${RESET}"
        exit 1
    fi

    if [ ! -f "$DEFAULT_VALUES_FILE" ]; then
        echo -e "${RED}${CROSS} [!] $DEFAULT_VALUES_FILE 파일이 존재하지 않습니다.${RESET}"
        exit 1
    fi

    echo -e "${INFO} Falco Helm 설치 진행 중...${RESET}"
    helm upgrade --install falco falcosecurity/falco \
      --namespace "$NAMESPACE" \
      --create-namespace \
      -f "$DEFAULT_VALUES_FILE" \
      --wait --timeout 120s

    if [ $? -ne 0 ]; then
        echo -e "${RED}${CROSS} [!] Falco 설치 실패${RESET}"
        exit 1
    fi

    echo -e "${INFO} Falco DaemonSet 상태 확인 중...${RESET}"
    if ! kubectl rollout status daemonset/falco -n "$NAMESPACE" --timeout=180s; then
        echo -e "${WARN} Falco DaemonSet 롤아웃 상태 확인 실패 (시간 초과)${RESET}"
        echo -e "${WARN} 계속 진행합니다. 수동으로 Pod 상태 확인 바랍니다.${RESET}"
    fi

    divider
}

# --------- 선택 분기 실행 -----------
if [ "$TARGET" == "suricata+filebeat" ]; then
    install_suricata_filebeat

elif [ "$TARGET" == "helm+falco" ]; then
    install_falco

elif [ "$TARGET" == "전체 설치" ]; then
    install_suricata_filebeat
    install_falco

elif [ "$TARGET" == "모든 리소스 삭제" ]; then
    delete_all_resources
fi

# --------- 완료 메시지 -----------
date
box "  $TARGET 작업 완료!  "
divider
