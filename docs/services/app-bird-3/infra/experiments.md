# app-bird-3 클러스터 실험 기록

클러스터에서 한 실험을 날짜별로 모은다. 실험마다 **목적 → 수행한 명령 → 결과 → 판단** 순서로 적는다.
- 명령은 CloudShell(`~/claude01`)에서 그대로 다시 돌릴 수 있게 적는다. `tmp-`로 시작하는 스크립트는 CloudShell 홈(`~`)에 만든 임시 스크립트이고 저장소에는 두지 않는다.
- 계정 ID, 비밀 값, 노드 공인 IP는 적지 않는다.
- 설계에 반영한 결론은 `infrastructure.md`(해당 장)와 `open-items.md`에도 남긴다. 이 문서는 근거 자료다.
- 명령 칸: 그때 CloudShell에 붙여 넣은 기록에서 옮겼다. 기록이 없는 것은 "기록 없음"이라고 적고 어떤 명령이었는지 설명한다. 그때 안내만 하고 실행 기록이 남지 않은 명령은 그렇다고 표시한다.
- 시험용 큰 수(b)는 캐시를 피하려고 매번 조금씩 바꿨다. 결과의 "N조"는 b의 크기다.
- 2026-12-03 계산별 메모리 측정은 클러스터가 아니라 로컬(x86)에서 한 것이라 `infrastructure.md` 4장에 그대로 둔다.

---

## 2026-12-04

환경: 노드 1대(c7g.large), 앱 파드 1개 → 실험 때만 2개. 이때 앱 네임스페이스는 `app-bird-3`.

### 실험 1. 한 노드에 앱 파드 2개(lab-Q24 근거)
**목적**: c7g.large 한 대에 앱 파드가 2개 들어가는지, 비동기 작업이 정상인지 본다.

**명령**
- 파드를 2개로 늘리는 것은 `kubectl scale`이 아니라 Git으로 했다. `03-deployment.yaml`의 `replicas`를 1 → 2로 바꿔 main에 병합했고, 실험 뒤 1로 되돌렸다. `kubectl scale`로 늘리면 ArgoCD(selfHeal)가 몇 초 안에 되돌리기 때문이다.
```bash
kubectl -n app-bird-3 get pods -o wide
kubectl describe node | grep -A6 "Allocated resources"
TG=$(aws elbv2 describe-target-groups --region ap-northeast-2 --query "TargetGroups[?contains(TargetGroupName,'appbird3')].TargetGroupArn" --output text); aws elbv2 describe-target-health --region ap-northeast-2 --target-group-arn $TG --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output text
for p in $(kubectl -n app-bird-3 get pods -l app=api -o name); do echo "== $p"; kubectl -n app-bird-3 logs $p --since=10m | grep -c "jobs"; done
```
- 비동기 작업(0~9×10^13 개수 세기)을 걸고 결과를 조회한 명령은 붙여 넣은 기록이 없다. `POST /api/jobs`로 작업을 접수하고, 받은 `jobId`로 `GET /api/jobs/<jobId>`를 몇 초 간격으로 불러 `state`가 `done`이 될 때까지 본 것이다(같은 형식은 2026-12-06 실험 6의 명령).

**결과**
- 파드 2개 모두 한 노드에 Running, ALB 대상 2개 모두 healthy.
- 노드 CPU 요청 합 **1410m(73%)**, 한도 합 **4(207%)**. 역산하면 노드에서 파드에 줄 수 있는 CPU는 약 1930m.
- 비동기 계산 0~9×10^13이 약 40초에 정상 완료. 작업 상태는 DynamoDB에 있어서 조회가 어느 파드로 가도 됐다. 계산 자체는 받은 파드 메모리에서만 돈다.

**판단**: c7g.large 한 대에는 앱 파드가 2개까지 들어간다. CPU 한도 합이 207%라, 두 파드가 동시에 무거운 계산을 하면 서로 나눠 써서 느려진다.

### 실험 2. 클러스터 끄는 순서 실측
**목적**: `down.sh`의 지우는 순서가 남는 자원 없이 끝나는지 손으로 확인한다.

**명령**: 순서와 명령은 `runbook.md`(끄기 장, "2026-12-04 실측 순서")에 그대로 있다. 끝난 뒤 `bash services/app-bird-3/ops/check/check-keep.sh post`로 남은 자원이 0개인지 확인했다(당시 경로는 `cluster/tools/check-keep.sh`).

**결과·판단**: `runbook.md` 해당 절.

---

## 2026-12-05

환경: 노드 1대(c7g.large 스팟), 앱 파드 2개. 클러스터는 `up.sh`로 한 번에 켰다.

### 실험 1~4. 가용성 실험
**목적**: 파드 고장, 배포, 손으로 바꾸기, 노드 고장 때 서비스가 끊기는지 본다.

**명령**
- 지켜보기: 터미널 하나에서 1초마다 상태를 찍는다.
```bash
while true; do echo "$(date +%T) $(curl -s -o /dev/null -m 3 -w '%{http_code}' https://lab.nc2030.com/api/health)"; sleep 1; done
```
- 실험 1. 파드 하나 지우기
```bash
kubectl -n app-bird-3 get pods
kubectl -n app-bird-3 delete pod $(kubectl -n app-bird-3 get pod -l app=api -o name | head -1 | cut -d/ -f2)
```
- 실험 2. 배포 흉내(아래는 그때 안내한 명령이다. 사용자가 붙여 넣은 기록은 없다)
```bash
kubectl -n app-bird-3 rollout restart deploy/api && kubectl -n app-bird-3 rollout status deploy/api
```
- 실험 3. 손으로 바꾸기(그때 안내한 명령이다. 사용자가 붙여 넣은 기록은 없다)
```bash
kubectl -n app-bird-3 scale deploy/api --replicas=1
```
- 실험 4. 노드 갑자기 종료. 실행 중인 클러스터 EC2를 모두(이때는 1대) 종료했다.
```bash
aws ec2 describe-instances --filters Name=tag:eks:cluster-name,Values=app-bird-3 Name=instance-state-name,Values=running --query 'Reservations[].Instances[].[InstanceId,InstanceType,InstanceLifecycle]' --output text
date +%T; aws ec2 terminate-instances --instance-ids $(aws ec2 describe-instances --filters Name=tag:eks:cluster-name,Values=app-bird-3 Name=instance-state-name,Values=running --query 'Reservations[].Instances[].InstanceId' --output text) --query 'TerminatingInstances[].CurrentState.Name' --output text
kubectl get nodes -w
kubectl get nodes -L eks.amazonaws.com/capacityType,node.kubernetes.io/instance-type; kubectl -n app-bird-3 get pods -o wide
```

**결과**
| # | 실험 | 결과 |
|---|---|---|
| 1 | 파드 하나 지우기 | 계속 200. 남은 파드가 받고 새 파드가 뜸 |
| 2 | 배포 흉내 | 계속 200. `maxSurge: 0, maxUnavailable: 1`로 하나씩 교체 |
| 3 | 손으로 바꾸기 | ArgoCD(selfHeal)가 몇 초 안에 2개로 되돌림 |
| 4 | 노드 갑자기 종료 | **약 2분 50초 끊김**(응답 없음 `000`) → 새 노드(같은 c7g.large 스팟) → 저절로 복구 |
- 실험 4 시간표: 종료 13:36:25 → 끊김 13:36:38 → 새 노드 Ready 약 13:38:40 → 200 13:39:27. 파드는 옛 노드가 죽자 바로 다시 만들어져 노드를 기다렸고, 이미지가 작아(약 15MB) 새 노드에서 금방 떴다.

**판단**
- 파드 2개는 파드 고장과 배포에는 효과가 있지만, **노드가 1대면 노드 고장 때 같이 끊긴다.**
- 실제 스팟 회수는 2분 전 예고가 있다. 실험 4는 예고 없는 가장 나쁜 경우다.
- 다음 판단(lab-Q32): 노드 2대 + 파드를 노드마다 나눠 배치하면 노드 고장 때도 거의 안 끊긴다. lab은 1대로 두고 8단계(Karpenter)에서 정한다.

---

## 2026-12-06

환경: 관리 노드(t4g.medium 스팟) + 앱 노드(c7g.large 스팟)로 나눈 첫날. 앱 파드 2개. 오전은 `POD_MAX_SYNC` 1, 오후는 확정값(3/1/1, CPU 요청 700m, 메모리 550Mi, `api.timeoutSec` 35 → 33) 적용 뒤.

### 실험 1. 노드 분리 첫 실행 확인
**목적**: 관리 노드와 앱 노드를 나눈 구조(`infrastructure.md` 10-11장)가 처음 켤 때 제대로 뜨는지 본다.

**명령**
```bash
cd ~/claude01 && bash services/app-bird-3/ops/up.sh --from kubeconfig
kubectl get pods -A -o wide --sort-by=.spec.nodeName | awk '{print $1, $2, $4, $8}' | column -t
kubectl get nodes -L app-bird-3/pool && kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide && kubectl -n monitoring get pods -o wide && kubectl -n argocd get applications
```
(첫 실행은 `up.sh --pause`로 단계마다 멈추며 켰다. 그 명령의 붙여 넣은 기록은 없다.)

**결과**
| 확인 | 결과 |
|---|---|
| 관리자 권한 기다리기(`install.sh`, troubleshooting 17) | 바로 "✅ 관리자 권한" |
| LBC 인증서 자동 맞춤(troubleshooting 15) | **처음으로 실제 어긋남 → 🔧 자동으로 맞추고 LBC 재시작**, 이후 lab Synced/Healthy |
| 파드 배치 | ArgoCD 5개·LBC·external-dns는 관리 노드, api 2개는 앱 노드 |
| CoreDNS | 2개 모두 앱 노드로 몰림(`infrastructure.md` 10-12장에서 설정 변경) |
| 설치 중 스팟 교체 | 관리 노드가 뜬 지 약 2분 만에 새 노드가 먼저 뜨고 옛 노드는 비운 뒤 종료(잠깐 3대) → 설치 영향 없음 |

### 실험 2. 관리 노드 갑자기 종료
**목적**: 관리 노드가 사라져도 서비스가 계속되는지 본다.

**명령**(그때 안내한 명령이다. 사용자가 붙여 넣은 기록은 없다)
```bash
while true; do echo "$(date -u +%H:%M:%S) $(curl -s -o /dev/null -w '%{http_code}' https://lab.nc2030.com/api/health)"; sleep 1; done
id=$(aws ec2 describe-instances --filters Name=private-dns-name,Values=$(kubectl get nodes -l app-bird-3/pool=platform -o jsonpath='{.items[0].metadata.name}') --query 'Reservations[0].Instances[0].InstanceId' --output text); echo $id; aws ec2 terminate-instances --instance-ids $id
```

**결과**
- **끊김 없이 계속 200.** 새 관리 노드는 약 1~2분 뒤 Ready, ArgoCD·LBC·external-dns 모두 다시 Running.
- 그동안 ArgoCD 화면(port-forward)은 끊겼다가, 새 노드에서 argocd-server가 뜬 뒤 다시 연결됐다.
- 실험 뒤 관리 노드가 한 번 더 바뀌었다(스팟 교체로 보임). 그때도 모두 저절로 복구.
- CoreDNS가 남은 앱 노드로 몰림 → 그때 `kubectl -n kube-system rollout restart deploy/coredns`로 풀었다.

**판단**: 노드 분리의 목적(관리 노드가 사라져도 서비스 정상)이 확인됐다. 비교: 2026-12-05 실험 4(노드 1대, 앱 노드 종료)는 약 2분 50초 끊김.

### 실험 3. 관측 설치 확인과 1차 부하 시험(`POD_MAX_SYNC` 1)
**목적**: kube-prometheus-stack 설치를 확인하고, 계산 1건의 시간·CPU·메모리와 동시 2개일 때를 본다.

**명령**
```bash
# 1회씩 8번(9조 근처), 헤더와 본문 앞부분
for i in $(seq 1 8); do b=$((9000000000000 - i)); curl -s -D - -o /tmp/body --max-time 60 "https://lab.nc2030.com/api/prime/count?a=1&b=$b&v=1" | grep -iE "^HTTP|^server|^x-cache|^via" | tr '\n' ' '; echo; head -c 200 /tmp/body; echo; done
# 동시 2개 × 6회(8조 근처), 200이 아니면 헤더·본문
for w in 1 2; do (for i in $(seq 1 6); do b=$((8000000000000 - w*1000 - i)); h=$(curl -s -D - -o /tmp/b$w --max-time 60 "https://lab.nc2030.com/api/prime/count?a=1&b=$b&v=1" | tr -d '\r'); c=$(echo "$h" | head -1); case "$c" in *200*) echo "$(date -u +%T) w$w #$i 200";; *) echo "$(date -u +%T) w$w #$i [$c] $(echo "$h" | grep -iE '^(server|x-cache|x-amz-cf-pop):' | tr '\n' ' ') 본문: $(head -c 150 /tmp/b$w)";; esac; done) & done; wait
```
- CPU·메모리는 Grafana 화면(사용자 PC에서 port-forward)으로 봤다. 명령 기록은 없다. 쓴 것은 kube-prometheus-stack 기본 대시보드의 파드 CPU·메모리 표다.

**결과**
| 항목 | 결과 |
|---|---|
| 1회 계산 | 약 7.3~8.2초(앱 추정 19초보다 빠름) |
| CPU | 계산 중 파드당 약 1코어(한 스레드). Grafana 표는 5분 평균이라 0.25로 보임(75초 시험 ÷ 5분) |
| 메모리 | 평소 3.7MiB → 계산 후 52MiB. √b에 비례(√10조 × 16바이트 ≈ 50MB) |
| 동시 2개 | 일부 **503 busy**(0.1초 안에), `x-cache: Error from cloudfront`(원본이 준 오류) |

**판단**: 503은 앱 규칙(동기 계산 파드당 1개, 넘으면 바로 503)과 ALB 분배가 겹친 결과(`infrastructure.md` 10-13장).

### 실험 4. ALB 분배 방식 바꾼 뒤 재시험
**목적**: ALB를 "처리 중 요청이 가장 적은 파드로"(`least_outstanding_requests`) 바꾸면 503이 사라지는지 본다.

**명령**
```bash
# 설정이 ALB 대상 그룹까지 들어갔는지
kubectl -n app-bird-3 get ingress api -o jsonpath='{.metadata.annotations.alb\.ingress\.kubernetes\.io/target-group-attributes}'; echo; for tg in $(aws elbv2 describe-target-groups --query "TargetGroups[?contains(TargetGroupName,'k8s-appbird3')].TargetGroupArn" --output text); do aws elbv2 describe-target-group-attributes --target-group-arn $tg --query "Attributes[?Key=='load_balancing.algorithm.type'].Value" --output text; done
# 동시 2개 × 6회(7조 근처)
for w in 1 2; do (for i in $(seq 1 6); do b=$((7000000000000 - w*1000 - i)); h=$(curl -s -D - -o /tmp/b$w --max-time 60 "https://lab.nc2030.com/api/prime/count?a=1&b=$b&v=1" | tr -d '\r'); c=$(echo "$h" | head -1); case "$c" in *200*) echo "$(date -u +%T) w$w #$i 200";; *) echo "$(date -u +%T) w$w #$i [$c] 본문: $(head -c 100 /tmp/b$w)";; esac; done) & done; wait
# ALB 노드 주소(CloudShell엔 dig·nslookup 없음)
python3 -c "import socket; print(sorted({a[4][0] for a in socket.getaddrinfo('origin-lab.nc2030.com', 443)}))"
aws ec2 describe-network-interfaces --filters "Name=description,Values=ELB app/k8s-appbird3*" --query "NetworkInterfaces[].[AvailabilityZone,PrivateIpAddress,Association.PublicIp]" --output table
```

**결과**: 설정은 대상 그룹까지 반영됐지만 **효과 없음**. 12번 중 4번 503, 두 파드가 모두 비어 있을 첫 요청부터 503. ALB 노드는 가용 영역마다 1대(2개).

**판단**: "처리 중 요청 수"는 ALB 노드마다 따로 세는 것으로 추정(증명하려면 ALB 액세스 로그). 분배 방식만으로는 "빈 파드가 있는데 503"을 못 막는다. 평균적으로 고르게 하는 효과는 있어 설정은 유지 → 파드당 동시 수를 늘리는 쪽으로 결정(lab-Q37).

### 실험 5. 확정값 적용 뒤: 바로 계산 경계와 동시 4
**목적**: 확정값(SYNC 3/JOBS 1/QUEUE 1)에서 바로 계산 한도(`api.timeoutSec`)와 동시 4개를 확인한다.

**명령**
```bash
# 적용 확인(파드 배치, 자원·환경 변수, ArgoCD)
kubectl get nodes -L app-bird-3/pool && kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide && kubectl -n app-bird-3 get pods -o wide && kubectl -n app-bird-3 get deploy api -o jsonpath='{.spec.template.spec.containers[0].resources}{"\n"}{.spec.template.spec.containers[0].env}{"\n"}' && kubectl -n argocd get applications
# 경계: 20조·25조·30조
for b in 20000000000000 25000000000000 30000000000000; do r=$(curl -s -w ' | %{http_code} %{time_total}s' --max-time 70 "https://lab.nc2030.com/api/prime/count?a=1&b=$b&v=1"); echo "b=$b → ${r: -40}"; done
# 동시 4 × 4회(10조 근처)
for w in 1 2 3 4; do (for i in $(seq 1 4); do b=$((10000000000000 - w*1000 - i)); h=$(curl -s -D - -o /tmp/b$w --max-time 70 -w '%{time_total}' "https://lab.nc2030.com/api/prime/count?a=1&b=$b&v=1" | tr -d '\r'); c=$(echo "$h" | head -1); t=$(echo "$h" | tail -1); echo "$(date -u +%T) w$w #$i ${c:7:3} ${t}s"; done) & done; wait; echo 끝
# 33으로 낮춘 뒤 25조 다시
curl -s -w '\n%{http_code} %{time_total}s\n' "https://lab.nc2030.com/api/prime/count?a=1&b=25000000000001&v=1" | tail -c 300
```
- 11조·12조 동시 4 시험은 위 동시 4 명령에서 시작 값(`10000000000000`)만 바꿔 돌렸다. 그 명령의 붙여 넣은 기록은 없다.

**결과**
| 시험 | 결과 |
|---|---|
| 경계(35초 기준) | 20조 200 13.1초, 25조 200 15.3초, 30조 400 `too_long_for_sync` 0.06초 |
| 33 적용 후 25조 | 400 `too_long_for_sync` 0.17초(ArgoCD가 파드 교체까지 자동 반영) |
| 동시 4 × 4회 | **503 0건**. 약 2배(8 → 16~18초), 한 파드에 3개 몰리면 24.5초 |

**판단**: 실제/예상 시간이 약 0.45라 35면 최악 약 63초 > 60 → **33으로 낮춤**(33 × 0.45 × 4 ≈ 59초).

### 실험 6. 비동기 작업: 연속 접수, 큰 작업, 대기열 이어받기
**목적**: 작업 접수의 즉시 거절(503·429)과 큰 작업 시간, 대기열 동작을 본다.

**명령**
```bash
# 한 IP로 작업 6개 연속 접수
for i in 1 2 3 4 5 6; do curl -s -o /tmp/j$i -w "#$i %{http_code} " -X POST https://lab.nc2030.com/api/jobs -H 'content-type: application/json' -d "{\"kind\":\"primeCount\",\"a\":\"1\",\"b\":\"$((90000000000000 - i))\",\"v\":\"1\"}"; head -c 120 /tmp/j$i; echo; done
# 100조 작업 하나를 걸고 10초마다 상태
J=$(curl -s -X POST https://lab.nc2030.com/api/jobs -H 'content-type: application/json' -d '{"kind":"primeCount","a":"1","b":"100000000000000","v":"1"}'); echo "$J"; ID=$(echo "$J" | sed -n 's/.*"jobId":"\([^"]*\)".*/\1/p'); for k in $(seq 1 30); do S=$(curl -s https://lab.nc2030.com/api/jobs/$ID); echo "$(date -u +%T) $(echo "$S" | grep -o '"state":"[a-z]*"') $(echo "$S" | grep -o '"durationSec":[0-9.]*') $(echo "$S" | grep -o '"count":[0-9]*')"; echo "$S" | grep -q '"state":"\(done\|failed\)"' && break; sleep 10; done
# 앞에서 대기열로 간 작업 조회
curl -s https://lab.nc2030.com/api/jobs/<jobId>; echo
```

**결과**
| 시험 | 결과 |
|---|---|
| 작업 6개 연속 접수(한 IP) | 202 1건, 503 `busy` 2건(파드 자리 꽉 참), 429 `jobs` 3건(IP당 한도), 모두 즉시 |
| 대기열 이어받기 | 100조 실행 중 접수된 작업이 대기 → 앞 작업이 끝나고 2초 뒤 시작 |
| 큰 작업 시간 | 100조 41.7초, 90조 38.8초(혼자 계산) |
| CloudFront 캐시 | 같은 b는 `Hit from cloudfront`로 0.02초, 계산 안 함 |

**판단**: "받은 건 처리, 못 받는 건 즉시 거절"을 충족한다. `job.maxSeconds` 300 대비 여유가 크다(최악 4배여도 약 170초). 한 IP로는 작업 자리 4개를 다 채우는 시험을 할 수 없다.

### 실험 7. 작업 중 파드 교체(drain 시험)
**목적**: 배포(파드 교체) 때 실행 중인 작업이 끝까지 처리되는지 본다.

**명령**
```bash
J=$(curl -s -X POST https://lab.nc2030.com/api/jobs -H 'content-type: application/json' -d '{"kind":"primeCount","a":"1","b":"99000000000000","v":"1"}'); echo "$J"; ID=$(echo "$J" | sed -n 's/.*"jobId":"\([^"]*\)".*/\1/p'); echo "ID=$ID"
sleep 10; kubectl rollout restart deploy/api -n app-bird-3
for k in $(seq 1 12); do echo "$(date -u +%T) $(curl -s https://lab.nc2030.com/api/jobs/$ID | grep -o '"state":"[a-z]*"\|"durationSec":[0-9.]*\|"code":"[a-z_]*"' | tr '\n' ' ') | $(kubectl get pods -n app-bird-3 --no-headers | awk '{print $1":"$3}' | tr '\n' ' ')"; sleep 10; done
```

**결과**: 99조 작업 실행 중 교체 → 종료 중인 파드가 작업을 끝까지 마치고(41.5초 `done`) 사라짐. 새 파드는 노드 자리가 없어 그동안 Pending.

**판단**: 배포 때 실행 중인 작업은 보호된다. 교체 중 약 30초는 받는 파드가 1개(처리 능력 절반) → 노드 추가(8단계)로 해결. "대기 작업 즉시 취소"는 한 IP로 재현할 수 없어 미확인.

### 실험 8. 간헐적 502 조사(lab-Q38)
**목적**: 동시 4 시험(11조)에서 16건 중 5건 나온 502의 원인 구간을 좁힌다.

**명령**
```bash
# 파드 재시작·OOM·로그 확인(처음엔 네임스페이스를 app-bird-3-lab으로 잘못 써서 결과가 없었고, 아래처럼 다시 했다)
kubectl get pods -n app-bird-3 -o wide
kubectl describe pods -n app-bird-3 -l app=api | grep -iE "restart|last state|reason|oom|liveness|readiness|exit code"
kubectl logs -n app-bird-3 -l app=api --since=15m --prefix --previous 2>/dev/null | tail -20; kubectl logs -n app-bird-3 -l app=api --since=15m --prefix | tail -40
# ALB 쪽 오류 지표(최근 30분 합)
LB=$(aws elbv2 describe-load-balancers --query "LoadBalancers[?contains(LoadBalancerName,'app-bird-3') || contains(LoadBalancerName,'k8s')].LoadBalancerArn" --output text | head -1 | sed 's#.*:loadbalancer/##'); for m in HTTPCode_ELB_502_Count TargetConnectionErrorCount HTTPCode_Target_5XX_Count; do echo "$m: $(aws cloudwatch get-metric-statistics --namespace AWS/ApplicationELB --metric-name $m --dimensions Name=LoadBalancer,Value=$LB --start-time $(date -u -d '-30 min' +%FT%TZ) --end-time $(date -u +%FT%TZ) --period 1800 --statistics Sum --query 'Datapoints[0].Sum' --output text)"; done
# 남겨 둔 응답 헤더의 x-cache
for f in /tmp/h?-?; do echo "$f $(head -1 $f | tr -d '\r') $(grep -i '^x-cache' $f | tr -d '\r')"; done
# 재시험: 동시 4 × 4회(13조), 502면 헤더·본문
for w in 1 2 3 4; do (for i in $(seq 1 4); do b=$((13000000000000 - w*1000 - i)); curl -s -D /tmp/h$w-$i -o /tmp/b$w-$i --max-time 70 "https://lab.nc2030.com/api/prime/count?a=1&b=$b&v=1"; c=$(head -1 /tmp/h$w-$i | cut -d' ' -f2); echo "$(date -u +%T) w$w #$i $c"; if [ "$c" = 502 ]; then grep -iE "^server|^x-cache|^x-amz-cf" /tmp/h$w-$i; head -c 300 /tmp/b$w-$i; echo; fi; done) & done; wait; echo 끝
# 75초 쉰 뒤 동시 4 × 2회(14조)
sleep 75; for w in 1 2 3 4; do (for i in $(seq 1 2); do b=$((14000000000000 - w*1000 - i)); curl -s -D /tmp/h$w-$i -o /tmp/b$w-$i --max-time 70 "https://lab.nc2030.com/api/prime/count?a=1&b=$b&v=1"; c=$(head -1 /tmp/h$w-$i | cut -d' ' -f2); echo "$(date -u +%T) w$w #$i $c"; if [ "$c" = 502 ]; then grep -iE "^server|^x-cache|^x-amz-cf" /tmp/h$w-$i; head -c 300 /tmp/b$w-$i; echo; fi; done) & done; wait; echo 끝
```
- 처음 502가 난 11조 동시 4 시험은 실험 5의 동시 4 명령에서 시작 값만 바꾼 것이다(붙여 넣은 기록 없음).

**결과**
- 11조: 16건 중 5건 502, 0.3초 만에 실패. 앱 로그 없음, 파드 재시작 0, ALB의 `HTTPCode_ELB_502`·`TargetConnectionErrorCount`·`Target_5XX` 모두 없음.
- 12조 재시험 0건, 13조 재시험 0건. 4번 중 약 1분 쉰 뒤 시작한 1번(12:01)에서만 났다.
- 75초 쉰 뒤 시험(14조) 8건 모두 200, 재현 안 됨.

**판단**: CloudFront↔ALB 구간에서 간헐적으로 난다(ALB와 파드에는 흔적이 없음). 추정은 "쉬는 동안 닫힌 연결 재사용"이지만 재현되지 않았다. 원인 미확정(lab-Q38, 2026-12-08 실험 6에서 재시험).

### 실험 9. 화면 설정 시차와 화면 안전장치
**목적**: lab 화면에서 나온 오류(바로 계산 400)의 원인을 찾고, 고친 화면 코드를 확인한다.

**명령**: 기록 없음. 브라우저로 `https://lab.nc2030.com/config.json`을 열어 `timeoutSec` 값을 보고, 화면에서 25조 개수 세기를 실행해 본 것이다. 화면 배포는 GitHub Actions의 lab 화면 워크플로를 수동 실행했다.

**결과**
- 화면 `config.json`이 `timeoutSec` **50** 그대로였다. 화면 CI의 자동 배포가 꺼져 있어(`vars.LAB_FRONTEND_AUTO`) 설정을 바꿔도 화면은 배포되지 않았다(skipped). 그래서 화면은 예상 33~50초짜리를 바로 계산으로 보내고 서버는 400으로 거절했다.
- 수동 실행으로 33 반영. 그리고 `primeRun.ts`에 "서버가 `too_long_for_sync`로 거절하면 자동으로 비동기 작업으로 다시 보냄"을 넣어 배포 → 25조가 "서버(비동기)" 20.3초에 결과(계산 약 15초 + 5초 조회 간격).

**판단**: 설정(`build/config`)을 바꾸면 화면 배포도 수동으로 실행해야 한다(lab-Q39).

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

### 실험 9. KEDA 적용과 `replicas` 삭제 때 파드 수
**목적**: KEDA를 설치하고 ScaledObject를 적용할 때, Git에서 `replicas`를 지운 영향이 있는지 본다.

**명령**
```bash
cd ~/claude01 && git pull && kubectl apply -f services/app-bird-3/cluster/argocd/projects.yaml
kubectl -n argocd get applications platform-keda lab
kubectl -n argocd annotate application platform-keda argocd.argoproj.io/refresh=hard --overwrite
kubectl -n keda get pods -o wide; kubectl -n argocd get applications platform-keda lab
kubectl -n app-bird-3 get scaledobject,hpa,deploy
kubectl -n app-bird-3 get events --sort-by=.lastTimestamp | grep -iE 'scaled|replica|killing|SuccessfulRescale' | tail -10
```

**결과**
- `projects.yaml` 적용 전에는 `platform-keda`가 `Unknown`(권한 없음), `lab`은 `OutOfSync`(ScaledObject 종류를 모름, 파드 2개 그대로). 적용 후 강제 새로 고침으로 KEDA 설치 시작, 약 1분 반 뒤 KEDA 파드 3개 Running(관리 노드, operator는 시작 때 1번 재시작), `platform-keda`·`lab` 모두 `Synced/Healthy`.
- 이벤트 순서: `Scaled down replica set api-… from 2 to 1`(파드 1개 정상 종료 시작) → **5초 뒤** HPA `New size: 2; reason: Current number of replicas below Spec.MinReplicas` → 새 파드 생성.
- 최종: ScaledObject READY True·ACTIVE True(cpu 기준은 늘 ACTIVE로 표시), HPA `cpu: 0%/100%`, 최소 2·최대 6·현재 2, Deployment 2/2.

**판단**
- 예상한 부작용이 실제로 났다. ArgoCD가 `replicas` 필드를 지우자 쿠버네티스가 기본값 1로 줄였고, HPA가 5초 뒤 2로 되돌렸다. 요청이 없던 때라 영향은 없었다.
- 원인: ScaledObject를 같은 커밋에 넣었지만 KEDA가 아직 없어 HPA가 늦게 생겼다. 다음부터는 KEDA가 클러스터를 켤 때 함께 뜨므로(플랫폼 부품) 같은 일은 없다. 새로 `replicas`를 지울 때는 **KEDA(HPA)가 먼저 있는지 확인**한다.
- `projects.yaml`은 ArgoCD가 Git에서 가져가지 않고 `install.sh`가 켤 때 적용한다. 켜진 클러스터에 차트 저장소·네임스페이스를 추가하면 손으로 한 번 `kubectl apply`해야 한다.

### 실험 10. 부하로 KEDA가 파드를 늘리는지(Karpenter 전, Pending)
**목적**: CPU 100%가 60초 이어지면 파드가 늘어나는지, 노드 자리가 없을 때 어떻게 되는지 본다.

**명령**
```bash
# 실험 5 스크립트에 시간 인자 추가(기본 75초)
sed -i 's/end=\$((SECONDS+75))/end=$((SECONDS+${2:-75}))/' ~/tmp-cpu-load.sh && grep -n 'end=' ~/tmp-cpu-load.sh
# 다른 터미널에서 지켜보기
kubectl -n app-bird-3 get hpa keda-hpa-api -w
# 동시 4개를 150초
bash ~/tmp-cpu-load.sh 4 150
kubectl -n app-bird-3 get pods -o wide; kubectl -n app-bird-3 get events --sort-by=.lastTimestamp | grep -iE 'Rescale|FailedScheduling|Scaled' | tail -8
```

**결과**(HPA 나이 기준, 부하 시작 ≈ 6m00s)
| HPA 나이 | CPU(요청 대비) | 파드 수 |
|---|---|---|
| 6m16s | 56% | 2 |
| 6m32s | **110%**(목표 넘음) | 2 |
| 6m47s ~ 7m32s | 136~139% | 2 |
| **7m47s** | 139% | **3**(`New size: 3; reason: cpu resource utilization ... above target`) |
| 9m02s | 3%(부하 끝) | 3 |
- 3번째 파드는 **Pending**: `0/2 nodes are available: 1 Insufficient cpu, 1 node(s) didn't match Pod's node affinity/selector`(앱 노드는 CPU 부족, 관리 노드는 이름표가 안 맞음).
- 계산 시간은 처음부터 끝까지 약 12.4~13.2초(동시 4 = 2배)로 그대로. 503 0건. 기존 파드 2개가 계속 처리.
- 3개로 늘었다(4개 아님): 139% × 2 ÷ 100 = 2.78 → 3.

**판단**
- 목표를 넘은 뒤 늘리기까지 **약 75초**(60초 지속 조건 + 측정 주기 약 15초), 부하 시작부터는 약 1분 50초. 설계대로 동작.
- 노드가 없으니 늘어난 파드는 요청을 받지 못하고 속도도 그대로다. **노드를 띄우는 Karpenter가 있어야 효과가 난다**는 것이 실제로 확인됐다. 이 Pending이 Karpenter가 노드를 띄우는 신호가 된다.
- **줄어들기**: 부하가 끝나고(CPU 0%) 약 10분 뒤 `New size: 2; reason: All metrics below target` → `Scaled down replica set api-… from 3 to 2`. Pending 파드가 지워지고 Running 2개는 그대로(이름·나이 변화 없음). 줄이기 10분 대기 설정대로 동작.
- **CPU 천장 약 140%**: HPA 값은 "파드 사용량 ÷ 요청 700m". 앱 노드 코어 2개를 요청이 같은 파드 2개가 반씩(약 1,000m) 나눠 가져 1,000 ÷ 700 ≈ 143%가 한계다(실측 136~139%). 동시 계산이 4·6개여도 파드 안에서 1코어를 나눠 쓸 뿐이라 숫자는 그대로이고 계산이 느려지는 것으로 나타난다. 파드 상한(2코어, 약 285%)은 다른 파드가 놀 때만 닿는다.
- **그래서 노드 1대에서는 3개에서 멈춘다**: 늘릴 개수 = 2 × 1.4 = 2.8 → 3. 늘린 뒤에는 HPA가 Pending 파드를 0%로 쳐서 평균 (139 + 139 + 0) ÷ 3 ≈ 93% < 100% → 더 늘리지 않는다. Karpenter가 노드를 띄우면 코어가 늘어 다시 100%를 넘고 단계적으로(60초마다 최대 2개) 늘어난다.
- CPU는 "코어가 꽉 찼다"까지만 알려 주고 "얼마나 넘쳤나"는 모른다. 몰린 정도에 맞춰 한 번에 늘리려면 앱 수치(실행 + 대기 계산 수, lab-Q24)가 기준이어야 한다.
- 참고: 실험 9 때도 새 파드(7tghf)에 `FailedScheduling`(Insufficient cpu)이 한 번 찍혔다. 줄어드는 파드가 정상 종료하는 동안 CPU 요청을 잡고 있어서 잠깐 자리가 없었던 것으로 보인다(곧 Running).

### 실험 11. 관리 노드 갑자기 종료(Loki·KEDA·metrics-server가 올라간 뒤)
**목적**: 2026-12-06 실험 2를 지금 구조로 다시 한다. 서비스, CoreDNS 재배치(10-12장 설정의 첫 실제 확인), HPA, **Loki 로그 유실**을 본다.

**명령**
```bash
# 1. 10초마다 번호를 찍는 MARKER 파드를 앱 노드에(관리 노드와 같이 죽지 않게). 시험용, Git 밖
kubectl create ns tmp-marker && kubectl -n tmp-marker run marker --image=busybox:1.36 --restart=Never --overrides='{"spec":{"nodeSelector":{"app-bird-3/pool":"app"}}}' -- sh -c 'i=0; while true; do i=$((i+1)); echo "MARKER $i $(date -u +%H:%M:%S)"; sleep 10; done'
kubectl -n tmp-marker get pod -o wide; kubectl -n tmp-marker logs marker --tail=3
curl -sG http://localhost:3100/loki/api/v1/query_range --data-urlencode 'query={namespace="tmp-marker"}' --data-urlencode "start=$(date -u -d '-5 min' +%s)000000000" --data-urlencode 'limit=3' | python3 -c 'import sys,json; [print(v[1]) for s in json.load(sys.stdin)["data"]["result"] for v in s["values"]]'
# 2. (다른 터미널) 서비스 지켜보기
while true; do echo "$(date -u +%H:%M:%S) $(curl -s -o /dev/null -m 3 -w '%{http_code}' https://lab.nc2030.com/api/health)"; sleep 1; done | tee ~/tmp-health.log
# 3. 관리 노드 종료
date -u +%T; id=$(aws ec2 describe-instances --filters Name=private-dns-name,Values=$(kubectl get nodes -l app-bird-3/pool=platform -o jsonpath='{.items[0].metadata.name}') --query 'Reservations[0].Instances[0].InstanceId' --output text); aws ec2 terminate-instances --instance-ids $id --query 'TerminatingInstances[].CurrentState.Name' --output text
# 4. 복구 지켜보기(반복)
date -u +%T; kubectl get nodes -L app-bird-3/pool; kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide; kubectl -n monitoring get pod loki-0; kubectl -n app-bird-3 get hpa
date -u +%T; kubectl -n monitoring get pod loki-0; kubectl -n keda get pods; kubectl -n kube-system get pods -l app.kubernetes.io/name=metrics-server; kubectl -n app-bird-3 get hpa
# 5. 유실 구간(MARKER 번호가 빠진 곳). 이벤트 줄이 같은 네임스페이스에 섞이므로 MARKER 줄만 고른다
kubectl -n monitoring port-forward svc/loki 3100:3100 > /tmp/pf.log 2>&1 & sleep 3
curl -sG http://localhost:3100/loki/api/v1/query_range --data-urlencode 'query={namespace="tmp-marker"} |~ "^MARKER "' --data-urlencode "start=$(date -u -d '-30 min' +%s)000000000" --data-urlencode 'limit=500' --data-urlencode 'direction=forward' | python3 -c '
import sys,json
n=sorted({int(v[1].split()[1]) for s in json.load(sys.stdin)["data"]["result"] for v in s["values"]})
print("Loki에 있는 MARKER:", n[0], "~", n[-1], "개수", len(n))
gap=[i for i in range(n[0], n[-1]+1) if i not in n]
print("빠진 번호:", gap if gap else "없음")'; kubectl -n tmp-marker logs marker | tail -1
# 6. 서비스 기록
echo "전체 $(wc -l < ~/tmp-health.log)줄, 200 아님:"; grep -v ' 200$' ~/tmp-health.log | head -20
```
(처음 유실 조회는 MARKER 줄만 고르지 않아 이벤트 줄(`kind=Pod`)을 숫자로 읽다 실패했다. `|~ "^MARKER "`를 넣어 다시 했다.)

**결과**
| 시각(UTC) | 일 |
|---|---|
| 12:22:22 | MARKER 1번(앱 노드), Loki에 바로 들어옴 |
| 12:23:49 | 관리 노드 종료 |
| 12:24:07 | 관리 노드 NotReady, `loki-0` 이미 Pending(14초), CoreDNS는 둘 다 Running으로 보임, HPA 2개 |
| 약 12:25:35 | 새 관리 노드 Ready(종료 약 1분 45초 뒤) |
| 12:26:15 | CoreDNS 새 파드가 **새 관리 노드에**(앱 노드로 가지 않고 기다림), `loki-0` Init, HPA `cpu: <unknown>`(metrics-server 없음, 파드 수 그대로) |
| 12:27:42 | Loki·KEDA 3개·metrics-server Running, HPA `cpu: 0%/100%` |
- 서비스: 494초 동안 **모두 200**(끊김 0).
- 로그: MARKER **1~36번 모두 Loki에 있음, 빠진 번호 없음**(파드 기록 36번 12:28:13과 일치).
- 파드 수: 끝까지 2개(HPA가 값을 모르는 동안에도 바꾸지 않음).

**판단**
- 노드 분리 목적(관리 노드가 사라져도 서비스 정상)이 Loki·KEDA가 늘어난 뒤에도 유지된다.
- **CoreDNS 설정(`DoNotSchedule`·`minDomains 2`·`matchLabelKeys`) 첫 실제 확인**: 남은 노드로 몰리지 않고 새 노드를 기다렸다가 노드마다 1개로 돌아왔다.
- **로그 유실 0의 이유는 두 가지**:
  - 종료 전 줄(1~9번): 노드와 WAL(노드 디스크)은 사라졌는데 남았다 → `terminate-instances`는 전원을 바로 끄지 않고 OS 종료 절차를 밟아 kubelet이 파드를 정상 종료했고, Loki가 `flush_on_shutdown`으로 S3에 올렸다. `loki-0`이 종료 14초 만에 Pending이 된 것도 이 때문.
  - Loki가 없던 약 4분(약 10~30번): 앱 노드 Alloy가 보내지 못한 줄을 들고 재시도(약 20분)하다가 Loki가 돌아오자 보냈다.
- **한계**: 이 결과는 OS가 종료 절차를 밟는 경우(`terminate-instances`, 스팟 회수)다. 전원이 갑자기 나가거나 커널이 멈추는 하드웨어 장애는 종료 절차가 없어, Loki가 아직 S3에 안 올린 부분(최대 약 20분)이 사라질 수 있다는 설계상 한계가 그대로다. EC2에서 일부러 만들기 어렵다.
- HPA는 metrics-server가 없는 동안 값을 모르면 파드 수를 그대로 둔다 → 관리 노드 장애가 앱 파드 수를 흔들지 않는다.

### 실험 12. 클러스터 끄기(Loki·KEDA가 올라간 뒤 첫 끄기)
- 목적: 새로 넣은 Loki 버킷·역할이 끄기 뒤에도 남는지, 남을 위험 자원이 0인지 확인.
- 명령: 끄기 전 MARKER 파드 다시 만들기(마지막 #2, 12:33:48 UTC) → CloudShell에서 `cd ~/claude01 && bash services/app-bird-3/ops/down.sh`
- 결과: ApplicationSet 삭제 → ALB 1개 → 0개, 원본 DNS 레코드 정리, cluster 스택 삭제(약 10~15분). `check-keep post` 모두 통과: loki 역할·Loki 버킷 ✅ 유지, EKS·EC2·ALB·LBC 보안 그룹·EBS·EIP·DNS 0개.
- 판단: 끄기 순서 정상, 비용 0. 다음 켤 때 Loki에서 MARKER #2(12:33:48)까지 보이는지 확인(끄기 직전 로그 보존 확인).

### 이 날의 설정 변경(실험 근거로 반영)
- metrics-server 추가(실험 1).
- KEDA 1차 설정: CPU 100%·60초, 최소 2·최대 6, Git `replicas` 삭제(실험 5·7 근거, `infrastructure.md` 10-14장, lab-Q41). main 병합 뒤 클러스터에 적용(실험 9).
- `check-keep.sh`에 Loki 역할·로그 버킷 점검 추가.
- 예고 없는 노드 소실 원인·대비 정리(`infrastructure.md` 6장, lab-Q42).

## 2026-12-09

### 실험 13. 껐다 켠 뒤 끄기 직전 로그 확인(Loki 끄기 유실)
- 목적: 실험 12에서 끄기 직전까지 찍은 MARKER가 다음 켜기 뒤 Loki에서 모두 보이는지 확인(lab-Q40).
- 명령: `up.sh --from base`로 켜기 → Grafana(Loki)에서 MARKER 조회, 네임스페이스별 마지막 로그 시각 조회 → cluster 스택 이벤트 조회.
- 결과: MARKER는 #9(12:23:42 UTC)까지만 보임. 네임스페이스별 마지막 로그: argocd 12:23:46, monitoring 12:23:37, app-bird-3 12:27:00. 스택 이벤트: `LokiIdentity` 삭제 완료 12:35:27 → 노드그룹 삭제 시작 12:35:33.
- 원인: CloudFormation은 서로 의존하지 않는 자원을 동시에 지운다. Loki의 S3 권한(Pod Identity)이 노드그룹보다 먼저 지워져, 노드 drain 때 Loki가 종료하며 올리려던 메모리·WAL 로그(약 10분)가 S3에 못 올라갔다.
- 대책: ① `down.sh`에 logs 단계(dns 뒤, cluster 앞): ArgoCD 동기화 멈춤 → Loki 0개로 정상 종료(`flush_on_shutdown`) → `loki-0` 삭제 대기(3분 넘으면 멈춤). ② `cluster.yaml` 두 노드그룹에 `DependsOn: LbcIdentity, ExternalDnsIdentity, LokiIdentity, KarpenterIdentity` → 지울 때 노드가 먼저, 권한은 나중(안전장치).
- 판단: 다음 끄기 직전 MARKER를 다시 찍고, 그 다음 켜기에서 마지막 번호까지 보이면 확인 완료. `infrastructure.md` 6장 유실 표 갱신.

### 실험 14. 켠 직후 앱 노드 스팟 회수 → Karpenter 대신 띄움 → 합치기로 되돌림(계획 밖, 실제 발생)
- 계기: Karpenter 시험 전 시작 상태에서 앱 노드 나이(18분)가 관리 노드(32분)보다 짧아 원인 조회.
- 명령: `kubectl get events -A`(NodeNotReady·Disrupt), 앱 노드그룹 ASG `describe-scaling-activities`, `kubectl -n karpenter logs deploy/karpenter`.
- 결과(UTC):
| 시각 | 일 |
|---|---|
| 02:02:08 | 앱 노드그룹 노드 시작(켜기) |
| **02:15:54** | **EC2 스팟 중단 예고**로 ASG가 노드를 서비스에서 뺌(켠 지 14분) |
| 02:15:56 | Karpenter: 갈 곳 없는 파드(CoreDNS 등) 발견 → nodeclaim `app-vkrhs` 생성 |
| 02:15:58 | Karpenter 노드 시작 요청 |
| 02:16:04 | ASG가 대신할 노드 시작(0 → 1) |
| 02:16:28 | Karpenter 노드 준비 완료(예고 뒤 약 34초) → 파드가 먼저 그쪽으로 |
| 02:21:46 | Karpenter 합치기 **Underutilized**: 노드에 taint → 파드를 노드그룹 새 노드로 옮김 |
| 02:22:55 | Karpenter 노드·nodeclaim 삭제 |
- 판단:
  - `infrastructure.md` 10-16 "스팟 회수 때 노드 종류별 차이와 합치기"에서 예상한 흐름이 그대로 일어남: 재조정 권고 없이 2분 예고만 옴 → Karpenter 노드가 먼저 뜸 → 약 5분 뒤 합치기가 파드를 노드그룹 노드로 돌려놓고 Karpenter 노드를 지움. Karpenter 노드 비용은 약 7분.
  - 앱 파드 2개가 회수된 한 노드에 함께 있어, 예고부터 새 노드에 파드가 뜰 때까지(약 1분 안팎) 앱이 잠깐 멈췄을 수 있음(응답 기록 미확인). 파드를 두 노드에 나누는 것은 노드 2대 이상일 때만 의미가 있어 지금(앱 노드 1대)은 그대로 둠.
  - 같은 날 켠 지 14분 만에 회수됨 → 스팟 회수가 드물지 않음. 로그(Loki)는 관리 노드라 영향 없음.

### 실험 15. Karpenter 늘리기 1차: 3번째 파드를 Karpenter가 무시(선호 규칙 탓) → 규칙 바꿔 해결
- 목적: 부하로 KEDA가 늘린 파드를 Karpenter가 새 노드에 올리는지(10-16 시험 계획 1단계).
- 명령: `bash ~/tmp-cpu-load.sh 6 480`(02:36~02:44 UTC) → 파드·nodeclaim·Karpenter 로그 조회.
- 결과 1(앱): 02:37 KEDA 2 → 3, 3번째 파드 `Insufficient cpu`로 Pending. **Karpenter 로그에 이 파드가 10분 넘게 한 번도 안 나옴**, 오류도 없음, nodeclaim 0개. CPU 상한(4) 사용 0. 앱 노드 CPU 103%, 파드당 약 975m, 계산 약 19초. 동시 6에서 503이 간간이(파드당 SYNC 3 × 2 = 6 한도에 겹칠 때 즉시 거절, 설계대로).
- 결과 2(시험 파드, `default` 네임스페이스, pause, 앱과 같은 nodeSelector):
| 파드 | 선호 규칙 | 결과 |
|---|---|---|
| B | `karpenter.sh/nodepool DoesNotExist`(앱과 같음) | 약 40초 Pending, Karpenter 무시 |
| A | 없음 | 즉시 `found provisionable` → 2초 뒤 c6g.large 스팟 nodeclaim, Running |
| C | `eks.amazonaws.com/nodegroup In [app-bird-3-system]`, CPU 1200m(A 노드에 자리 없음) | 즉시 `found provisionable` → **두 번째** nodeclaim → 약 2분 뒤 Running |
- 원인: `karpenter.sh/nodepool`은 Karpenter가 NodePool을 고르는 라벨이라, 여기에 DoesNotExist를 걸면 선호(preferred)라도 "Karpenter 노드를 원하지 않는 파드"로 보고 느슨하게 하지 않고 넘긴다(관찰 근거, 공식 문서 문구는 미확인). 아침 스팟 회수 때(실험 14)도 Karpenter가 띄운 이유는 CoreDNS였고 앱 파드는 아니었다.
- 대책: 앱 `03-deployment.yaml`·`add-app.sh` 선호 규칙을 `eks.amazonaws.com/nodegroup In [app-bird-3-system]`(EKS가 노드그룹 노드에 자동으로 붙이는 라벨)로 바꿈. 노드그룹 이름은 `cluster.yaml` NodeGroup의 `NodegroupName`과 같아야 함(틀려도 선호만 안 먹고 동작은 됨).
- 판단: 대책 반영(main 병합·ArgoCD 동기화) 뒤 같은 부하로 늘리기 시험 다시(실험 16).
- 덧붙임(빈 노드 정리): 시험 파드가 사라진 뒤 시험 노드 2대가 02:59 함께 삭제(taint → 삭제, 이유 줄은 안 남음, 빈 노드 정리로 봄. 시험 파드를 누가 지웠는지는 미확인). main 병합 뒤 03:01 앱 파드 교체 때 새 파드를 Karpenter가 바로 잡아 노드 `app-fz567`을 띄웠으나, 예전 파드가 내려가며 새 파드 2개는 노드그룹 노드에 앉음 → 빈 노드 **03:07 `disrupting` Empty → 03:08 삭제**(약 7분). 앞으로 배포마다 Karpenter 노드가 잠깐 뜰 수 있음(몇 센트). 원인: 배포 방식은 이미 하나 내리고 하나 올림(`maxSurge: 0`, `maxUnavailable: 1`)이지만, 내려가는 파드가 preStop 10초·계산 마무리 동안 CPU 자리를 쥐고 있어 새 파드가 잠깐 Pending → Karpenter가 1초 안에 노드 요청 → 예전 파드가 사라지면 새 파드는 노드그룹 노드로 → Karpenter 노드는 빈 채 5분 뒤 정리. 사용자 2026-12-09: 그대로 둠(A안, `infrastructure.md` 10-16).

### 실험 16. Karpenter 늘리기 2차(새 선호 규칙) + 앱 하루 계산 한도 429
- 명령: `bash ~/tmp-cpu-load.sh 6 480`(03:09 UTC 무렵 시작) → nodeclaim·파드·HPA 이벤트·Karpenter 로그.
- 결과(UTC):
| 시각 | 일 |
|---|---|
| 03:10:44 | KEDA 2 → 3, **Karpenter 즉시 nodeclaim**(m7g.large 스팟) |
| 03:11:16 | 노드 준비(32초), 3번째 파드 Running |
| 03:12:44 | KEDA 3 → 4 → 5, Karpenter 두 번째 nodeclaim |
| 03:13:16 | 두 번째 노드 준비(32초) |
| 약 03:13 ~ | 모든 요청 **429 `{"limit":"daily"}`**, CPU 1~2%로 떨어져 5개에서 멈춤 |
| 약 03:21 | KEDA 5 → 4(`All metrics below target`, 부하 끝 약 7분 뒤 = 420초 설정) |
- 배치: 처음 2개는 노드그룹 노드, 늘어난 파드만 Karpenter 노드 → 설계대로.
- 429 원인: 앱(app-bird-2 코드)의 하루 서버 계산 한도 `limits.dailyGbSeconds` 5000. 요청마다 "걸린 초 × Lambda 메모리 1GB(`aws.lambda.api.memoryMb` 1024)"를 DynamoDB `app-bird-3-data` 항목 `limit#daily#<UTC 날짜>`의 `gbSec`에 더함. 한 건 약 19초 → 하루 약 260건. 오늘 부하 2번으로 5029.09. UTC 자정(한국 09시)에 풀림. 파드는 한도 도달을 60초만 기억(`guard.memoryTtlSeconds`).
- 조치(사용자 허락, 일회성): 같은 항목에서 `SET gbSecSaved = gbSec, gbSec = 0` → 원래 값 보존, 앱은 `gbSec`만 읽어 즉시 계산 재개(재시작 불필요).
- 판단: 새 선호 규칙으로 Karpenter 늘리기 정상(노드 준비 약 32초). 최대 6개·4코어 상한 도달은 아직 못 봄(다음 켜기 때 `tmp-cpu-load.sh 6 360`, 한 번에 약 2,900 GB-초). EKS에서 GB-초 한도를 어떻게 둘지는 lab-Q43 → 같은 날 lab-D034로 확정(하루 계산량 10배 50,000, 비용 상한은 Lambda 가격 0).

### 실험 17. 클러스터 끄기(새 logs 단계·Karpenter 노드 있는 채로 첫 끄기)
- 명령: 노드그룹 노드에 고정한 MARKER 파드(`eks.amazonaws.com/nodegroup=app-bird-3-system`, 1번 03:31:09 UTC) → `bash services/app-bird-3/ops/down.sh`.
- 결과: apps ✅ → alb 0개 ✅ → **karpenter**: nodeclaim `app-59pnk` 삭제 → Karpenter EC2 0개 ✅(다른 하나 `app-jktd8`은 그 전에 합치기로 지워진 것으로 봄) → dns ✅ → **logs**: ArgoCD 컨트롤러 0개 → Loki 0개 → `✅ Loki 정상 종료(flush_on_shutdown)` → cluster 스택 삭제 ✅ → `check-keep post` 모두 통과(Karpenter 역할 유지, Karpenter EC2·EKS·EC2·ALB·EBS·EIP·DNS 0개). 클러스터 비용 0.
- 판단: down.sh karpenter·logs 단계 첫 실행 정상. 노드그룹 DependsOn 안전장치는 이번 스택(예전 템플릿)에는 없었고 다음 켜기부터 들어감.
- 다음 켜기 때: Loki에서 MARKER 마지막 번호가 끄기 직전까지 보이는지(lab-Q40, 실험 13 대책 확인).


### 실험 18. 껐다 켠 뒤 끄기 직전 로그 확인(실험 13 대책 확인, lab-Q40)
- 명령: 켠 뒤 Loki에서 실험 17의 MARKER(1번 03:31:09 UTC부터 10초마다)와 네임스페이스별 마지막 로그 조회.
- 결과: MARKER 1~10(03:31:09~03:32:39) 빠짐 없음. 모든 네임스페이스 마지막 로그 약 03:32:46. Loki 30초 주기 작업이 03:32:46에는 있고 03:33:16에는 없음, MARKER 03:32:49 없음 → logs 단계에서 Loki가 멈춘 순간(03:32:46~49)까지 저장.
- 판단: **끄기 로그 유실 해결**(전에는 약 10분 유실, 실험 13). down.sh logs 단계(Loki 정상 종료)가 효과 있음.

### 실험 19. 부하 6동시 360초: 늘리기 상한 + 502 헤더 수집(lab-Q38)
- 명령: `bash ~/tmp-cpu-load2.sh 6 360`(대상 `https://lab.nc2030.com/api/prime/count`, 5xx 응답 헤더·본문을 `~/tmp-5xx.log`에), 약 14:02~14:08 UTC.
- 늘리기: KEDA 2 → 3(약 14:04) → 5(14:06:37). Karpenter nodeclaim 14:04:22·14:06:37(c6g.large 스팟 2대, 각 약 37초에 준비). 4코어 상한에 맞게 2대에서 멈춤. 5파드에서 끝남(6개는 못 봄, 부하가 IP 한도 429로 줄어든 탓으로 봄). 끝난 뒤 Karpenter 노드 1대 정리됨.
- 하루 계산량: `gbSec` 1,903(한도 50,000, lab-D034) → `daily` 429 없음. 후반 429는 IP 한도(분당 30, 한 IP에서 6동시)로 추정(본문은 안 남김).
- 503 10건: ALB `HTTPCode_Target_5XX_Count`(14:03 6, 14:04 2, 14:05 1, 14:06 1)와 같음 → 앱이 냄(파드 늘 때 잠깐 거절로 추정, 본문 미확인).
- **502 147건**: 모두 CloudFront `x-cache: Error from cloudfront`, 본문 "Failed to contact the origin", 0.3~0.4초. 분당 14:02 2 · 14:03 2 · 14:04 4 · 14:05 13 · 14:06 16 · 14:07 66 · 14:08 44(부하 가장 높을 때 몰림). 같은 시각 ALB: 요청 분당 최대 428, 동시 연결 최대 48, ELB 5xx·RejectedConnection·TargetConnectionError·ClientTLSNegotiationError 모두 0 → **요청이 ALB에 닿기 전 실패**.
- 확인해서 뺀 후보: CloudFront 원본 설정(keepalive 5초 < ALB idle 70초, read 60초, TLSv1.2, 시도 3회·연결 10초 — 10초 기다린 실패가 아님), ALB `client_keep_alive` 3600·HTTP/2, DNS(`origin-lab` = ALB IP 2개 `43.200.x`·`43.203.x` 같음), 경로(`/api/*` → 원본 origin). CloudFront 로그는 꺼져 있음.
- 판단: CloudFront↔ALB 연결 구간 문제로 좁혀짐, 원인은 지표로 못 가림 → 다음 켜기 때 CloudFront 표준 로그(502마다 원인 종류)를 켜고 같은 시험(lab-Q38).

### 실험 20. 관리 노드 커널 패닉(lab-Q42 ①)
- 명령: MARKER 파드를 노드그룹 노드(10-0-19-162)에 고정(14:25 무렵 1번, 10초마다) → 약 3분 뒤 Loki가 있는 관리 노드(10-0-1-203)에서 `kubectl debug node/... --profile=sysadmin -- chroot /host sh -c 'sync; echo c > /proc/sysrq-trigger'`(14:28:41 UTC, MARKER 약 25번).
- 결과: 같은 노드가 곧바로 재부팅(교체 아님, NotReady로 바뀌기 전에 돌아옴). `loki-0` 14:29:10 Unknown → 약 14:29:06 같은 노드에서 재시작(RESTARTS 1, 충돌 약 25초 뒤). 앱 `/api/health` 내내 200. Loki MARKER 1~45 전부, **빠진 번호 없음**.
- 판단: 노드가 재부팅으로 돌아오는 경우 로그 유실 0(노드 디스크의 Loki WAL이 남고, 앱 노드의 Alloy가 Loki가 돌아오자 이어 보냄으로 봄). **노드가 아예 사라지는 경우**(스팟 회수, 디스크도 없어짐)는 이번에 못 봄 → 그때는 S3에 아직 안 올린 로그 유실 가능. ②(자동 복구)는 실습에서는 급하지 않음.
- 남은 것: 디버그 파드 `node-debugger-ip-10-0-1-203...`(끄면 같이 사라짐).

### 이 날의 코드 변경(시험 중 준비, 브랜치 `8a2bf36`·`074f10c`)
- `ops/steps.sh`: 단계 제목에 UTC 시각(Loki 시각과 맞춰 보기).
- Grafana CloudWatch 기본 지표 대시보드: 역할 `app-bird-3-grafana`(base, CloudWatch 읽기, `aws/iam/pod-grafana-policy.json`), Pod Identity `GrafanaIdentity`(cluster, 노드그룹 DependsOn에 추가), 데이터 소스 CloudWatch, ConfigMap 대시보드(CloudFront us-east-1·ALB, ALB는 변수로 고름). 다음 켤 때 `up.sh --from base`로 반영 후 확인. check-keep 역할 점검은 역할이 생긴 뒤 추가(먼저 넣으면 끄기·켜기 점검이 막힘).

### 실험 21. 클러스터 끄기(새 삭제 순서 첫 확인 + 걸린 시간)
- 명령: `bash services/app-bird-3/ops/down.sh`(시각 기록 없이 실행) → 지워진 스택 ID로 `describe-stack-events`.
- 단계 결과: apps → alb 0개 → karpenter EC2 0개 → dns ✅ → logs ✅(Loki 정상 종료) → cluster ✅ → check-keep post 모두 통과.
- 삭제 순서(UTC): 스택 시작 14:37:41 → 앱 Identity 14:37:45(순서 지정에서 뺀 것) → 노드그룹 2개 14:37:50 시작·**14:42:16 완료** → 그 뒤 ExternalDns·Lbc·Loki·Karpenter Identity·PodIdentityAgent 14:42:16 시작·14:42:22 완료 → EKS 클러스터 14:42:23 시작·14:44:25 완료 → 스택 완료 14:44:25.
- **판단: 노드그룹이 지워진 뒤 권한이 지워짐 → DependsOn 안전장치 정상**(실험 13 원인 차단).
- 걸린 시간: cluster 단계 **6분 44초**(노드그룹 4분 26초 + 권한 6초 + EKS 2분 2초). check 단계 약 38초(다시 실행한 기록 기준). apps·alb·karpenter·dns·logs 단계 시간은 기록 못 함(시각 없이 실행, CloudTrail 조회 권한 없음) → 다음부터 단계 제목의 UTC 시각(`ops/steps.sh`, main 병합 뒤) 또는 줄마다 시각 붙이기로 켜기·끄기 모두 잼.

## 2026-12-10

### 실험 22. 클러스터 켜기(단계별 시간) + 앱 노드 스팟 중단
- 명령: `bash services/app-bird-3/ops/up.sh`(단계 제목에 UTC 시각).
- 단계 시작(UTC)·걸린 시간: check 01:56:05(24초) → base 01:56:29(1분 14초) → data·edge(5초) → app 01:57:48(5분 45초, CloudFront 로그 설정 갱신 탓) → cluster 02:03:33(**11분 11초**) → kubeconfig 02:14:44 → argocd 02:14:48. 전체 시간은 끝 시각을 못 남김.
- 스팟 중단: 앱 노드그룹 첫 노드 02:12:48 시작 → 02:20:55 "EC2 Spot Instance interruption notice"로 회수 → 대체 노드 02:21:02, Karpenter 노드 02:20:59 → api 파드 02:21:33 200. 켜기 직후 약 8분 만의 회수, 앱은 약 40초 만에 다시 응답.
- 확인: 역할 `app-bird-3-grafana`, loki·grafana Pod Identity, CloudFront 로그 켜짐, `ipPerMinute` 600, Grafana 파드에 `AWS_CONTAINER_*`. Grafana CloudWatch 데이터 소스는 처음에 logs만 오류 → `logs:DescribeLogGroups` 추가 후 `up.sh --only base`(02:31:52 UPDATE_COMPLETE) → "OK". 대시보드 `app-bird-3-cloudwatch` 있음.

### 실험 23. 부하 6동시 360초: 늘리기 기준 후보 비교(lab-Q24)
- 명령: CPU 부하 6동시 360초, 02:28:57~02:35:09 UTC.
- Prometheus(분당): CPU%(요청 700m 대비)·파드 = 02:30 139·2 / 02:31 93·3(대기 1) / 02:32 92·3 / 02:33 106·4 / 02:34 138·5 / 02:35 124·6. CPU 제한(스로틀링) 0~1% → 기준으로 못 씀.
- 늘리기: HPA 3(약 02:30) → 5(약 02:32) → 6(약 02:33:30). Karpenter nodeclaim 02:30:04·02:32:05(각 약 33~34초에 준비).
- ALB(분당 요청·5xx·평균 응답): 02:29 20·2·18.5초 / 02:30 15·3·16.4초 / 02:31 32·0·13.0초 / 02:32 37·0·10.3초 / 02:33 45·0·8.3초 / 02:34 46·0·7.7초.
- 클라이언트 5xx: 503 5건(02:29~02:30). CloudFront 표준 로그 191건 = 200 Miss 186 + 503 OriginError 5, **502 0건**.
- 판단: CPU 기준이 503만큼 일찍 반응함. 가장 뚜렷한 신호는 응답 시간. 503 비율 기준을 CPU와 OR로 더함(lab-D037).

### 실험 24. 502 재현 시험(짧은 요청, lab-Q38)
- 명령: `bash ~/tmp-fast-load.sh 6 180 0.5`(대상 `/api/health?r=…`, 6동시, 요청마다 0.5초 쉼).
- 1차(프록시 전, main `b3557ea`) 02:42:45~02:45:45: 1,982건(분당 약 660) **모두 200**, 502·503·429 0건. 분당 600을 넘었는데 429 없음 → health는 IP 한도에 세지 않는 것으로 추정.
- 2차(프록시 뒤, main `8379a09`) 03:00:41~03:03:41: 1,964건(분당 약 650) **모두 200**, 5xx 0건.
- 판단: 빠른 정상 요청으로는 프록시 앞뒤 모두 502 재현 안 됨, 프록시가 오류를 늘리지 않음. "빠른 429 홍수일 때 502" 가설은 이번 시험으로 확인도 부정도 못 함.

### lab-D037 배포 확인(Envoy 사이드카)
- main `8379a09` 병합 뒤 ArgoCD가 바로 못 가져감 → `argocd.argoproj.io/refresh=hard`로 새로고침 → 새 파드 2개 `2/2 Running`(새 파드 하나는 잠깐 Pending, 약 30초), lab `Synced/Healthy`.
- health 200(프록시 거침), HPA `cpu: 0%/100%, 0/5`(기준 2개), Prometheus `sum(envoy_cluster_upstream_rq_total)` 값이 들어옴(헬스 검사는 8080으로 바로 가서 안 셈).
- 판단: Envoy 설정이 실제로 받아들여짐(미검증 위험 해소).

### 실험 25. 클러스터 끄기(단계별 시간 첫 측정)
- 명령: `down.sh`를 `tee`로 기록하고 전체 시간을 잼(단계 제목에 UTC 시각), 03:03:52 UTC 시작.
- 단계별 시간: apps 03:03:52(3초) → alb 03:03:55(1초, ALB 0개) → karpenter 03:03:56(**1분 16초**, nodeclaim 1개 삭제) → dns 03:05:12(2초) → logs 03:05:14(6초, Loki 정상 종료) → cluster 03:05:20(**7분 4초**) → check-keep post 03:12:24(약 40초, 모두 통과).
- **전체 553초(9분 13초).** 이 중 cluster 단계가 약 77%. 실험 21의 6분 44초와 비슷함.
- 판단: 끄기 정상. 클러스터 비용 0. Grafana 역할도 check-keep에 들어간 뒤 첫 끄기에서 통과함.

### 실험 26. 클러스터 앞까지 다시 켜기(멱등) + 자원 전체 조회(lab-Q44 ⑩ 1차)
- 명령: `up.sh --to app`(03:34:22 UTC), 이어서 `~/tmp-inventory.sh`(스택 자원·태그 자원·IAM 역할·OIDC·SSM·로그 그룹·S3·예산·Route 53, 읽기만).
- 멱등: check 23초 → base 3초 → data 2초 → edge 3초 → app 약 5초, **전체 36초, 바뀐 것 없음**(바뀌면 몇 분 걸림). base~app 코드 = 실제 자원.
- 대조: 스택 4개의 자원은 분류 초안과 맞음. 스택 밖: `app-bird-3-ci`(manual), GitHub OIDC 공급자, SSM `deploy-key`·`origin-verify`, 예산, Route 53 영역 3개 → 꼭 손/일부러 남김과 맞음. 로그 그룹 없음.
- 태그 조회의 EC2 인스턴스·볼륨·ENI·fleet·스팟 요청·Pod Identity 연결은 지워진 자원의 흔적(태그 조회가 한동안 보여 줌) → 직접 조회로 볼륨 0·ENI 0·실행 중 인스턴스 0·열린 스팟 요청 0·EKS 클러스터 0 확인.
- **새로 찾은 구멍: Karpenter 인스턴스 프로파일 1개**(IAM, 경로 `/karpenter/`, 12-10 02:19 생성, 역할 1개 붙음). Karpenter가 스택 밖에서 만들고 끄기 때 남음. 비용 0, 하나만 있음(앞선 날 것은 없음 → 쌓이지는 않는 것으로 봄, 미확인). 문제: 역할이 붙어 있어 `--all`에서 노드 역할 삭제가 막힘.
- 기타: DynamoDB·ECR에 `ManagedBy=manual` 태그(처음 손으로 만든 뒤 스택으로 가져온 흔적, 지금은 스택 소속) → 태그 정정 필요. `lab`에 `ssm:GetParametersByPath` 권한 없음 → 조회는 이름으로 직접. 조회 스크립트가 오류 메시지의 계정 번호를 가리지 못함 → 스크립트로 옮길 때 전체 출력에 가림 적용.

### 실험 27. 새 check 단계 첫 실행(lab-Q44 ①②⑧, main `e7eff3d`)
- 명령: `up.sh --to app`, 07:54:42 UTC.
- check 34초: 비밀 헤더 `/app-bird-3/origin-verify` **있음**(새로 안 만듦) → check-keep pre 모두 ✅(CI 역할 줄 빠짐, 의도대로) → 손으로 할 것 ✅ 8·⚪ 1(CI 시크릿) → 경고 줄 없음.
- base 3초 · data 2초 · edge 3초 · app 약 5초, 바뀐 것 없음. **전체 47초**(실험 26의 36초 + 손 목록 확인 약 11초).
- 판단: ① 있으면 통과, ⑧ 표시 정상. cluster 직전 최종 확인(`gate stop`)은 cluster 단계 안이라 다음 켜기 때 첫 실행.

### 실험 28. 단계 순서 확인·백업 스택 첫 실행(lab-D036 f·h·i, main `43437dd`)
- 명령: `up.sh --to app`, 10:59:15 UTC. **전체 1분 37초**.
- 완전 기본: 1단계 도메인(공개 DNS) ✅, 2단계 루트 항목 ✅, 3단계 등록 업체 네임서버 = Route 53 영역 ✅ → 통과. helm 이미 있음(v3.19.0, 설치 안 함).
- check-keep pre: 백업 스택이 아직 없어 ❌ "확인 불가"로 1개 실패(경고만, 진행) → **고침**: 켜기 전 점검에서 백업 스택이 없으면 ➕ "up.sh backup 단계가 만듦"으로 표시.
- 손으로 할 것: 4단계 관리자 비밀번호 SSM ⚠(알림만), 5단계 배포 키 접속 ✅, 시크릿 ⚪.
- backup 스택 CREATE_COMPLETE(약 37초), base·data·app 갱신, edge 스택 CREATE_COMPLETE로 표시. data: 테이블 1105건 있어 되살리지 않음(의도대로).
- 비용 드는 자원 없음(EKS 만들지 않음).

### 실험 29. 자원 조회 첫 실행·ready 첫 실행(lab-Q44 ⑫, main `797c63b`)
- `inventory.py --save` (12:15 UTC): 스택 소속 27, 손 3, 스택 자체 5, EKS 3, ⚠ 스택 밖 13. 스택 밖 13 = EC2 Fleet 기록 12(Karpenter·노드그룹이 노드를 띄울 때 남긴 instant fleet, 비용 0) + 비밀 헤더 SSM 1(up.sh가 만듦) → 진짜 남은 자원 0. 조회가 이 둘을 따로 표시하게 고침. EKS 3(pod identity)은 클러스터가 꺼져 있는데 태그 조회에 남은 기록.
- `up.sh --to ready` (12:16 UTC): 완전 기본 ✅, AWS 사전 확인 ✅(Kubernetes 기본 버전, 스팟 역할 있음, vCPU 한도 96 ≥ 12), "✅ 클러스터 준비 완료". 걸린 시간 표 자동 표시: check 52초 · 스택 5개 18초 · ready 42초 = **1분 52초**, 비용 0.
- 판단: ready·조회 정상. check와 ready가 같은 점검을 두 번(약 40초) → 필요하면 나중에 줄임.

### 실험 30. bootstrap-lab.sh 미리 보기 첫 실행(lab-D036 m, main `1619cf4`)
- `bootstrap-lab.sh --dry-run`: 실행자 lab 확인 ✅, 배포 키 SSM 있음 → 건너뜀, CI 역할 있음 → 신뢰 정책·인라인 정책 2개를 저장소 JSON으로 다시 쓸 예정(미리 보기라 안 씀), 관리자 SSM 있음. 계정 ID 출력 없음.
- 판단: 지금 계정은 4단계가 이미 다 되어 있어 실제 실행은 필요 없음(실행하면 CI 역할 정책을 저장소 JSON과 같게 덮어씀). bootstrap-root.sh는 루트 CloudShell에서 공개 저장소로 실행해야 해 공개 저장소 동기화 뒤.

### 실험 31. 처음부터 끝까지 켜기 + 관리 노드 스팟 재조정(main `7409365`, 2026-12-11)
- 명령: `up.sh`(전체), 02:01:43 UTC. **합계 21분 39초**: check 14초(전체 점검은 ready로 미룸, 실험 29의 52초 → 14초) · 스택 5개 25초 · ready 1분 56초 · **cluster 10분 12초**(Kubernetes 1.37.3 기본 버전) · kubeconfig 6초 · argocd 6분 44초 · admin 2초(관리자 있음) · verify 2분(health 200, ALB 직접 차단). cluster 단계는 ready에서 확인해 다시 점검하지 않음(의도대로).
- 테이블 1106 → 1104건: 로그·세션 항목 TTL(`expiresAt`) 만료로 봄(사용자 데이터 아님).
- **관리 노드 스팟 재조정**: 02:12:48 관리 노드 그룹 0→1 → 02:14:02 EC2 재조정 권고(rebalance recommendation)로 새 인스턴스 먼저 띄움(첫 노드 74초 뒤) → 02:14:58 옛 인스턴스 서비스 제외·종료(옛 노드 NotReady·SchedulingDisabled → "does not exist in the cloud provider"로 삭제). NTH는 02:16:10 시작이라 관여 안 함(`enable-rebalance-draining: false`) — 관리형 노드그룹의 용량 재조정(스팟이면 자동)이 처리. 앱 노드는 그대로라 서비스 영향 없음, argocd 단계가 1~2분 늘었을 수 있음.
- 판단: 처음부터 켜기 약 22분, 스팟 재조정은 설계대로 동작. 고칠 것 없음.

### 실험 32. D037 늘리기(동시 12) + 502 원인 확정(lab-Q24·Q38, 2026-12-11)
- 명령: `bash ~/tmp-cpu-load2.sh 12 300`(약 02:25~02:30:33 UTC), 실험 31 직후.
- 늘리기: 파드 2개에 동시 12 → 대부분 즉시 503(0.02~0.2초) → 02:27:46 파드 4개(앱 노드 1대 추가) → 02:28:28 6개(Karpenter 노드 1대 추가, Pending 약 35초) → 02:29:02 6개 모두 Running, 이후 503 거의 없음, 02:30부터 전부 200(6~16초). 부하 시작부터 6개 준비까지 약 1분 40초. 노드 CPU 103%(파드 1개가 노드 1대를 다 씀).
- 5xx 출처: Envoy 5xx 합 3004(2,940건이 503, 처음 파드 2개에 몰림) = ALB `HTTPCode_Target_5XX` 3004, ALB 자체 502·503 0, Envoy `upstream_rq` 502 0·연결 리셋 0, 앱 로그 오류 0 → **502는 파드·ALB 밖**.
- CloudFront 표준 로그(`-cflogs`, 02:2x~02:30): 200 204 · 503 3,009 · **502 299건 모두 `OriginDnsError`**, 0.30~0.32초. 분당 502: 02:21 4·02:22 6·02:23 1·02:25 60·02:26 87·02:27 110·02:28 19·02:29 11·02:30 1.
- external-dns 로그: **`origin-lab` A·AAAA 레코드를 02:22:03에 처음 만듦**(클러스터를 끄면 지움). 공개 NS 4개 = Route 53 위임 4개(위임 문제 아님), 레코드 조회 정상.
- SOA: `TTL 900`, 최솟값 `86400` → "없음" 답을 최대 900초 기억(부정 캐시).
- 판단: **원인 확정** — 켜는 동안(레코드가 생기기 전) CloudFront 엣지가 `origin-lab`을 물어 "없음"을 받아 최대 15분 기억 → 부하로 여러 엣지 서버가 원본에 붙을 때 그 기억이 남은 곳에서 502(바로 실패라 0.3초). 기억이 만료되며 02:28부터 줄어 사라짐. 예전 "켠 직후에만 나고 쉬면 재현 안 됨"(실험 6·8·19·24)과도 맞음. 대책: SOA TTL·최솟값 60(`bootstrap-root.sh` 5-1, `check-manual` 점검 추가). 02:42 UTC 루트로 적용 완료(SOA `60 … 1209600 60`), 다음 켜기 때 같은 시험으로 확인.
- ⑤ 429 홍수 시험(lab-Q38)은 이번에 하지 않음: 502 원인이 확정돼 다음 켜기 때 SOA 60초 효과 확인과 함께 다시 판단.

### 실험 33. 클러스터 끄기(기본 수준, 시간표 자동 출력 첫 확인, 2026-12-11)
- 명령: `down.sh`(수준 cluster), 02:44:22 UTC. **합계 9분 12초**: apps 2초 · alb 1초(ALB 0개) · **karpenter 1분 15초**(nodeclaim 2개 삭제 → Karpenter EC2 0개 → **인스턴스 프로파일 0개 자동 정리**) · dns 2초(`origin-lab` 레코드 없음) · logs 6초(Loki 정상 종료) · **cluster 7분 4초** · stacks·purge·base 0초(cluster 수준이라 건너뜀) · check 42초.
- `check-keep post` 모두 통과: 무료 유지(역할 8개·버킷·VPC·서브넷·실행 템플릿·SSM 2개), 보존(DynamoDB·ECR·인증서 2개·CloudFront·비밀 헤더), 남을 위험 0개(EKS·EC2·Karpenter EC2·프로파일·ALB·LBC 보안 그룹·EBS·EIP·DNS).
- 판단: 실험 25(약 9분)와 같은 흐름, Karpenter 프로파일 자동 정리 확인. 클러스터 비용 0. 오늘 켜고 끄기 합계 약 31분(켜기 21분 39초 + 끄기 9분 12초).
