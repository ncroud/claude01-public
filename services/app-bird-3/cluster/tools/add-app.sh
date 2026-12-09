#!/usr/bin/env bash
# 앱 하나 추가(lab-D024). Git 쪽 뼈대를 만들고, AWS 쪽 할 일을 순서대로 보여 준다. AWS·클러스터는 바꾸지 않는다.
#   사용: bash add-app.sh <앱> [--namespace <ns>] [--host <원본 호스트>] [--port <컨테이너 포트>]
#     앱 이름: 소문자·숫자·하이픈. 네임스페이스 기본 lab-<앱>(lab-D021). host를 주면 Ingress(공유 ALB)도 만든다.
#   만든 뒤: 이미지·포트·자원을 앱에 맞게 고치고 → 매니페스트 검사 → 커밋·push(작업 브랜치) → 아래 AWS 순서.
#   IaC(lab-D022) 뒤에는 AWS 단계를 스택 생성으로 바꾼다.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; cl="$(cd "$here/.." && pwd)"; repo="$(cd "$cl/../../.." && pwd)"
app=${1:?사용: bash add-app.sh <앱> [--namespace ns] [--host 호스트] [--port 포트]}; shift
ns="lab-$app"; host=""; port=8080
while [ $# -gt 0 ]; do case "$1" in
  --namespace) ns=$2; shift 2;; --host) host=$2; shift 2;; --port) port=$2; shift 2;;
  *) echo "모르는 옵션: $1" >&2; exit 1;; esac; done
[[ $app =~ ^[a-z][a-z0-9-]{1,20}$ ]] || { echo "중단: 앱 이름 형식(소문자로 시작, 소문자·숫자·하이픈 2~21자)" >&2; exit 1; }
[[ $ns =~ ^[a-z][a-z0-9-]{1,40}$ ]] || { echo "중단: 네임스페이스 형식" >&2; exit 1; }
d="$cl/apps/$app"
[ -e "$d" ] && { echo "중단: 이미 있음($d)" >&2; exit 1; }
grep -rqs "^namespace: *$ns\b" "$cl"/apps/*/app.yaml && { echo "중단: 네임스페이스 $ns를 다른 앱이 씀" >&2; exit 1; }

mkdir -p "$d/base"
cat > "$d/app.yaml" <<Y
# 앱 등록 정보(ApplicationSet apps가 읽음). 이 파일이 있어야 배포된다.
name: $app
namespace: $ns
allowFrom: []   # 이 앱 파드에 들어올 수 있는 다른 앱(NetworkPolicy). 비우면 같은 앱과 ALB만
ingressServices: [$( [ -n "$host" ] && echo "$app" )]   # Ingress가 가리키는 Service(비밀 헤더 조건, lab-D027)
# AWS 쪽(ops/up.sh가 읽음, 값 검사: python3 services/app-bird-3/ops/config.py check). 필요한 줄만 남긴다.
aws:
  serviceAccount: $app            # Pod Identity: 역할 app-bird-3-$app ↔ $ns/$app (cluster 스택이 연결)
  # table: app-bird-3-$app        # data 스택이 테이블을 만들고 역할에 이 테이블 권한(없으면 ECR만)
  # admin: true                   # 켜기 때 관리자 자동 등록(table 필요, SSM /app-bird-3/$app/admin)
  # web:                          # 화면·CloudFront가 있을 때(도메인 규칙 lab-Q31)
  #   domain: $app.nc2030.com
  #   originDomain: ${host:-origin-$app.nc2030.com}
  #   frontendBucket: app-bird-3-$app-frontend-<임의 접미사>
  #   hostedZoneId: Z...          # 생략하면 settings.yaml appDefaults(nc2030.com). 다른 도메인만 적는다
  # ecrKeepImages: 30             # 생략하면 settings.yaml appDefaults
Y
cat > "$d/base/01-namespace.yaml" <<Y
apiVersion: v1
kind: Namespace
metadata:
  name: $ns
Y
cat > "$d/base/02-serviceaccount.yaml" <<Y
# AWS 권한이 필요하면 Pod Identity 연결: 역할 app-bird-3-$app ↔ $ns/$app
apiVersion: v1
kind: ServiceAccount
metadata:
  name: $app
  namespace: $ns
automountServiceAccountToken: false
Y
cat > "$d/base/03-deployment.yaml" <<Y
# 뼈대: 이미지·포트·자원·점검을 앱에 맞게 고친다. 자원 requests는 실제 사용량에 맞춘다(lab-D023).
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $app
  namespace: $ns
spec:
  replicas: 1
  selector: { matchLabels: { app: $app } }
  template:
    metadata:
      labels: { app: $app }
    spec:
      serviceAccountName: $app
      automountServiceAccountToken: false
      nodeSelector: { kubernetes.io/arch: arm64, app-bird-3/pool: app }   # 앱 노드에만
      affinity:   # 가능하면 노드그룹 노드 먼저, 자리가 없을 때만 Karpenter 노드(lab-D033)
        nodeAffinity:
          preferredDuringSchedulingIgnoredDuringExecution:
            - { weight: 100, preference: { matchExpressions: [{ key: eks.amazonaws.com/nodegroup, operator: In, values: [app-bird-3-system] }] } }
      securityContext: { runAsNonRoot: true, seccompProfile: { type: RuntimeDefault } }
      containers:
        - name: $app
          image: app-bird-3/$app
          ports: [{ name: http, containerPort: $port }]
          resources:
            requests: { cpu: 100m, memory: 128Mi }
            limits: { cpu: "1", memory: 128Mi }
          readinessProbe: { tcpSocket: { port: http }, periodSeconds: 5 }
          securityContext: { allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: { drop: [ALL] } }
Y
cat > "$d/base/04-service.yaml" <<Y
apiVersion: v1
kind: Service
metadata:
  name: $app
  namespace: $ns
spec:
  selector: { app: $app }
  ports: [{ name: http, port: 80, targetPort: http }]
Y
cat > "$d/base/kustomization.yaml" <<Y
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - 01-namespace.yaml
  - 02-serviceaccount.yaml
  - 03-deployment.yaml
  - 04-service.yaml
  - 05-networkpolicy.yaml
# 이미지 태그: 이미지 CI가 커밋한다(set-tag.py $app <태그>). 0000000은 아직 이미지가 없다는 뜻.
images:
  - name: app-bird-3/$app
    newTag: "0000000"
Y
res="  - base"
if [ -n "$host" ]; then
  mkdir -p "$d/ingress"
  cat > "$d/ingress/06-ingress.yaml" <<Y
# 공유 ALB(그룹 app-bird-3)에 이 앱의 host 규칙을 더한다. 인증서는 host로 자동 검색(앱 도메인 인증서 필요, lab-D025).
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: $app
  namespace: $ns
  annotations:
    alb.ingress.kubernetes.io/group.name: app-bird-3
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTPS":443}]'
    alb.ingress.kubernetes.io/ssl-policy: ELBSecurityPolicy-TLS13-1-2-2021-06
    alb.ingress.kubernetes.io/tags: Service=app-bird-3,App=$app,Env=lab
    alb.ingress.kubernetes.io/healthcheck-path: /health          # 앱의 상태 확인 경로로 고친다(lab은 /api/health)
    alb.ingress.kubernetes.io/target-group-attributes: deregistration_delay.timeout_seconds=70
    external-dns.alpha.kubernetes.io/hostname: $host              # Route 53 레코드(external-dns가 만듦, 이름은 origin-으로 시작)
    # ALB 전체 설정(idle_timeout 70초 등)은 그룹의 첫 Ingress(lab)가 정한다. 여기서 다르게 쓰면 충돌하니 넣지 않는다.
spec:
  ingressClassName: alb
  rules:
    - host: $host
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service: { name: $app, port: { name: http } }
Y
  res="$res
  - ingress/06-ingress.yaml"
fi
cat > "$d/kustomization.yaml" <<Y
# 앱 $app 전체(ApplicationSet apps가 이 폴더를 배포)
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
$res
Y

# 네임스페이스가 기본 규칙(lab-*) 밖이면 AppProject apps 허용 목록에 추가
case "$ns" in lab-*) ;; *)
  python3 - "$cl/argocd/projects.yaml" "$ns" <<'PY'
import sys
p, ns = sys.argv[1:]
s = open(p).read()
anchor = "  clusterResourceWhitelist:"
add = f"    - server: https://kubernetes.default.svc\n      namespace: {ns}\n"
i = s.index(anchor)  # 첫 번째 = apps 프로젝트
s = s[:i] + add + s[i:]
open(p, "w").write(s)
PY
  echo "AppProject apps 허용 목록에 $ns 추가";;
esac

cd "$repo"
python3 services/app-bird-3/ops/config.py gen   # README 구성 칸, base/05-networkpolicy.yaml 생성
python3 services/app-bird-3/cluster/tools/ci/check-manifests.py common
echo
echo "만든 폴더: services/app-bird-3/cluster/apps/$app/"
cat <<T
다음 순서(lab-D024):
  1. 뼈대 고치기: 이미지(빌드 정의는 build/), 포트, 자원, 점검. 필요하면 base에 설정·서비스 추가.
  2. AWS: app.yaml aws 블록 주석 풀기 → python3 services/app-bird-3/ops/config.py check
     → (화면 있으면) SSM 비밀 헤더 만들기(manual/README.md) → APP=$app bash services/app-bird-3/ops/up.sh --only data,edge,app
     → 클러스터가 켜져 있으면 up.sh --only cluster(Pod Identity), --only argocd(비밀 헤더 반영)
  3. 이미지 CI(set-tag.py $app <태그>)로 첫 이미지 → 태그 0000000이 실제 태그로 바뀜
  4. 작업 브랜치 push → 매니페스트 검사 초록불 → main 병합(허락) → ArgoCD가 Application $app 생성
T
