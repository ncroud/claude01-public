#!/usr/bin/env bash
# 4단계: 앱을 클러스터에 올린다(kubectl 접속 후, CloudShell 등). 6단계부터는 ArgoCD가 대신한다.
#   사용: bash tmp-apply.sh [이미지 태그]   태그를 비우면 base/kustomization.yaml의 태그(CI가 커밋한 값)
#   ArgoCD(6단계) 뒤에는 비상용. 평소에는 ArgoCD가 Git대로 반영한다(lab-D016).
# 레지스트리 주소는 지금 계정에서 계산한다(계정 ID를 저장소에 적지 않음).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tag=${1:-$(grep -A1 'name: app-bird-3/calc' "$here/../apps/calc/base/kustomization.yaml" | sed -n 's/.*newTag: "\(.*\)"/\1/p')}
[[ $tag =~ ^[0-9a-f]{7}$ ]] || { echo "중단: 태그 형식이 아님($tag)" >&2; exit 1; }
ctx=$(kubectl config current-context); case "$ctx" in *app-bird-3*) ;; *) echo "중단: 현재 클러스터가 app-bird-3이 아님($ctx)" >&2; exit 1;; esac
reg="$(aws sts get-caller-identity --query Account --output text).dkr.ecr.ap-northeast-2.amazonaws.com"
aws ecr describe-images --region ap-northeast-2 --repository-name app-bird-3/calc --image-ids imageTag="$tag" >/dev/null \
  || { echo "중단: ECR에 태그 $tag 이미지가 없음" >&2; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp -r "$here/../apps/calc/base/." "$work/"
python3 - "$work/kustomization.yaml" "$reg/app-bird-3/calc" "$tag" <<'PY'
import re, sys
p, name, tag = sys.argv[1:]
s = open(p).read()
s, n = re.subn(r'(- name: app-bird-3/calc\n)(\s+)newTag: "[0-9a-f]+"', lambda m: f'{m.group(1)}{m.group(2)}newName: {name}\n{m.group(2)}newTag: "{tag}"', s)
assert n == 1, "kustomization.yaml에서 이미지 항목을 못 찾음"
open(p, "w").write(s)
PY
echo "적용: app-bird-3/calc:$tag"
kubectl apply -k "$work"
kubectl -n lab-calc rollout status deploy/api --timeout=180s
kubectl -n lab-calc get pods -o wide
