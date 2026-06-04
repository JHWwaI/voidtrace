# VoidTrace — Kubernetes 보안 진단 자동화 플랫폼

> **K8s 클러스터의 정적 취약점 진단(SBOM·CVE·CIS 벤치마크)부터 런타임 위협 탐지(NIDS·HIDS), LLM 기반 ISMS-P/CSAP 컴플라이언스 리포트 자동 생성, Discord 실시간 알림까지 — 보안 진단 전 과정을 원클릭으로 자동화한 팀 프로젝트**

![K8s](https://img.shields.io/badge/Kubernetes-Security-326CE5) ![Static](https://img.shields.io/badge/Syft%2BGrype%2BKubescape%2Bkube--bench-%EC%A0%95%EC%A0%81%EC%A7%84%EB%8B%A8-red) ![Runtime](https://img.shields.io/badge/Suricata%2BFalco%2BFilebeat-%EB%9F%B0%ED%83%80%EC%9E%84%ED%83%90%EC%A7%80-orange) ![LLM](https://img.shields.io/badge/Gemini-ISMS--P%2FCSAP_%EB%A6%AC%ED%8F%AC%ED%8A%B8-4285F4) ![Paper](https://img.shields.io/badge/%ED%95%99%ED%9A%8C_%EB%85%BC%EB%AC%B8-4%ED%8E%B8_%EA%B2%8C%EC%9E%AC%2F%EB%B0%9C%ED%91%9C-success)

**🏆 성과**: 정보보호학회 · 통신학회 · 융합보안학회 · 정보처리학회 영남지부 — **학회 논문 4편** | ISMS-P 대응 보안 진단 엔진 테스트 수행

---

## 🏗 아키텍처

```
┌─ 정적 진단 (run_voidtrace.sh → K8s_analysis.sh, 505 lines)
│    Syft(SBOM) → Grype(CVE) → Kubescape → kube-bench(CIS)
│    └─ parse_and_merge_grype.py ── 도구별 결과를 단일 JSON으로 병합
│
├─ PII 마스킹 전처리 (masked_file/, 3단계 파이프라인)
│    문자열 후보 추출 → Gemini로 개인정보 판별 → 마스킹 적용
│    └─ LLM 리포트 생성 전 개인정보 유출 차단
│
├─ LLM 컴플라이언스 리포트 (auto_report.sh, 360 lines)
│    Gemini API × 프롬프트 10종 (ISMS-P · CSAP · kube-bench · kubescape · grype, 본문+요약)
│    └─ Flask 웹앱으로 리포트 열람
│
└─ 동적 위협 탐지 (K8s_dynamic_threat_detection.sh)
     Suricata(NIDS) + Falco(런타임 HIDS) + Filebeat ──▶ 중앙 ELK 서버
     └─ kibana_discord.py ── Elasticsearch 폴링 → 위험 이벤트 Discord 실시간 알림
```

**기술 선택 이유**

- **4종 정적 도구 조합**: SBOM(Syft)→CVE 매칭(Grype), 구성 점검(Kubescape), CIS 벤치마크(kube-bench) — 단일 도구의 사각지대를 상호 보완
- **Suricata + Falco 이중 탐지**: 네트워크 계층(NIDS)과 컨테이너 런타임(syscall) 계층을 동시 커버
- **Gemini 리포트 자동화**: 도구별 JSON 결과를 사람이 읽는 ISMS-P/CSAP 항목 매핑 리포트로 변환 — 진단과 컴플라이언스 보고 사이의 수작업 제거
- **Bash 원클릭 오케스트레이션**: 의존성 점검 → 권한 확인 → 도구 실행 → 병합 → 리포트까지 `sudo ./run_voidtrace.sh` 하나로

## ⭐ 핵심 기여 및 성과 (STAR)

### 1. 진단 → 컴플라이언스 리포트 자동화 (LLM 파이프라인)
- **Task**: 도구별로 흩어진 JSON/텍스트 진단 결과를 ISMS-P·CSAP 인증 항목에 수동 매핑하는 비효율
- **Action**: 진단 결과를 병합한 뒤 **인증 기준별 프롬프트 10종**(본문+요약 각 5종)으로 Gemini를 순차 호출, 코드펜스 제거·응답 구조 분기 등 파싱 안정화 처리, Flask 웹앱으로 열람 제공
- **Result**: 진단 종료 즉시 **ISMS-P/CSAP 매핑 리포트 자동 생성** — 보고서 작성 수작업 제거

### 2. LLM 전송 전 개인정보 마스킹 파이프라인 설계
- **Task**: 진단 로그(네임스페이스·서비스계정명 등)에 포함된 실명 유래 문자열이 외부 LLM API로 유출되는 리스크
- **Action**: ① 로그에서 문자열 후보 추출 → ② Gemini에 "이름 유래 여부" 판별 위임(시스템 계정·기술 용어 제외 규칙 명시, JSON 배열 강제) → ③ 판별 목록 기반 일괄 마스킹의 **3단계 전처리 파이프라인** 구축
- **Result**: 정규식으로 잡히지 않는 **이름 기반 리소스명까지 마스킹** 후 리포트 생성 — 개인정보 보호와 LLM 활용을 양립

### 3. 런타임 위협 실시간 탐지 → Discord 알림 체계
- **Task**: Kibana 대시보드를 계속 쳐다보지 않으면 침해 징후를 놓치는 운영 공백
- **Action**: Suricata/Falco 로그를 Filebeat로 중앙 ELK에 수집, `kibana_discord.py`가 Elasticsearch를 폴링해 신규 알림을 **한글 필드 매핑(파일·프로세스·컨테이너·파드 등) + KST 변환** 후 Discord webhook 발송. 타임스탬프 커서로 중복 알림 방지
- **Result**: 위협 발생 → **Discord 실시간 통보**까지 무인 운영 가능한 탐지 체계 완성

### 4. 연구 성과 검증
- **Action**: ISMS-P 대응 보안 진단 시나리오로 엔진 테스트 수행, 결과를 논문화
- **Result**: **학회 논문 4편** (정보보호학회 · 통신학회 · 융합보안학회 · 정보처리학회 영남지부) `<!-- TODO: 논문 제목/게재·발표 구분 명시 권장 -->`

## 🔧 Troubleshooting

**1. Grype 텍스트 출력의 구조화**
- 원인: Grype CLI 출력이 고정폭 텍스트라 그대로는 집계·리포트 불가
- 해결: 헤더 행 탐지 후 **2칸 이상 공백 기준 split**으로 파싱, 이미지별 severity(critical~negligible) 집계를 단일 JSON으로 병합 — 이후 모든 리포트의 입력 표준화

**2. Gemini 응답 형식 비일관성**
- 원인: 응답이 `parts` 배열/`text` 단일 필드로 갈리고, JSON 요청에도 코드펜스(```json)가 섞여 옴
- 해결: 응답 구조 분기 처리 + 코드펜스 스트립 + **원본 응답 디버그 파일 보존**으로 파싱 실패 시 원인 추적 가능하게 설계

**3. 이기종 도구 의존성 지옥**
- 해결: 실행 전 필수(python3/jq/kubectl 등)·선택(kubescape/syft/grype) 도구를 구분 점검하고 설치 안내를 출력하는 **사전 의존성 게이트** — 중간 실패로 인한 부분 결과 생성을 방지

## 🚀 Quick Start

```bash
sudo ./run_voidtrace.sh                 # 정적 진단 + 리포트 (메뉴 선택)
sudo ./dynamic_threat_detection/K8s_dynamic_threat_detection.sh   # 동적 탐지 스택 설치
python3 kibana_discord.py               # Discord 알림 데몬
```

> ⚠️ 실행 요구사항: root 권한, kubectl, 클러스터 접근. ES 접속 정보·Discord webhook·Gemini API 키는 환경변수로 주입하세요.
