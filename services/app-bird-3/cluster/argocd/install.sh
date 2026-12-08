#!/usr/bin/env bash
# 6단계: ArgoCD 설치와 앱 연결(클러스터 접속 후 CloudShell에서). 여러 번 실행해도 같은 결과.
#   사용: bash install.sh
# 준비(한 번): GitHub 저장소 읽기 전용 배포 키(deploy key)의 개인 키를 SSM SecureString
#   /app-bird-3/argocd/deploy-key 에 저장(runbook). 키 값은 대화·문서·저장소에 적지 않는다.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
CHART_VERSION=10.20.4
REPO=git@github.com:ncroud/claude01.git
PARAM=/app-bird-3/argocd/deploy-key
export AWS_REGION=ap-northeast-2

for c in kubectl helm aws; do command -v $c >/dev/null || { echo "중단: $c 없음(CloudShell에 helm이 없으면: curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash)" >&2; exit 1; }; done
ctx=$(kubectl config current-context); case "$ctx" in *app-bird-3*) ;; *) echo "중단: 현재 클러스터가 app-bird-3이 아님($ctx)" >&2; exit 1;; esac

# 클러스터를 막 만든 직후에는 접근 항목(관리자 권한)이 아직 퍼지지 않아 forbidden이 날 수 있다(troubleshooting 17, 2026-12-06).
echo "▶ 클러스터 관리자 권한 확인(최대 3분)"
for i in $(seq 1 18); do
  [[ $(kubectl auth can-i '*' '*' --all-namespaces 2>/dev/null) == yes ]] && { echo "  ✅ 관리자 권한"; break; }
  ((i == 18)) && { echo "중단: 3분이 지나도 관리자 권한 없음 → cluster 스택의 접근 항목(OperatorAccess)·지금 AWS 사용자 확인(aws sts get-caller-identity)" >&2; exit 1; }
  echo "  권한 반영 기다림($((i * 10))초)"; sleep 10
done

echo "▶ ArgoCD $CHART_VERSION 설치(이미 있으면 갱신)"
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo >/dev/null
helm upgrade --install argocd argo/argo-cd --version "$CHART_VERSION" \
  -n argocd --create-namespace -f "$here/values.yaml" --wait --timeout 10m

echo "▶ 저장소 읽기 자격 증명(SSM → Secret)"
key=$(aws ssm get-parameter --name "$PARAM" --with-decryption --query Parameter.Value --output text) \
  || { echo "중단: SSM $PARAM 없음(runbook 6단계 준비)" >&2; exit 1; }
kubectl -n argocd create secret generic repo-claude01 \
  --from-literal=type=git --from-literal=url="$REPO" --from-file=sshPrivateKey=<(printf '%s\n' "$key") \
  --dry-run=client -o yaml | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubectl apply -f -
unset key

echo "▶ OCI 차트 저장소 등록(공개, 자격 증명 없음): Karpenter(public.ecr.aws/karpenter)"
kubectl -n argocd create secret generic repo-karpenter-oci \
  --from-literal=type=helm --from-literal=name=karpenter --from-literal=url=public.ecr.aws/karpenter --from-literal=enableOCI=true \
  --dry-run=client -o yaml | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubectl apply -f -

echo "▶ Grafana 관리자 비밀번호(없을 때만 무작위로 만듦, 깃·SSM에 값 없음)"
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
if kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1; then echo "  이미 있음"
else
  kubectl -n monitoring create secret generic grafana-admin \
    --from-literal=admin-user=admin --from-literal=admin-password="$(openssl rand -hex 16)"
fi

echo "▶ 프로젝트와 ApplicationSet(레지스트리 주소는 지금 계정에서 계산)"
reg="$(aws sts get-caller-identity --query Account --output text).dkr.ecr.$AWS_REGION.amazonaws.com"
kubectl apply -f "$here/projects.yaml"
# 앱별 비밀 헤더(lab-D027): 화면 있는 앱마다 SSM 값을 읽어 "앱" "값" 쌍으로(ops/config.py secrets)
pairs=""
while read -r app param; do
  [[ -n $app ]] || continue
  v=$(aws ssm get-parameter --name "$param" --with-decryption --query Parameter.Value --output text) \
    || { echo "중단: [$app] SSM $param 없음(manual/README 비밀 값)" >&2; exit 1; }
  [[ $v =~ ^[A-Za-z0-9]{32,}$ ]] || { echo "중단: [$app] $param 값 형식(영문·숫자 32자 이상)" >&2; exit 1; }
  pairs+=" \"$app\" \"$v\""
done < <(python3 "$here/../../ops/config.py" secrets)
sed -e "s|__REGISTRY__|$reg|" -e "s|__ORIGIN_SECRETS__|${pairs# }|" "$here/appset-apps.yaml" | kubectl apply -f -
unset pairs v
kubectl apply -f "$here/appset-platform.yaml"

# LB Controller 웹훅 인증서 맞추기(troubleshooting 15): 차트가 렌더마다 자체 CA를 새로 만들어,
#   ArgoCD가 재시도하면 비밀(aws-load-balancer-tls)과 웹훅 caBundle이 서로 다른 회차가 될 수 있다.
#   그러면 ALB가 안 생긴다("certificate signed by unknown authority"). 비밀의 ca.crt로 맞추고 컨트롤러를 다시 시작한다.
echo "▶ LB Controller 웹훅 인증서 확인(최대 5분 대기)"
for i in $(seq 1 30); do
  kubectl -n kube-system get secret aws-load-balancer-tls >/dev/null 2>&1 \
    && kubectl get validatingwebhookconfiguration -o name 2>/dev/null | grep -q aws-load-balancer && break
  sleep 10
done
CA=$(kubectl -n kube-system get secret aws-load-balancer-tls -o jsonpath='{.data.ca\.crt}' 2>/dev/null || true)
if [[ -z $CA ]]; then
  echo "  ⚠️ 비밀 aws-load-balancer-tls 없음: 건너뜀(troubleshooting 15를 손으로)"
else
  fixed=0
  for n in $(kubectl get validatingwebhookconfiguration,mutatingwebhookconfiguration -o name | grep aws-load-balancer); do
    if kubectl get "$n" -o json | jq -e --arg ca "$CA" '[.webhooks[].clientConfig.caBundle] | all(. == $ca)' >/dev/null; then
      echo "  ✅ $n 일치"
    else
      kubectl get "$n" -o json | jq --arg ca "$CA" '.webhooks[].clientConfig.caBundle=$ca' | kubectl replace -f - >/dev/null
      echo "  🔧 $n caBundle을 비밀 값으로 맞춤"; fixed=1
    fi
  done
  if [[ $fixed = 1 ]]; then
    kubectl -n kube-system rollout restart deploy/aws-load-balancer-controller
    kubectl -n kube-system rollout status deploy/aws-load-balancer-controller --timeout=180s
  fi
fi
unset CA

echo "▶ 동기화 확인(앱마다 최대 5분): cluster/apps/*/app.yaml"
for f in "$here"/../apps/*/app.yaml; do
  app=$(sed -n 's/^name: *\([^ #]*\).*/\1/p' "$f"); ns=$(sed -n 's/^namespace: *\([^ #]*\).*/\1/p' "$f")
  for i in $(seq 1 30); do
    s=$(kubectl -n argocd get application "$app" -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null || true)
    echo "  $app: $s"; [ "$s" = "Synced/Healthy" ] && break; sleep 10
  done
  kubectl -n "$ns" get pods -o wide
done
echo "상태(CloudShell): kubectl -n argocd get applicationsets,applications"
echo "화면(사용자 PC, lab-D017): kubectl -n argocd port-forward svc/argocd-server 8080:80 → http://localhost:8080"
echo "  로그인 admin / 비밀번호: kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d"
echo "Grafana(사용자 PC): kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80 → http://localhost:3000"
echo "  로그인 admin / 비밀번호: kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d"
