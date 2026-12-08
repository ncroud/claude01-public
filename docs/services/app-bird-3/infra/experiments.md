# app-bird-3 클러스터 실험 기록

클러스터에서 한 실험을 날짜별로 모은다. 실험마다 **목적 → 수행한 명령 → 결과 → 판단** 순서로 적는다.
- 명령은 CloudShell(`~/claude01`)에서 그대로 다시 돌릴 수 있게 적는다. `tmp-`로 시작하는 스크립트는 CloudShell 홈(`~`)에 만든 임시 스크립트이고 저장소에는 두지 않는다.
- 계정 ID, 비밀 값, 노드 공인 IP는 적지 않는다.
- 설계에 반영한 결론은 `infrastructure.md`(해당 장)와 `open-items.md`에도 남긴다. 이 문서는 근거 자료다.
- 2026-12-06 이전 실험(부하 시험, 502 관찰, drain 시험 등)은 `infrastructure.md` 10-13장에 있다.

---

## 2026-12-08

환경: Kubernetes 1.37, 관리 노드 t4g.medium 스팟 1대(`app-bird-3/pool=platform`), 앱 노드 c7g.large 스팟 1대(`app-bird-3/pool=app`), 앱 파드 2개(CPU 요청 700m·상한 2, 메모리 550Mi, 파드당 SYNC 3·JOBS 1·QUEUE 1). 시각은 UTC.

### 실험 1. 클러스터 켜기와 metrics-server 동작
**목적**: 새로 넣은 metrics-server가 깔리고 `kubectl top`이 되는지 확인한다.

**명령**
```bash
cd ~/claude01 && git pull
./services/app-bird-3/ops/up.sh
kubectl -n argocd get applications
kubectl -n kube-system get pods -l app.kubernetes.io/name=metrics-server -o wide
kubectl top nodes
kubectl -n app-bird-3 top pods
```

**결과**
- `up.sh` 전체 통과(점검 → 스택 → ArgoCD → `/api/health` 200 → ALB 직접 접속 차단).
- ArgoCD 앱 9개 모두 `Synced/Healthy`(`platform-metrics-server` 포함).
- metrics-server는 관리 노드에 1개. `kubectl top`이 숫자를 보여 줌.
- 쉬는 상태: 관리 노드 133m·2,239Mi(66%), 앱 노드 39m·500Mi(7%), 앱 파드 1m·2~3Mi.

**판단**: metrics-server 정상. `kubectl top nodes`의 메모리는 노드 전체(시스템 포함) 값이라 Prometheus로 잰 파드 합계(1,525MiB, 12-08 오전)보다 크다.

### 실험 2. 켤 때 사라진 노드 1대 추적
**목적**: 켤 때 노드가 3대였는데 `kubectl top`에는 2대만 보인 이유를 찾는다.

**명령**
```bash
kubectl get nodes -L app-bird-3/pool,eks.amazonaws.com/capacityType
kubectl -n kube-system logs deploy/metrics-server --tail=20
asg=$(aws eks describe-nodegroup --cluster-name app-bird-3 --nodegroup-name app-bird-3-system --query 'nodegroup.resources.autoScalingGroups[0].name' --output text); aws autoscaling describe-scaling-activities --auto-scaling-group-name "$asg" --max-items 5 --query 'Activities[].[StartTime,StatusCode,Description,Cause]' --output text
kubectl get events -A --field-selector involvedObject.kind=Node --sort-by=.lastTimestamp | tail -20
```

**결과**
| 시각 | 일 |
|---|---|
| 10:41:17 | 앱 노드 첫 대 시작(원하는 수 0 → 1) |
| 10:42:34 | 그 노드에 스팟 **재조정 권고** → 노드 그룹이 새 노드를 먼저 띄움 |
| 10:43:19 | 옛 노드 cordon(`NodeNotSchedulable`) → 종료 → `DeletingNode` |
| 10:43:24 | ArgoCD 설치 시작(앱 파드는 그 뒤 새 노드에 뜸) |
- 남은 노드 2대 = 설정값(앱 1, 관리 1). metrics-server 로그에 오류 없음.

**판단**: 관리형 노드 그룹이 재조정 권고를 처리한 정상 동작. 앱 배포 전이라 영향 없음. "재조정 권고 = 노드 그룹, 2분 예고 = NTH"로 나눈 설계가 맞게 동작했다.

### 실험 3. 노드 교체 이벤트가 Loki에 남았나
**목적**: alloy-events → Loki 이벤트 수집을 실제 노드 교체로 확인한다.

**명령**
```bash
kubectl -n monitoring port-forward svc/loki 3100:3100 > /tmp/pf.log 2>&1 &
sleep 3; curl -s -w '\nHTTP %{http_code}\n' http://localhost:3100/ready
curl -sG http://localhost:3100/loki/api/v1/query_range --data-urlencode 'query={job="kubernetes-events"} |= "ip-10-0-0-11"' --data-urlencode "start=$(date -d '-1 hour' +%s)000000000" --data-urlencode 'limit=50' | head -c 1500; echo
```
(처음 한 번은 port-forward가 열리기 전에 조회해 빈 응답 → `JSONDecodeError`. 다시 열고 `/ready` 확인 뒤 성공.)

**결과**: `DeletingNode`·`RemovingNode`가 Loki에 있음. 그보다 앞선 `NodeNotSchedulable`·`Shutdown`(10:43)은 없음.

**판단**: 이벤트 수집 정상. 다만 alloy-events가 뜨기 전(켠 뒤 처음 몇 분)의 이벤트는 구조상 놓친다. 쿠버네티스 이벤트는 1시간 뒤 사라지지만 Loki에는 7일 남는다.

### 실험 4. 껐다 켠 뒤 이전 클러스터 로그 조회
**목적**: 클러스터를 지워도(Loki 파드·WAL 포함) 로그가 S3에서 이어지는지 확인한다.

**명령**
```bash
curl -sG http://localhost:3100/loki/api/v1/query --data-urlencode 'query=sum by (namespace) (count_over_time({namespace=~".+"}[11h]))' --data-urlencode "time=$(date -u -d 'today 10:40' +%s)" | python3 -c 'import sys,json; d=json.load(sys.stdin); [print(r["metric"].get("namespace"), r["value"][1]) for r in d["data"]["result"]] or print("결과 없음:", d)'
curl -sG http://localhost:3100/loki/api/v1/query_range --data-urlencode 'query={namespace=~".+"} |= "MARKER"' --data-urlencode "start=$(date -u -d 'today 00:00' +%s)000000000" --data-urlencode 'limit=5' | head -c 800; echo
# 시간대별로 나눠 보기(최근 48시간, 1시간 단위)
curl -sG http://localhost:3100/loki/api/v1/query_range --data-urlencode 'query=sum by (namespace) (count_over_time({namespace=~".+"}[1h]))' --data-urlencode "start=$(date -u -d '-48 hour' +%s)" --data-urlencode "end=$(date -u +%s)" --data-urlencode 'step=3600' | python3 -c '
import sys,json,datetime,collections
d=json.load(sys.stdin); t=collections.defaultdict(dict)
for r in d["data"]["result"]:
  for ts,v in r["values"]: t[int(ts)][r["metric"].get("namespace")]=v
for ts in sorted(t): print(datetime.datetime.fromtimestamp(ts,datetime.UTC).strftime("%m-%d %H:%M UTC"), t[ts])'
```

**결과**
| 구간 | 내용 |
|---|---|
| 12-08 03:00 UTC | **이전 클러스터**: argocd 4,068, monitoring 2,795, kube-system 429, external-dns 23줄 |
| 12-08 11:00 UTC | 이번 클러스터: app-bird-3 18, argocd 3,974, kube-system 1,127, monitoring 3,131, external-dns 46줄 |
- MARKER 로그는 없음(이전에 남기지 않음).

**판단**: 통과. 껐다 켜도 로그가 S3에서 조회된다. 끄기 직전 몇 분까지 남는지(설계상 최대 유실 20분)는 다음에 끄기 전에 MARKER를 남겨 확인한다.

### 실험 5. 동시 계산 수별 CPU 실측
**목적**: KEDA 기준을 정하려고, 동시 계산 1~4개일 때 걸린 시간과 CPU를 잰다.

**명령**
```bash
cat > ~/tmp-cpu-load.sh <<'EOF'
#!/usr/bin/env bash
# 동시 N개 계산을 75초 유지하며 15초마다 CPU를 찍는다. 사용: bash ~/tmp-cpu-load.sh 3
N=${1:?동시 수}; URL=https://lab.nc2030.com/api/prime/count; end=$((SECONDS+75))
worker() { while (( SECONDS < end )); do b=$((8000000000000 + RANDOM*100000 + $1*7 + SECONDS)); curl -s -o /dev/null -w "w$1 %{http_code} %{time_total}s\n" "$URL?a=1&b=$b&v=1"; done; }
for i in $(seq 1 $N); do worker $i & done
while (( SECONDS < end )); do sleep 15; echo "── $(date +%T) 동시 $N"; kubectl top nodes --no-headers; kubectl -n app-bird-3 top pods --no-headers; done
wait
EOF
bash ~/tmp-cpu-load.sh 1
bash ~/tmp-cpu-load.sh 2
bash ~/tmp-cpu-load.sh 3
bash ~/tmp-cpu-load.sh 4
```

**결과**(값이 안정된 구간)
| 동시 계산 | 1건 걸린 시간 | 앱 노드 CPU | 파드별 CPU | 파드 평균(요청 700m 대비) |
|---|---|---|---|---|
| 1 | 약 6.2초 | 약 1,025m(53%) | 한쪽 약 1,000m | 약 70% |
| 2 | 약 6.3초 | 약 1,990m(103%) | 각 약 1,000m | 약 140% |
| 3 | 6.5~12.4초(평균 약 1.5배) | 2,000m | 각 약 950~1,000m | 약 140% |
| 4 | 약 12.8초(2배), 잠깐 18초 | 2,000m | 각 약 970m | 약 140% |
- 503 0건. 메모리 파드당 46 → 90 → 133Mi(상한 550Mi).

**판단**
- 느려지기 시작 = 노드 동시 계산 **3개**(코어 2개).
- CPU로는 2·3·4개를 구분하지 못한다(2개부터 노드 2,000m, 파드 평균 약 140%).
- KEDA CPU 기준 100%는 "코어 꽉 참 = 느려지기 한 단계 전"에 반응한다 → 1차 기준으로 채택(`infrastructure.md` 10-14장, lab-Q41).

### 실험 6. 502 재현 시험 2회째(lab-Q38)
**목적**: "약 1분 쉰 뒤 첫 요청에서 502" 추정을 다시 확인하고, 나면 헤더를 잡는다.

**명령**
```bash
cat > ~/tmp-502.sh <<'EOF'
#!/usr/bin/env bash
# 쉬었다가 동시 4개 × 4회. 200이 아니면 응답 헤더·본문을 남긴다. 사용: bash ~/tmp-502.sh
URL=https://lab.nc2030.com/api/prime/count
one() { b=$((9000000000000 + RANDOM*100000 + $1*13 + SECONDS)); f=$(mktemp)
  code=$(curl -s -D "$f.h" -o "$f.b" -w '%{http_code} %{time_total}s' "$URL?a=1&b=$b&v=1")
  echo "r$1 $code"; [[ $code == 200* ]] || { echo "── r$1 헤더"; grep -iE '^(HTTP|x-cache|x-amz-cf-id|x-amz-cf-pop|server|date|via)' "$f.h"; echo "── 본문"; head -c 300 "$f.b"; echo; }
  rm -f "$f" "$f.h" "$f.b"; }
for round in 1 2 3 4; do echo "== $(date +%T) 회차 $round"; for i in 1 2 3 4; do one $i & done; wait; done
EOF
sleep 90; bash ~/tmp-502.sh
```

**결과**: 16건 모두 200, 502 0건. 1회차 4건 약 14초(동시 4 = 2배), 이후 회차 1건 약 7초·3건 약 14초.

**판단**: 쉰 뒤 연결 재사용 추정은 2회 연속(75초, 90초) 재현 안 됨. 시험보다는 CloudWatch(CloudFront·ALB 5xx) 대시보드로 다음 발생을 기록해 잡는다.

### 실험 7. 비동기 작업 + 바로 계산 섞기(노드 동시 6)
**목적**: 작업 2개 + 바로 계산 4개(노드 동시 6)에서 얼마나 느려지는지 잰다. 예상은 3배.

**명령**
```bash
cat > ~/tmp-mix6.sh <<'EOF'
#!/usr/bin/env bash
# 작업 2개 + 바로 계산 4개를 75초. 사용: bash ~/tmp-mix6.sh
H=https://lab.nc2030.com
ids=()
for k in 1 2; do
  r=$(curl -s -X POST -H 'content-type: application/json' -d "{\"kind\":\"primeCount\",\"a\":\"1\",\"b\":\"9000000$((RANDOM%9000+1000))000\",\"v\":\"1\"}" $H/api/jobs)
  echo "작업$k 접수: $r"; ids+=($(echo "$r" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("jobId",""))'))
done
end=$((SECONDS+75))
w() { while (( SECONDS < end )); do b=$((8000000000000 + RANDOM*100000 + $1*7 + SECONDS)); curl -s -o /dev/null -w "s$1 %{http_code} %{time_total}s\n" "$H/api/prime/count?a=1&b=$b&v=1"; done; }
for i in 1 2 3 4; do w $i & done
while (( SECONDS < end )); do sleep 15; echo "── $(date +%T)"; kubectl top nodes --no-headers | grep -v ' 1[0-9]%\| [0-9]%  '; kubectl -n app-bird-3 top pods --no-headers; done
wait
for id in "${ids[@]}"; do for t in $(seq 1 24); do s=$(curl -s $H/api/jobs/$id); echo "$s" | grep -qE '"state":"(done|failed|interrupted|error)"' && break; sleep 5; done; echo "결과 $id: ${s:0:300}"; done
EOF
sleep 30; bash ~/tmp-mix6.sh
```
(첫 실행은 `"v":1`(숫자)로 보내 400 `invalid_input`. 서버는 `v`를 문자열로 받는다(`backend/api/src/jobs.rs` `CreateReq`), 상태 필드는 `state`. 고친 뒤 재실행. 첫 실행은 바로 계산 4개만 돈 셈이라 약 13초(2배)로 실험 5를 재현했다.)

**결과**
- 작업 2개 모두 11:42:30에 시작(두 파드에 하나씩) → 노드 동시 6.
| 항목 | 혼자일 때 | 동시 6일 때 |
|---|---|---|
| 바로 계산(8조 근처) | 약 6.3초 | **13초 / 19초 / 26초**(2·3·4배) |
| 작업(0~90조) | 약 40초(추정) | 94.7초, 95.1초(약 2.4배), 둘 다 `done` |
| 파드 CPU / 메모리 | — | 각 약 970m / 최대 330Mi |
- 503 0건, 실패 0건.

**판단**
- 파드 두 개는 CPU 요청이 같아 노드 코어를 **반씩(약 1코어)** 나눠 갖는다. 그래서 느려지는 정도는 노드 전체가 아니라 **파드 안 계산 수**로 정해진다: 작업 1 + 바로 1·2·3 → 2·3·4배.
- ALB가 고르게 나누지 못해 같은 동시 6인데도 2~4배로 갈렸다. 최악 4배는 노드 8개가 아니라 6개에서도 나온다. 파드당 칸(SYNC 3 + JOBS 1)이 상한이라 4배를 넘지 않고, `api.timeoutSec` 33 × 0.45 × 4 ≈ 59초 < 60초 계산은 그대로 맞다.
- CPU로는 2배와 4배를 구분하지 못한다 → 정밀 기준은 앱 수치(lab-Q24).

### 실험 8. 앱 로그를 Loki에서 요청 단위로 조회
**목적**: 앱 JSON 로그로 요청별·파드별 계산 시간을 뽑아, 나중에 Grafana 대시보드에 쓸 조회문을 확인한다.

**명령**
```bash
curl -s -m 3 http://localhost:3100/ready || { kubectl -n monitoring port-forward svc/loki 3100:3100 > /tmp/pf.log 2>&1 & sleep 3; }
# 로그 모양 보기
curl -sG http://localhost:3100/loki/api/v1/query_range --data-urlencode 'query={namespace="app-bird-3"}' --data-urlencode "start=$(date -u -d '-15 min' +%s)000000000" --data-urlencode 'limit=8' | python3 -c 'import sys,json; [print(v[1][:300]) for s in json.load(sys.stdin)["data"]["result"] for v in s["values"]]'
# 요청마다 한 줄(파드, 기능, 작업 여부, b, 계산 시간)
curl -sG http://localhost:3100/loki/api/v1/query_range --data-urlencode 'query={namespace="app-bird-3"} | json | fields_kind="calc" | line_format "{{.fields_summary}}" | json | line_format "{{.pod}} {{.feature}} async={{.async}} b={{.b}} sec={{.gbSec}}"' --data-urlencode "start=$(date -u -d '-15 min' +%s)000000000" --data-urlencode 'limit=20' | python3 -c 'import sys,json; [print(v[1]) for s in json.load(sys.stdin)["data"]["result"] for v in s["values"]]'
# 파드별 평균·최대(5분)
for f in avg max; do curl -sG http://localhost:3100/loki/api/v1/query --data-urlencode "query=${f}_over_time({namespace=\"app-bird-3\"} | json | fields_kind=\"calc\" | line_format \"{{.fields_summary}}\" | json | unwrap gbSec [5m]) by (pod)" --data-urlencode "time=$(date -u -d 'today 11:45' +%s)" | python3 -c "import sys,json; [print('$f', r['metric'].get('pod'), round(float(r['value'][1]),1)) for r in json.load(sys.stdin)['data']['result']]"; done
```

**결과**
- 로그 한 줄 = JSON: `timestamp`, `level`, `fields`(`kind`, `request_id`, `ip_hash`(IP 해시, 원래 IP 없음), `summary`). `summary`는 JSON을 문자열로 한 번 더 감싼 것(`feature`, `a`, `b`, `async`, `gbSec` 등) → `| json | line_format "{{.fields_summary}}" | json`으로 두 번 푼다.
- 요청별: 바로 계산 18건이 두 파드에 9건씩, 두 파드 모두 13·19·25초가 섞임. 작업 2건은 파드마다 1건(95.1초, 94.7초). 실험 7의 curl 측정과 일치.
- 파드별 5분 집계: 평균 23.8초 / 24.7초, 최대 94.7초 / 95.1초(작업이 섞여 부풂).

**판단**: 통과. `gbSec`는 이름상 Lambda 과금 단위(GB × 초)지만 값이 계산 시간과 같아 파드에서는 계산 시간(초)으로 쓸 수 있다(정의는 코드 확인 필요). 대시보드용 조회문(바로 계산과 작업을 나눔):
```
avg_over_time({namespace="app-bird-3"} | json | fields_kind="calc" | line_format "{{.fields_summary}}" | json | async!="true" | unwrap gbSec [1m]) by (pod)
max_over_time({namespace="app-bird-3"} | json | fields_kind="calc" | line_format "{{.fields_summary}}" | json | async="true" | unwrap gbSec [5m]) by (pod)
```

### 이 날의 설정 변경(실험 근거로 반영)
- metrics-server 추가(실험 1).
- KEDA 1차 설정: CPU 100%·60초, 최소 2·최대 6, Git `replicas` 삭제(실험 5·7 근거, `infrastructure.md` 10-14장, lab-Q41). main 병합까지 했고 클러스터 적용(`projects.yaml` 적용)은 아직.
- `check-keep.sh`에 Loki 역할·로그 버킷 점검 추가.
