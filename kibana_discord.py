import requests
from elasticsearch import Elasticsearch
import time
from datetime import datetime, timedelta
import re
import json

ES_HOST = 'https://localhost:9200'
ES_USER = 'elastic'
ES_PASS = 'voidtrace!@#'
ES_INDEX_SURICATA = 'suricata-*'
ES_INDEX_FALCO = 'falco*'
DISCORD_WEBHOOK = 'https://discord.com/api/webhooks/1379625659831160874/yvJ83FF7VsBSeXA1AHJvdigiYKJkH6mXzPNjK58MChXRFHsNi6QsoLiNaWOI44fOYn5F'

es = Elasticsearch(
    ES_HOST,
    basic_auth=(ES_USER, ES_PASS),
    verify_certs=False,
    headers={
        "Accept": "application/vnd.elasticsearch+json; compatible-with=8",
        "Content-Type": "application/vnd.elasticsearch+json; compatible-with=8"
    }
)

def get_first(doc, key, default="N/A"):
    value = doc.get(key, default)
    if isinstance(value, list):
        return value[0]
    return value

def utc_to_kst(utc_time):
    try:
        if isinstance(utc_time, list):
            utc_time = utc_time[0]
        dt = datetime.fromisoformat(utc_time.replace("Z", "+00:00"))
        return (dt + timedelta(hours=9)).strftime("%Y-%m-%d %H:%M:%S")
    except Exception:
        return str(utc_time)

def send_discord(msg):
    requests.post(DISCORD_WEBHOOK, json={'content': msg})

def parse_output(output):
    if '|' in output:
        # 앞은 메시지, 뒤는 key=value 필드
        msg, kv = output.split('|', 1)
        kv_items = kv.strip().split()
        info = {}
        for item in kv_items:
            if '=' in item:
                k, v = item.split('=', 1)
                info[k] = v
        # 한글 매핑 (원하는 필드만)
        mapping = {
            "file": "파일",
            "process": "프로세스",
            "command": "명령어",
            "container_name": "컨테이너",
            "container_image_repository": "이미지",
            "container_image_tag": "태그",
            "k8s_pod_name": "파드",
            "k8s_ns_name": "네임스페이스",
            "user.name": "사용자",
        }
        output_lines = [msg.strip()]
        for k, label in mapping.items():
            if k in info:
                output_lines.append(f"{label}: {info[k]}")
        return "\n".join(output_lines)
    return output

last_suricata_ts = None
last_falco_ts = None

while True:
    # Suricata Alerts 
    try:
        query_suricata = {
            "query": {"match": {"event_type": "alert"}},
            "sort": [{"@timestamp": "desc"}],  # 최신순으로 정렬
            "size": 50
        }
        res_suricata = es.search(index=ES_INDEX_SURICATA, body=query_suricata)
        events = res_suricata['hits']['hits']
        # 내림차순으로 받아왔으니, 오래된 것부터 for문 돌려야 누락 없이 순서대로 알림
        for doc_raw in reversed(events):
            doc = doc_raw['_source']
            # 핵심! alert dict 내부에서 severity, signature 추출
            alert = doc.get('alert', {})
            severity = alert.get('severity', None)
            signature = alert.get('signature', 'N/A')

            ts = doc.get('@timestamp', 'N/A')
            if isinstance(ts, list):
                ts = ts[0]
            src_ip = doc.get('src_ip', 'N/A')
            if isinstance(src_ip, list):
                src_ip = src_ip[0]
            dest_ip = doc.get('dest_ip', 'N/A')
            if isinstance(dest_ip, list):
                dest_ip = dest_ip[0]
            if not ts or ts == 'N/A':
                continue
            if last_suricata_ts is None:
                last_suricata_ts = ts
                continue
            if ts > last_suricata_ts and severity == 1:
                last_suricata_ts = ts
                kst_time = utc_to_kst(ts)
                msg = (
                    "🛡️ **[Suricata 탐지]**\n"
                    f"> **시그니처**: `{signature}`\n"
                    f"> **출발지 IP**: `{src_ip}`\n"
                    f"> **목적지 IP**: `{dest_ip}`\n"
                    f"> **시간**: `{kst_time}`"
                )
                send_discord(msg)
    except Exception as e:
        print("[Suricata Error]", e)

    # Falco Alerts 
    try:
        query_falco = {
            "query": {"match_all": {}},
            "sort": [{"@timestamp": "desc"}],  # 최신순으로 정렬
            "size": 200
        }
        res_falco = es.search(index=ES_INDEX_FALCO, body=query_falco)
        events = res_falco['hits']['hits']
        for doc_raw in reversed(events):
            doc = doc_raw['_source']
            decoded = doc.get('decoded', {})
            if decoded:
                rule = decoded.get('rule', 'N/A')
                priority = decoded.get('priority', 'N/A')
                output = decoded.get('output', 'N/A')
                ts = doc.get('@timestamp', decoded.get('time', 'N/A'))
                if isinstance(ts, list):
                    ts = ts[0]
                time_kst = utc_to_kst(ts)
            else:
                try:
                    jmsg = json.loads(doc.get('message', '{}'))
                    rule = jmsg.get('rule', 'N/A')
                    priority = jmsg.get('priority', 'N/A')
                    output = jmsg.get('output', 'N/A')
                    ts = doc.get('@timestamp', jmsg.get('time', 'N/A'))
                    if isinstance(ts, list):
                        ts = ts[0]
                    time_kst = utc_to_kst(ts)
                except Exception:
                    rule = priority = output = time_kst = "N/A"
            if not ts or ts == 'N/A':
                continue
            if last_falco_ts is None:
                last_falco_ts = ts
                continue
            important_priorities = ["CRITICAL", "ALERT", "EMERGENCY", "WARNING"]
            if ts > last_falco_ts and str(priority).upper() in important_priorities:
                last_falco_ts = ts
                parsed_output = parse_output(output)
                msg = (
                    "🚨 **[Falco 탐지]**\n"
                    f"> **룰 이름**: `{rule}`\n"
                    f"> **중요도**: `{priority}`\n"
                    f"> **시간**: `{time_kst}`\n"
                    f"> **이벤트 세부**:\n```yaml\n{parsed_output}\n```"
                )
                send_discord(msg)
    except Exception as e:
        print("[Falco Error]", e)
        
    time.sleep(10)
