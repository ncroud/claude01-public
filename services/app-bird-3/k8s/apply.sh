#!/usr/bin/env bash
# 4단계: 앱을 클러스터에 올린다(kubectl 접속 후, CloudShell 등). 6단계부터는 ArgoCD가 대신한다.
#   사용: bash apply.sh <이미지 태그(커밋 7자리)>      예: bash apply.sh b3b5e2e
# 레지스트리 주소는 지금 계정에서 계산한다(계정 ID를 저장소에 적지 않음).
set -euo pipefail
tag=${1:?이미지 태그(커밋 7자리)를 주세요}
here="$(cd "$(dirname "$0")" && pwd)"
ctx=$(kubectl config current-context); case "$ctx" in *app-bird-3*) ;; *) echo "중단: 현재 클러스터가 app-bird-3이 아님($ctx)" >&2; exit 1;; esac
reg="$(aws sts get-caller-identity --query Account --output text).dkr.ecr.ap-northeast-2.amazonaws.com"
aws ecr describe-images --region ap-northeast-2 --repository-name app-bird-3/api --image-ids imageTag="$tag" >/dev/null \
  || { echo "중단: ECR에 태그 $tag 이미지가 없음" >&2; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp -r "$here/base/." "$work/"
cat >> "$work/kustomization.yaml" <<K
images:
  - name: app-bird-3/api
    newName: $reg/app-bird-3/api
    newTag: "$tag"
K
kubectl apply -k "$work"
kubectl -n app-bird-3 rollout status deploy/api --timeout=180s
kubectl -n app-bird-3 get pods -o wide
