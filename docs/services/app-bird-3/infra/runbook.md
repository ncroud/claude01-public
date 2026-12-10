# app-bird-3 구성 절차

> 상태: **사용 중**(2026-12-05 정리) | 위치: `docs/services/app-bird-3/infra/`
> 읽는 순서: **평소에는 1장(켜기)·2장(끄기)만** 본다(자동). 0장은 처음 한 번(손). 4장은 자동화 전 손 설치 기록이며, 손으로 할 때 `services/app-bird-3/manual/README.md` 표가 단계별로 여기를 가리킨다.
> "내린다"는 클러스터 삭제(되돌릴 수 있음)인지 남겨 두는 스택 삭제(데이터 영향)인지 먼저 묻는다.

| 장 | 내용 | 자동/손 | 언제 |
|---|---|---|---|
| 0 | 이름·태그, IAM·비용·CI 준비 | 손 | 처음 한 번 |
| 1 | 켜기 `ops/up.sh` | 자동 | 테스트할 때마다 |
| 2 | 끄기 `ops/down.sh` | 자동 (+손: 배포 키) | 테스트 끝날 때 |
| 3 | 스크립트 규칙 | — | 스크립트 고칠 때 |
| 4 | 자동화 전 손 설치 기록(콘솔 절차), 4-5 배포 키, 4-6 비밀 헤더 | 손 | 손으로 할 때·비밀 값 |
| 5~6 | 확인 필요, 실제 값 기록 | — | 참고 |

## 0. 처음 준비 순서 (손, 한 번 — lab-D036 i)
앞 단계가 끝나야 다음 단계가 됩니다. `up.sh`가 맨 처음 이 순서로 확인하고(`ops/check/check-manual.sh start`), 빠진 것이 있는 **첫 단계에서 멈춥니다**(뒤 단계는 확인 안 함).

| 단계 | 누가 / 어디서 | 할 일 | 스크립트 확인 |
|---|---|---|---|
| 1. AWS 밖 준비 | 사람 / 등록 업체·GitHub | 도메인 구입, 루트 MFA, GitHub 저장소 관리 권한 | 도메인: 공개 DNS. MFA·권한: ⚪ 직접 확인 |
| 2. 루트 | 루트 / 콘솔 | `lab` 사용자·정책(0-1), OIDC 공급자, Route 53 영역, 예산(0-2) | ✅ |
| 3. AWS 밖 연결 | 사람 / 등록 업체 | Route 53 영역 네임서버 4개 입력, 전파 대기 | 공개 DNS 네임서버 = 영역 네임서버 |
| 4. `lab` 손 작업 | `lab` / CloudShell | 배포 키 SSM(4-5 B), CI 역할(0-3), 관리자 비밀번호 SSM | 배포 키는 클러스터 직전에 멈춤, 나머지 알림 |
| 5. GitHub 등록 | 사람 / GitHub | 배포 키 공개 키, 시크릿 `LAB_CI_ROLE_ARN` | 배포 키 접속 확인, 시크릿 ⚪ |
| 이후 | `up.sh` → (백지면) Actions `app-bird-3-image` + `git pull` → `up.sh --from cluster` → Actions `app-bird-3-frontend` | 자동 | |

평소(백지가 아닐 때)는 1~5단계가 이미 되어 있어 `up.sh` 하나로 끝납니다.

**자동화(2026-12-10~, 미실측)**: 2단계 = 루트로 `bash services/app-bird-3/ops/bootstrap-root.sh`(정책·그룹·사용자·OIDC·Route 53 영역(ID가 없을 때)·비용 태그·예산, 알림 이메일은 물어봄), 4단계 = `lab`으로 `bash services/app-bird-3/ops/bootstrap-lab.sh`(배포 키 SSM·공개 키 안내, CI 역할·인라인 정책 2개). 둘 다 있으면 건너뛰고 `--dry-run`으로 미리 보기. 남는 손: 루트 MFA, `lab` 콘솔 비밀번호·MFA, 네임서버(3단계), GitHub 등록(5단계), 관리자 비밀번호. 루트 CloudShell에 저장소가 없으면 공개 저장소(claude01-public)를 받아 실행.

## 0-0. 이름·태그 규칙
- 스택(서울): `app-bird-3-base`(VPC·역할·실행 템플릿), `app-bird-3-app-<앱>-data`(테이블·ECR, 보존), `app-bird-3-app-<앱>`(파드 역할·원본 인증서·S3·CloudFront·레코드), `app-bird-3-cluster`(EKS, 켤 때마다). us-east-1: `app-bird-3-app-<앱>-edge`(CloudFront 인증서). 템플릿 `services/app-bird-3/aws/cfn/`.
- 태그: `Service=app-bird-3`, `Env=lab`, 앱 자원은 `App=<앱>`(비용 할당 태그 활성화 2026-12-05).
- 데이터 자원(S3, DynamoDB, ECR)은 `DeletionPolicy: Retain`.

## 0-1. IAM 준비 (루트, 한 번)
1. IAM → 정책 → 정책 생성 → JSON에 `services/app-bird-3/manual/iam/lab-operators-policy.json` 붙여넣기 → 이름 `lab-operators-policy`. 저장 전 정책 검사 경고를 확인한다.
2. IAM → 사용자 그룹 → `lab-operators` 생성 → 위 정책만 연결.
3. IAM → 사용자 → `lab` 생성 → 그룹 `lab-operators`에 추가 → MFA 등록(권장). CLI용 접근 키가 필요하면 이때 만들고 값은 채팅·문서에 쓰지 않는다.
4. 확인: `lab`으로 CloudShell(서울)에서 허용 6개(EKS·ECR·VPC 조회, us-east-1 CloudFormation, 버킷 목록, IAM 읽기)는 성공, 거부 6개(us-west-2, Lightsail, 상용 calc DynamoDB 테이블, Lambda, IAM 사용자 생성)는 실패하는지. 2026-12-03 전부 통과.
5. GitHub OIDC 공급자(`token.actions.githubusercontent.com`)가 이미 있는지 IAM → 자격 증명 공급자에서 확인. 없으면 루트가 만든다(CI 단계 전).

되돌리기: 사용자 → 그룹 → 정책 순서로 삭제.

## 0-2. 비용 안전망 (루트, 한 번)
1. 비용 할당 태그: 사용자 정의 탭에서 `Service` 활성화(2026-12-03 완료). 필요하면 `Env`도 활성화해 prod·lab 비용을 나눈다. 예산 필터에 나타나기까지 최대 24시간, 활성화 이후 비용만 태그로 걸러진다.
2. 계정 전체 예산 `account-total`: 범위 모든 AWS 서비스, 월별 고정(최근 월 평균 + 여유), 알림 실제 80%·100%, 예측 100%(2026-12-03 완료).
3. 비용 이상 탐지: 모니터 유형 AWS 서비스, 개별 알림, $5 이상.
4. app-bird-3 태그 예산 `app-bird-3`: 월 $15, 필터 `Service`=`app-bird-3`, 알림 실제 50%·80%·100%, 예측 100%. 태그 값이 필터에 나타나려면 태그가 붙은 자원의 비용이 먼저 집계돼야 하므로 1단계(ECR) 다음 날 만든다.
- 태그 예산만으로는 모든 비용이 잡히지 않는다(노드그룹 EC2, LB Controller가 만든 ALB, 공인 IPv4). 노드 실행 템플릿과 LB Controller 기본 태그에 `Service=app-bird-3`을 넣고, 빠진 비용은 계정 전체 예산이 잡는다.
- Budgets는 알림만 하고 몇 시간 늦다. 삭제 후 남은 자원 확인은 2장 스크립트로 한다.

## 0-3. CI 역할과 GitHub 설정 (사용자 `lab`, 한 번)
1. IAM → 역할 → 역할 생성 → **사용자 지정 신뢰 정책** → `services/app-bird-3/manual/iam/ci-role-trust.json` 붙여넣기(`<ACCOUNT_ID>` 바꿈). 신뢰 조건의 `sub`는 app-bird-2 CI 역할과 같은 형식(저장소·조직 ID 포함)이다.
2. 권한 정책은 고르지 않고 다음 → 이름 `app-bird-3-ci`, 태그 `Service=app-bird-3`, `Env=lab`, `ManagedBy=manual` → 생성.
3. 역할 → 권한 → 인라인 정책 생성 → JSON에 `services/app-bird-3/manual/iam/ci-role-policy.json`(`<ACCOUNT_ID>` 바꿈) → 이름 `app-bird-3-ci-ecr`.
4. GitHub `claude01` → Settings → Secrets and variables → Actions → **New repository secret**: 이름 `LAB_CI_ROLE_ARN`, 값 = 역할 ARN.
5. 워크플로 `.github/workflows/app-bird-3-image.yml`은 `main`에 있어야 실행된다. **기본은 자동**: `main`에서 앱 코드(`services/app-bird-2/pod/`, 그것이 쓰는 `backend/`, 설정, `services/app-bird-3/build/image/`)가 바뀌면 빌드한다. 수동 실행(Actions → app-bird-3-image → Run workflow)도 된다. 자동을 끄려면 같은 화면의 Variables 탭에서 저장소 변수 `LAB_IMAGE_AUTO=false`. 4번 시크릿이 없으면 빌드를 건너뛰고 알림만 남긴다.
6. 확인: 실행 요약의 이미지 주소, ECR에 커밋 7자리 태그 이미지(약 15MB, 첫 빌드 14.98MB, arm64). 실행 요약에 캐시 적중 여부가 나온다.
7. ECR 수명 주기(한 번): `services/app-bird-3/manual/README.md` — 최근 30개만 유지(lab-Q12).

## 1. 켜기 (자동, 테스트할 때마다)
CloudShell(서울, 사용자 `lab`), 저장소 폴더에서:
```bash
cd ~/claude01 && git pull -q && bash services/app-bird-3/ops/up.sh
```
- 처음 보거나 바뀐 게 많으면 `--pause`(단계마다 Enter/s/q). 단계만 고르기 `--only`·`--from`·`--skip`, 목록 `--list`(`services/app-bird-3/ops/README.md`).
- 단계: check → base → data → edge → app → **cluster(여기부터 비용, 15~20분)** → kubeconfig → argocd → admin → verify. 전체 약 30분.
- 끝 확인: `verify`가 `https://<도메인>/api/health` 200, ALB 직접 접속 막힘.
- 점검(2026-12-10~): check 단계는 남아야 할 것(check-keep pre, 앱 이미지 포함)과 손으로 할 것(`ops/manual.yaml`)을 표로 보여 주고 빠지면 **경고만**, cluster 단계 직전에 다시 확인해 빠졌으면 **멈춤**(비용 0) → 채우고 `up.sh --from cluster`. 손으로 할 것만 보기: `bash services/app-bird-3/ops/check/check-manual.sh`.
- 준비물: SSM 배포 키(없으면 cluster 직전에 멈춤 → 4-5 B로 새로 만듦), 앱별 비밀 헤더(없으면 check 단계가 무작위로 만듦, lab-Q44 ①; 손으로는 4-6).
- **GitHub 배포 키를 지워 두었다면**(SSM 키만 남김, 2026-12-05부터 이 방식): check는 통과하지만 argocd 단계에서 ArgoCD가 저장소를 못 읽어 앱 동기화가 5분 기다리다 멈춘다. 켜기 전에 같은 키를 다시 등록한다(개인 키는 화면에 나오지 않음):
  ```bash
  aws ssm get-parameter --name /app-bird-3/argocd/deploy-key --with-decryption --query Parameter.Value --output text > ~/k && chmod 600 ~/k && ssh-keygen -y -f ~/k; rm -f ~/k
  ```
  나온 한 줄(`ssh-ed25519 ...`) → GitHub `claude01` → Settings → Deploy keys → Add deploy key, 제목 `argocd-app-bird-3`, **Allow write access 체크 안 함**. 새 키로 바꾸려면 4-5 B.
- 화면 보기(사용자 PC, 크롬 — 사파리는 localhost 로그인 쿠키 문제, troubleshooting 16): 먼저 `aws eks update-kubeconfig --name app-bird-3 --region ap-northeast-2`
  | 화면 | 연결(창을 켜 둠) | 주소 | 비밀번호 |
  |---|---|---|---|
  | ArgoCD | `kubectl -n argocd port-forward svc/argocd-server 8080:80` | http://localhost:8080 | `kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' \| base64 -d` |
  | Grafana | `kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80` | http://localhost:3000 | `kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' \| base64 -d` |
  관리 노드가 바뀌면 연결이 끊긴다 → 파드가 다시 Running이면 연결 명령을 다시.
- 오류: `troubleshooting.md`(예: 15번 LBC 웹훅 인증서는 `install.sh`가 자동으로 맞춤).

## 1-1. 다음 켜기 한 번에 할 일 (12-10 정리, 시험이 끝나면 지움)
CloudShell에서 위에서부터 순서대로. 각 단계 출력을 붙여 주면 판단·기록. UTC 시각은 단계 제목에 찍힘.

**① 켜기 + 전체 시간**
```bash
cd ~/claude01 && git pull -q && S=$(date -u +%s); bash services/app-bird-3/ops/up.sh 2>&1 | tee ~/tmp-up-$(date -u +%Y%m%d).log; echo "전체 $(( $(date -u +%s)-S ))초"
```

**② 기본 확인** (파드 `2/2`, health 200, HPA 기준 2개 `cpu …, …/5`, ArgoCD `Synced/Healthy`)
```bash
aws eks update-kubeconfig --name app-bird-3 --region ap-northeast-2 >/dev/null; kubectl -n app-bird-3 get pods; kubectl -n app-bird-3 get hpa; kubectl -n argocd get application lab -o custom-columns=SYNC:.status.sync.status,HEALTH:.status.health.status,REV:.status.sync.revision; curl -s -o /dev/null -w 'health %{http_code}\n' https://lab.nc2030.com/api/health
```
- REV가 main 최신이 아니면: `kubectl -n argocd annotate application lab argocd.argoproj.io/refresh=hard --overwrite`

**③ Prometheus 포트 열기** (창을 닫기 전까지 유지)
```bash
(kubectl -n monitoring port-forward svc/kps-prometheus 9090 >/dev/null 2>&1 &); sleep 3; curl -s 'localhost:9090/api/v1/query?query=sum(envoy_cluster_upstream_rq_total)'; echo
```

**④ lab-D037 503 기준이 늘리기를 일으키는지** (lab-Q24) — 동시 12로 칸(파드당 동시 3·대기 1)을 넘겨 503을 냄
```bash
date -u +"시작 %FT%TZ"; bash ~/tmp-cpu-load2.sh 12 300; date -u +"끝 %FT%TZ"
```
다른 창에서 30초마다 503 비율·HPA:
```bash
for i in $(seq 1 14); do date -u +%T; curl -s 'localhost:9090/api/v1/query' --data-urlencode 'query=100*sum(rate(envoy_cluster_upstream_rq{envoy_cluster_name="app",envoy_response_code="503"}[1m]))/sum(rate(envoy_cluster_upstream_rq_total{envoy_cluster_name="app"}[1m]))' | grep -o '"value":\[[^]]*\]'; kubectl -n app-bird-3 get hpa --no-headers; sleep 30; done
```
- 볼 것: 503 비율 5% 넘고 2분 뒤 REPLICAS가 느는지, CPU 기준보다 먼저인지.

**⑤ 502 재현: 429 홍수** (lab-Q38) — IP 한도(분당 600)에 세는 경로로 쉬지 않고
```bash
sed -i 's#^N=.*#N=${1:-6}; T=${2:-180}; Z=${3:-0.5}; URL=${URL:-https://lab.nc2030.com/api/health}#' ~/tmp-fast-load.sh
date -u +"시작 %FT%TZ"; URL=https://lab.nc2030.com/api/prime/count bash ~/tmp-fast-load.sh 6 180 0; date -u +"끝 %FT%TZ"; grep -c '^==' ~/tmp-fast-5xx.log
```
- 502가 나면 CloudFront 로그(`<FRONTEND_BUCKET>-cflogs`, `cloudfront/`, 약 5~10분 뒤 도착)에서 `x-edge-detailed-result-type` 확인.

**⑥ 끄기 + 전체 시간**
```bash
cd ~/claude01 && S=$(date -u +%s); bash services/app-bird-3/ops/down.sh 2>&1 | tee ~/tmp-down-$(date -u +%Y%m%d).log; echo "전체 $(( $(date -u +%s)-S ))초"
```

## 2. 끄기 (자동 + 손 하나)
- 깊게 지우기(2026-12-10~, 미실측): `down.sh --level app --purge all`(CloudFront·인증서·화면 버킷·파드 역할까지) / `--level data --purge all`(+ DynamoDB 백업 후 삭제·ECR). DynamoDB는 백업 버킷에 지운 시각 이름으로 저장하고 테이블 이름을 입력해야 지움. 다시 켜기 `up.sh`: 빈 테이블은 최신 백업으로 되살림(`RESTORE=<시각>|none`), 이미지·화면 파일은 Actions `app-bird-3-image`·`app-bird-3-frontend` 실행(없으면 up.sh가 지운 기록과 함께 알려 줌). 백업 목록: `python3 services/app-bird-3/ops/backup.py list app-bird-3-data`.
- 전부 지우기(2026-12-10~, 미실측): `down.sh --level all --purge all` = data 수준 + base(VPC·역할 7개·Loki 버킷과 로그·실행 템플릿) + 비밀 헤더 SSM. `app-bird-3` 입력(또는 `CONFIRM_ALL=app-bird-3`). 남는 것: 백업 버킷, 배포 키 SSM, 손 항목(0장). 다시 켜기는 `up.sh`가 base부터 새로 만듦(lab-D036 j·k).
- 남은 자원(2026-12-10~, 미실측): 스택은 없는데 남김 자원(버킷·테이블·ECR·역할·VPC 등)이 남았으면 `up.sh`가 목록을 보이고 멈춤. 그대로 쓰기: `up.sh --orphan import`(가져온 뒤 이어서 배포), 새로 만들기: `down.sh --level … --purge`로 지운 뒤 다시.
- 자원 조회(2026-12-10~): `python3 services/app-bird-3/ops/check/inventory.py --save`(지우기·켜기 앞뒤), 비교 `… --diff <앞 파일> [<뒤 파일>]`. 소속 ⚠ 스택 밖 = 남은 자원.
- 준비만 확인(2026-12-10~, 전체 점검은 ready에서 한 번: 같은 실행에 ready가 없을 때만 check에서 경고): `up.sh --to ready` = 클러스터 직전까지 만들고 최종 확인(남아야 할 것·손 항목·앱 이미지·도구·AWS 사전 확인: Kubernetes 버전 지원, 스팟 서비스 연결 역할(없으면 만듦), vCPU 한도 ≥ 앱 노드 최대+관리 노드+Karpenter 상한). 빠지면 멈추고 할 일 안내, 다 되면 "✅ 클러스터 준비 완료". 비용 0. 이어서 `up.sh --from cluster`.
```bash
cd ~/claude01 && bash services/app-bird-3/ops/down.sh
```
- 단계: apps(ApplicationSet 삭제 → ALB 정리 시작) → alb(0개 대기) → karpenter(Karpenter 앱 노드 삭제, 0대 대기) → dns(`origin-<앱>` 레코드 삭제 확인) → logs(Loki 정상 종료로 남은 로그를 S3에 올림) → cluster(스택 삭제) → check(`check-keep.sh post`, 남을 위험 0개).
- **손**: 오래 끌 때는 배포 키를 지운다(lab-D020): GitHub `claude01` → Settings → Deploy keys → `argocd-app-bird-3` 삭제(이것만으로 키가 저장소를 못 엶). SSM `/app-bird-3/argocd/deploy-key`는 남겨 두면 다음에 1장 명령으로 같은 키를 다시 등록할 수 있고, 지우면 4-5 B로 새로 만든다. 곧 다시 켤 거면 둘 다 남겨 둔다.
- 남는 것(보존): base·data·edge·app 스택(무료이거나 월 1달러 미만). 지우려면 사용자 허락 후, Retain 자원(S3, DynamoDB, ECR)은 따로 판단한다.

## 3. 멱등 스크립트 규칙 (lab-D010)
스택 배포는 `services/app-bird-3/ops/steps.sh`의 공통 함수가 한다.
```
스택 배포(steps.sh)
  ├─ 상태 확인
  │    ROLLBACK_COMPLETE      → 지우고 다시 생성
  │    UPDATE_ROLLBACK_FAILED → 멈추고 알림(사람이 판단)
  │    *_IN_PROGRESS          → 끝날 때까지 기다림
  ├─ (선택) 드리프트 감지: block / warn / off
  ├─ 이름 고정 자원이 스택 밖에 있으면 import (lab-Q07)
  └─ aws cloudformation deploy --no-fail-on-empty-changeset
```
- 수동 설치 → CloudFormation 전환은 import로 한다(기존 자원을 새로 만들지 않고 스택에 편입).
- 클러스터 안은 `helm upgrade --install`과 ArgoCD로 멱등하게 둔다.
- **임시 스크립트 이름**(사용자 2026-12-04): 다음 단계에서 다른 방식(템플릿·ArgoCD 등)으로 대체될 스크립트는 이름 앞에 `tmp-`를 붙인다. 지금: `services/app-bird-3/manual/tmp/tmp-apply.sh`(ArgoCD 전 수동 적용, 이후 비상용), `services/app-bird-3/manual/tmp/tmp-add-api-behaviors.sh`(CloudFront 동작 추가, 템플릿으로 대체). 계속 쓰는 스크립트(`make-settings.sh`, `set-tag.py`, `build.sh`, `apply_overrides.py`)는 붙이지 않는다. 대체되면 지운다.

## 4. (손) 자동화 전 단계별 설치 기록
> 평소에는 1·2장을 쓴다. 이 장은 처음에 콘솔로 만든 기록이고, 손으로 할 때 단계별 참고다. 자동 단계와 대응은 `services/app-bird-3/manual/README.md` 표. 스택 이름은 0장이 최신이다(아래 `lab-cert`·`lab-base`·`lab-cluster`는 옛 이름).

화면은 클러스터 없이도 뜨므로 먼저 만든다(사용자 2026-12-03). `/api`는 5단계 전까지 응답이 없다(안내 방식 lab-Q06).

| 단계 | 내용 | 템플릿화 |
|---|---|---|
| 1 | ECR 저장소, Dockerfile, 이미지 CI(자동/수동 선택, 0-3장) | `lab-base` 일부 |
| 2 | 화면: S3 프런트, CloudFront(`/api` 원본은 `origin-lab`으로 미리 지정), ACM us-east-1, `lab` 레코드, 화면 CI(lab 설정으로 빌드 → S3) | `lab-cert`, `lab-base` |
| 3 | VPC + EKS + 노드그룹, kubectl 접속 | `lab-base` VPC(콘솔로 먼저 만듦 2026-12-03), `lab-cluster` |
| 4 | 매니페스트 `kubectl apply`, 파드 확인 | Git `cluster/apps/lab/` |
| 5 | LB Controller, ALB, ACM 서울, `origin-lab` → `/api` 연결 | `lab-cluster` IAM, ArgoCD |
| 6 | ArgoCD, 4~5단계를 Git 기준으로 전환 | 스크립트 |
| 7 | 관측(Prometheus, Loki→S3, Grafana+CloudWatch) | ArgoCD |
| 8 | Karpenter, 노드 증감을 관측 도구로 확인 | `lab-cluster`, ArgoCD |
| 9 | 전체 삭제 → 재생성 리허설 | `prd.md` 6장 V1·V2 |

## 4-2. 2단계 콘솔 절차 (화면: 인증서·S3·CloudFront·레코드)
AWS 작업은 사용자가 콘솔에서 직접 한다. 사용자 `lab`으로 로그인한다. 모든 자원에 `Service=app-bird-3` 태그를 붙인다.

**시작 전 확인: 상용 배포를 건드리지 않기**
- 상용 calc CloudFront 배포 ID는 `<CF_DISTRIBUTION_ID>`다. 이 배포는 열지도, 고치지도 않는다.
- 편집 화면에 들어가기 전에 배포 ID, 대체 도메인, 태그를 확인한다. 대체 도메인은 `lab.nc2030.com`이어야 하고, 태그는 `Service=app-bird-3`이어야 한다.
- 상용 정책(`app-bird-2-...`)은 고치지 않는다. 필요하면 복제해서 `app-bird-3-...` 이름으로 새로 만든다.

**1) ACM 인증서 (리전: 미국 동부 버지니아 북부, us-east-1)**
1. ACM → 인증서 요청 → 퍼블릭 인증서를 고른다.
2. 도메인 `lab.nc2030.com`을 넣고 DNS 검증을 고른다. 태그 `Service=app-bird-3`을 붙인다.
3. "Route 53에서 레코드 생성"을 누른다. 상태가 "발급됨"으로 바뀔 때까지 기다린다(보통 몇 분).

**2) S3 버킷 (리전: 서울, ap-northeast-2)**
1. 버킷 이름은 `app-bird-3-frontend-<계정 ID 대신 임의 접미사>`로 정한다. 실제 이름은 6장에 적는다.
2. 퍼블릭 액세스 차단은 4개 모두 켠다. 버전 관리는 끈다. 기본 암호화는 SSE-S3로 둔다. 태그를 붙인다.
3. 버킷 정책은 CloudFront를 만든 뒤 콘솔이 보여 주는 OAC 정책을 붙여 넣는다.

**3) CloudFront 정책과 함수 (상용 설정을 복제한다)**
1. 원본 요청 정책 `app-bird-3-origin`을 만든다.
   - 헤더: `Origin`, `Content-Type`, `Accept`, `CloudFront-Viewer-Address`(사용자 IP)
   - 목록에 없는 헤더(`Content-Type` 등)는 입력란에 이름을 직접 적고 사용자 지정 헤더로 추가한다. 상용 정책도 이 4개다(`create-cloudfront.py`).
   - 쿠키: 모두. 쿼리 문자열: 모두. `Host`는 넣지 않는다.
   - 상용 정책은 같이 쓰지 않고 복제해서 새로 만든다(사용자 2026-12-03, A안). lab 실험이 상용에 번지지 않고, lab을 지울 때 같이 지울 수 있다.
2. 캐시 정책 `app-bird-3-api`를 만든다. 최소 0, 기본 0, 최대 1일로 두고, 쿼리 문자열을 캐시 키에 넣는다.
3. 함수 `app-bird-3-spa`를 cloudfront-js-2.0으로 만들고 게시한다. 코드는 `services/app-bird-2/infra/create-cloudfront.py`의 SPA 함수와 같다. 점(`.`)이 없는 경로를 `/index.html`로 바꾼다.

**4) CloudFront 배포**
1. 원본 2개를 만든다.
   - S3 버킷, 원본 액세스 제어(OAC, SigV4 항상 서명)를 새로 만든다.
   - 사용자 지정 원본 `origin-lab.nc2030.com`, HTTPS만 사용, 최소 원본 TLS 1.2(상용과 같음), 응답 제한 시간 60초. ALB는 5단계에 생기므로 그 전까지 `/api` 호출은 실패한다.
2. 동작(위에서부터 순서대로)
   | 경로 | 원본 | 캐시 정책 | 원본 요청 정책 |
   |---|---|---|---|
   | `/api/admin/*` | origin-lab | CachingDisabled | app-bird-3-origin |
   | `/api/jobs/*` | origin-lab | CachingDisabled | app-bird-3-origin |
   | `/api/*` | origin-lab | app-bird-3-api | app-bird-3-origin |
   | 기본(`*`) | S3 | CachingOptimized | 없음 |
   - 모든 동작에 HTTPS로 리디렉션과 응답 헤더 정책 SecurityHeadersPolicy를 적용한다. `/api` 동작은 허용 메서드를 GET~DELETE 전체로 둔다.
   - 기본 동작의 뷰어 요청에 함수 `app-bird-3-spa`를 연결한다.
3. 설정: 대체 도메인 `lab.nc2030.com`, 1)의 인증서, 기본 루트 객체 `index.html`, 가격 등급은 북미·유럽·아시아(PriceClass_200). 태그를 붙인다.
4. 만든 뒤 S3 버킷 정책에 OAC 정책을 붙여 넣는다. 배포 ID는 6장에 적는다.

**5) Route 53 레코드**
1. `nc2030.com` 호스팅 영역 → 레코드 생성 → 이름 `lab`, 유형 A, 별칭, 대상은 4)의 배포.
2. AAAA도 같은 방식으로 만든다.

**6) 확인**
- `https://lab.nc2030.com`: 화면 CI로 파일을 올리기 전에는 403 또는 404가 정상이다.
- `/api/health`: 5단계 전에는 502 또는 504가 정상이다.
- 상용 `calc.nc2030.com`이 그대로 열리는지 확인한다.

**7) 화면 CI (`.github/workflows/app-bird-3-frontend.yml`)**
1. CI 역할 `app-bird-3-ci` → 권한 → 권한 추가 → 인라인 정책 생성 → JSON에 `services/app-bird-3/manual/iam/ci-role-frontend-policy.json` 그대로 붙여넣기(계정 ID 없음) → 이름 `app-bird-3-ci-frontend`. 기존 `app-bird-3-ci-ecr`은 건드리지 않는다. 권한: 프런트 버킷 목록 보기, 파일 올리기만. 지우기와 CloudFront 권한은 없다.
2. 기본 자동: `main`에서 화면 코드·설정(app-bird-2 frontend, wasm, config, app-bird-3 frontend·config)이 바뀌면 배포. 끄기: 저장소 변수 `LAB_FRONTEND_AUTO=false`. 수동 실행: Actions → app-bird-3-frontend → Run workflow.
3. 올리는 방식: `assets/`(1년 캐시) 먼저, 화면 HTML·`config.json`·`robots.txt`는 `no-cache`로 나중. 그래서 CloudFront 무효화가 필요 없다. 지난 `assets/`는 지우지 않는다(열린 화면 보호, 크기가 작음).
4. 확인(워크플로가 함): 화면 HTML, `noindex`, `config.json`, `robots.txt`의 `Disallow: /`.

**비용**: 사용하지 않을 때는 거의 0이다. S3에 몇 MB가 저장되고, CloudFront는 요청 수에 따라 과금되며, Route 53 호스팅 영역은 상용과 함께 쓴다(추가 비용 없음).

## 4-3. 4단계 미리 준비한 것 (매니페스트)
- `services/app-bird-3/cluster/` (README 참고). 클러스터가 생기면 CloudShell에서(명령은 모두 저장소 맨 위 `~/claude01`에서):
  0. CloudShell 도구(처음 한 번, 홈 폴더 `~/bin`에 남음. 2026-12-04 설치함):
     - helm: `mkdir -p ~/bin && curl -fsSL https://get.helm.sh/helm-v3.19.0-linux-amd64.tar.gz | tar -xz -C /tmp && mv /tmp/linux-amd64/helm ~/bin/`
     - gh(비공개 저장소 받기용): `curl -fsSL https://github.com/cli/cli/releases/download/v2.83.0/gh_2.83.0_linux_amd64.tar.gz | tar -xz -C /tmp && mv /tmp/gh_2.83.0_linux_amd64/bin/gh ~/bin/`
     - GitHub 로그인: `~/bin/gh auth login --hostname github.com --git-protocol https --web` → 8자리 코드를 PC 브라우저 `github.com/login/device`에 입력 → Authorize(`ncroud` 허용) → `~/bin/gh auth setup-git`. 다 쓰면 `~/bin/gh auth logout`.
  1. 저장소 받기
     - 처음: `cd ~ && git clone --depth 1 https://github.com/ncroud/claude01 && cd claude01`
     - 다음부터(얕은 복사본이라 `git pull`은 실패한다. 이 복사본은 고치지 않으므로 원격 main으로 맞춘다): `cd ~/claude01 && git fetch -q --depth 1 origin main && git checkout -q -B main FETCH_HEAD`
     - 작업 브랜치를 시험할 때: `git fetch -q --depth 1 origin <브랜치> && git checkout -q FETCH_HEAD`
  1-1. 켜기 전 점검: `bash services/app-bird-3/ops/check/check-keep.sh pre` → `결과: 모두 통과(pre)`(2026-12-04 통과)
  2. (건너뜀) 서버 검사 `--dry-run=server`는 네임스페이스를 만들지 않아 처음엔 `namespaces "app-bird-3" not found`로 실패한다(2026-12-04). 문법은 매니페스트 CI가 이미 검사한다.
  3. 적용: `bash services/app-bird-3/manual/tmp/tmp-apply.sh lab [이미지 태그]` → 롤아웃 완료와 파드 `Running`·`Ready` 확인
  4. 파드 안 확인: `kubectl -n app-bird-3 port-forward deploy/api 8080:8080` 후 다른 창에서 `curl -s localhost:8080/api/health`
- arm64 실행 확인(2026-12-03, 클러스터 없이): 파드 실행 파일을 arm64로 빌드해 QEMU로 lab 설정과 함께 실행. 헬스, 동기 계산(π(10^10)=455052511), 비동기 작업(π(10^11)=4118054813), 종료 신호 정리 모두 정상. 이미지 자체(distroless)는 클러스터에서 처음 확인한다(이 환경의 이미지 빌드는 프록시 때문에 실패).
- 파드 역할(Pod Identity)은 3단계에서 만든다: 역할 `app-bird-3-lab`, 테이블 `app-bird-3-data`만 읽기·쓰기, 네임스페이스 `app-bird-3`·서비스 계정 `api`에 연결.

## 4-4. 3단계 콘솔 절차 (EKS 클러스터, 노드 그룹, 파드 권한)
사용자 `lab`, 서울. 비용은 클러스터를 만드는 순간부터(약 $0.27/시간). 같은 날 4단계까지 하고 지운다.

**A. IAM 역할 5개 (한 번 만들고 남겨 둠, 무료)**
| 역할 | 신뢰(누가 씀) | 권한 |
|---|---|---|
| `app-bird-3-eks-cluster` | AWS 서비스 → EKS → 사용 사례 "EKS - Cluster" | `AmazonEKSClusterPolicy`(자동 선택) |
| `app-bird-3-eks-node` | AWS 서비스 → EC2 | `AmazonEKSWorkerNodePolicy`, `AmazonEKS_CNI_Policy`, `AmazonEC2ContainerRegistryPullOnly` |
| `app-bird-3-lab` | 사용자 지정 신뢰 정책 `services/app-bird-3/aws/iam/pod-lab-trust.json` | 인라인 `app-bird-3-lab-table` = `pod-lab-policy.json`(테이블 `app-bird-3-data`만) |
| `app-bird-3-lbc` | 같은 신뢰 정책(`pod-lab-trust.json`, Pod Identity 공용) | 인라인 `app-bird-3-lbc` = `pod-lbc-policy.json`(LB Controller 공식 정책 v3.7.1) |
| `app-bird-3-external-dns` | 같은 신뢰 정책 | 인라인 `app-bird-3-external-dns` = `pod-external-dns-policy.json`(호스트 영역 `nc2030.com` 하나만) |

**B. 클러스터 `app-bird-3` (약 10~15분 대기)**
1. EKS → 클러스터 생성 → **사용자 지정 구성**(빠른 구성·**EKS Auto Mode는 끈다**: 노드를 AWS가 따로 관리하고 추가 요금).
2. 이름 `app-bird-3`, 클러스터 역할 `app-bird-3-eks-cluster`, 버전은 기본(최신 표준).
3. **업그레이드 정책: 표준**(연장 지원은 시간당 요금이 6배).
4. 인증 모드 **EKS API**, **클러스터 관리자 액세스 허용**(만든 사용자 `lab`이 관리자 접근 항목을 자동으로 받음).
5. 네트워킹: VPC `app-bird-3`, 서브넷 2개(2c·2d), 보안 그룹은 비움(클러스터 보안 그룹 자동), 엔드포인트 액세스 **퍼블릭**.
6. 관찰성: 제어부 로깅 모두 끔(CloudWatch 요금).
7. 애드온: **vpc-cni, kube-proxy, coredns, Amazon EKS Pod Identity Agent**만. 나머지(노드 모니터링, metrics-server 등)는 해제.
   - vpc-cni → 선택적 구성 설정 → 구성 값에 `{"env":{"ENABLE_PREFIX_DELEGATION":"true"}}` (노드당 파드 29 → 110, lab-D021)
8. 태그 `Service=app-bird-3` → 생성. 상태가 **활성**이 될 때까지 기다린다.

**C. 노드 그룹 `app-bird-3-system` (약 5분)**
1. 클러스터 → 컴퓨팅 → 노드 그룹 추가. 이름 `app-bird-3-system`, 노드 역할 `app-bird-3-eks-node`.
2. **시작 템플릿 사용** 켬 → `app-bird-3-node`, 버전 **2(기본)**(lab-Q22: EC2·볼륨에 `Service`·`Env` 태그. 2026-12-04 만들어 둠. 버전 2 = IMDSv2 필수·홉 제한 1: 파드가 노드 역할 키를 못 가져가게. 파드 권한은 Pod Identity, LB Controller는 리전·VPC를 설정으로 받아 IMDS 불필요).
3. AMI 유형 **Amazon Linux 2023 (ARM64) Standard**, 용량 **온디맨드**, 인스턴스 **c7g.large**. 디스크는 템플릿을 쓰면 여기서 못 정한다(AMI 기본 20GiB).
4. 크기: 원하는 1, 최소 1, 최대 3(lab-D023, 관측 7단계에서 2로). 업데이트 최대 사용 불가 1.
5. 서브넷 2개(2c·2d). 원격 액세스는 템플릿을 쓰면 항목이 없다(키 페어를 템플릿에 넣지 않았으므로 꺼진 상태). 태그 `Service=app-bird-3` → 생성. 노드 1개가 **Ready**.
6. 확인: EC2 → 인스턴스에서 노드에 `Service=app-bird-3` 태그가 있는지 본다.

**D. Pod Identity 연결**
- 클러스터 → 액세스 → Pod Identity 연결 생성(3개):
  | 역할 | 네임스페이스 | 서비스 계정 |
  |---|---|---|
  | `app-bird-3-lab` | `app-bird-3` | `api` |
  | `app-bird-3-lbc` | `kube-system` | `aws-load-balancer-controller` |
  | `app-bird-3-external-dns` | `external-dns` | `external-dns` |
- (네임스페이스는 아직 없어도 된다.)

**E. 접속 확인 (CloudShell)**
1. `aws eks update-kubeconfig --name app-bird-3 --region ap-northeast-2`
2. `kubectl get nodes -o wide` → 1개 Ready, arm64(노드 합류 직후 1~2분은 `No resources found`)
3. `kubectl get pods -n kube-system` → aws-node, kube-proxy, coredns, eks-pod-identity-agent Running
4. 이어서 4단계(4-3장).

**F. 지우기 (테스트 끝)**
1. **입구부터**(lab-D022 규칙 5): `kubectl delete ingress -A --all` → 1~2분 뒤 EC2 → 로드 밸런서에 `app-bird-3` ALB가 **없는지** 확인. ArgoCD가 있으면 먼저 `kubectl -n argocd delete applicationset apps`(앱 자원과 Ingress가 같이 지워짐).
1-1. `kubectl delete namespace app-bird-3`(4단계를 했으면).
2. 노드 그룹 삭제 → 끝날 때까지 기다림(약 5분).
3. 클러스터 삭제(약 5분). Pod Identity 연결과 접근 항목은 같이 지워진다.
4. 확인: `bash services/app-bird-3/ops/check/check-keep.sh post` → `결과: 모두 통과(post)`(2026-12-04 첫 실측 통과). **배포 키를 지우기 전에** 돌린다(키도 점검 항목).
- 2026-12-04 실측 순서(CloudShell): `kubectl -n argocd delete applicationset apps` → ALB 0개 대기(약 1~2분) → DNS 레코드 사라짐 확인 → `aws eks delete-nodegroup … && aws eks wait nodegroup-deleted …` → `aws eks delete-cluster … && aws eks wait cluster-deleted …` → `check-keep.sh post`.
5. **배포 키 지우기**(lab-D020, 키가 살아 있는 시간을 줄임): GitHub `claude01` → Settings → Deploy keys → `argocd-app-bird-3` 삭제, Systems Manager → Parameter Store → `/app-bird-3/argocd/deploy-key` 삭제. 다시 만드는 날 4-5장 B를 다시 한다(5분). lab을 완전히 끝내면 조직 `ncroud`의 배포 키 허용도 다시 끈다(lab-D019).

## 4-5. 6단계 준비 (ArgoCD, 클러스터 없이 미리)
파일: `services/app-bird-3/cluster/argocd/`(README 참고). 클러스터가 생긴 날 `bash install.sh` 한 번.

**A. 사용자 `lab`에 SSM 저장 권한 추가 (루트, 한 번)**
- IAM → 정책 `lab-operators-policy` → 편집 → `services/app-bird-3/manual/iam/lab-operators-policy.json` 전체로 바꿈. 추가된 것: `OwnSsmParameters`(서울 `/app-bird-3/*` 파라미터만 만들기·지우기).

**B. 읽기 전용 배포 키 (사용자 `lab`, CloudShell, 한 번)**
- 먼저(조직 Owner, 한 번): GitHub 조직 `ncroud` → Settings → Member privileges → Deploy keys 허용(lab-D019). 꺼져 있으면 Deploy keys 화면에 "Disabled by ncroud"가 보인다.
1. 키 만들기: `ssh-keygen -t ed25519 -N "" -C argocd-app-bird-3 -f ~/argocd-key`
2. 공개 키 보기: `cat ~/argocd-key.pub` → GitHub `claude01` → Settings → Deploy keys → Add deploy key, 제목 `argocd-app-bird-3`, 붙여넣기, **Allow write access는 체크하지 않음**.
3. 개인 키를 SSM에: `aws ssm put-parameter --region ap-northeast-2 --name /app-bird-3/argocd/deploy-key --type SecureString --value file://$HOME/argocd-key --tags Key=Service,Value=app-bird-3`
4. 로컬 키 지우기: `rm ~/argocd-key ~/argocd-key.pub`
- 키 값은 대화·문서·저장소에 붙여 넣지 않는다. 키는 **클러스터를 쓰는 기간에만** 둔다: 클러스터를 지우는 날 GitHub·SSM에서 같이 지우고(4-4장 F-5), 다시 만드는 날 새로 만든다(lab-D020).
- SSM 읽기는 사용자 `lab`도 `/app-bird-3/*`와 AWS 공개 값(`/aws/service/*`)만 된다(`lab-operators-policy.json` `ReadSsmParameters`, 루트가 적용).

**C. 클러스터가 생긴 날**
1. `git clone`(4-3장)한 저장소에서 `bash services/app-bird-3/cluster/argocd/install.sh`
2. 앱마다 `Synced/Healthy`와 파드 `Running` 확인(`kubectl -n argocd get applicationsets,applications`).
3. 자동 배포 확인(prd V5): 이미지 CI 수동 실행 → main 태그 커밋 → 약 2분 뒤 새 파드.
4. 상태 보기(CloudShell): `kubectl -n argocd get applications`, `kubectl -n argocd describe application lab`. 화면은 사용자 PC에서 port-forward(lab-D017, PC 자격 증명은 lab-Q30).
5. **화면 보기(사용자 Mac, 2026-12-06 확인)**: 한 번 `brew install kubectl` → `aws login`(사용자 `lab`) → `aws eks update-kubeconfig --region ap-northeast-2 --name app-bird-3` → 비밀번호 `kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo` → `kubectl -n argocd port-forward svc/argocd-server 8080:80`(창 켜 둠) → **Chrome**에서 `http://localhost:8080`, `admin`. Safari는 로그인이 안 된다(troubleshooting 16). 화면에서 DELETE 금지, 바꾸려면 저장소를 고친다(selfHeal).

## 4-6. 5단계 준비: ALB 직접 접속 차단 (lab-D027, 클러스터 없이 미리)
파일: `services/app-bird-3/cluster/platform/aws-load-balancer-controller/values.yaml`(접두사 목록), `cluster/argocd/appset-apps.yaml`(비밀 헤더 조건).

**A. CloudFront 접두사 목록 ID 확인 (사용자 `lab`, CloudShell, 한 번)**
```
aws ec2 describe-managed-prefix-lists --region ap-northeast-2 --filters Name=prefix-list-name,Values=com.amazonaws.global.cloudfront.origin-facing --query 'PrefixLists[].[PrefixListId,MaxEntries]' --output text
```
- 결과 ID가 `values.yaml`의 `prefixListsIDs`(`pl-22a6434b`)와 같은지 알려 준다. 다르면 Claude가 고친다.
- 보안 그룹 규칙 한도: 이 목록은 규칙 약 55개 몫을 쓴다(기본 한도 60, 포트 443 하나라 충분).

**B. 비밀 헤더 값 만들기 (사용자 `lab`, 한 번)** — 2026-12-10부터 `up.sh` check 단계가 없을 때 자동으로 만듦(아래는 손으로 할 때)
1. CloudShell: `openssl rand -hex 24` → 48자 값(화면에만, 어디에도 붙여 넣지 않음)
2. Systems Manager → Parameter Store → 파라미터 생성: 이름 `/app-bird-3/origin-verify`, 표준, **SecureString**, 값 = 위 값, 태그 `Service=app-bird-3`.

**C. CloudFront가 헤더를 붙이게 (사용자, 콘솔, 한 번)**
- CloudFront → `app-bird-3-lab` → 원본 → `origin-lab.nc2030.com` 편집 → 사용자 정의 헤더 추가: 이름 `X-Origin-Verify`, 값 = B의 값 → 저장(배포 약 5분).
- 클러스터가 없을 때 넣어 둬도 영향 없다(원본 ALB가 없으면 `/api`는 어차피 실패).

**D. 5단계 뒤 확인**
1. CloudFront로: `curl -s https://lab.nc2030.com/api/health` → 정상
2. ALB 직접: `curl -sk --max-time 5 https://<ALB DNS 이름>/api/health` → **시간 초과**(보안 그룹이 막음)
3. 값 바꾸기(유출 의심 시): SSM 값 변경 → CloudFront 헤더 변경 → `bash install.sh` 다시 실행(ApplicationSet 갱신). 바꾸는 몇 분 동안 `/api`가 404일 수 있다.

## 4-7. 문제가 생기면
- `docs/services/app-bird-3/infra/troubleshooting.md`(실제로 겪은 문제: 증상·원인·확인·해결).

## 5. 확인 필요
- `docs/services/app-bird-3/open-items.md` B장.

## 6. 실제 값 기록 (계정 ID·비밀값 제외)
| 항목 | 값 |
|---|---|
| 프런트 S3 버킷 | `<FRONTEND_BUCKET>` (서울) |
| lab CloudFront 배포 이름 | `app-bird-3-lab` (종량제, WAF 없음, Origin Shield 없음) |
| lab CloudFront 배포 ID | 화면에서 옮겨 적지 않고 도메인으로 찾는다(글자 O와 숫자 0 혼동으로 한 번 틀림): `aws cloudfront list-distributions --query "DistributionList.Items[?Aliases.Items[0]=='lab.nc2030.com'].Id" --output text` |
| lab 인증서 | us-east-1, `lab.nc2030.com`, ISSUED, 배포에 연결됨(2026-12-03 확인) |
| lab CloudFront 도메인 | `<CF_DOMAIN>.cloudfront.net` |
| VPC | 이름 `app-bird-3`, `10.0.0.0/16`, NAT 없음, DNS 호스트 이름 켬(2026-12-03) |
| 서브넷 | `app-bird-3-public-ap-northeast-2c`, `…-2d`(퍼블릭, 공인 IP 자동 할당, 태그 `kubernetes.io/role/elb=1`, `karpenter.sh/discovery=app-bird-3`). c7g.large는 2a~2d 모두 가능 |
| VPC 엔드포인트 | S3·DynamoDB 게이트웨이(무료) |
| 서울 인증서 | `origin-lab.nc2030.com`(5단계 ALB용) |
| DynamoDB | `app-bird-3-data`(pk/sk, TTL `expiresAt`, 온디맨드, 삭제 방지) |
