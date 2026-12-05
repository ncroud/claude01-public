#!/usr/bin/env bash
# 4단계(임시): 앱 하나를 클러스터에 직접 올린다(kubectl 접속 후, CloudShell 등). 6단계부터는 ArgoCD가 대신한다.
#   사용: bash tmp-apply.sh <앱> [이미지 태그]   태그를 비우면 cluster/apps/<앱>/base/kustomization.yaml의 태그(CI가 커밋한 값)
#   base만 적용한다(Ingress는 5단계 LB Controller 뒤, ArgoCD가 앱 폴더 전체로 적용).
# 레지스트리 주소는 지금 계정에서 계산한다(계정 ID를 저장소에 적지 않음).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app=${1:?사용: bash tmp-apply.sh <앱> [태그]}
dir="$here/../../cluster/apps/$app"
[ -f "$dir/app.yaml" ] || { echo "중단: 앱 $app 없음($dir/app.yaml)" >&2; exit 1; }
ns=$(sed -n 's/^namespace: *\([^ #]*\).*/\1/p' "$dir/app.yaml")
tag=${2:-$(grep -A1 "name: app-bird-3/$app\$" "$dir/base/kustomization.yaml" | sed -n 's/.*newTag: "\(.*\)"/\1/p')}
[[ $tag =~ ^[0-9a-f]{7}$ ]] || { echo "중단: 태그 형식이 아님($tag)" >&2; exit 1; }
ctx=$(kubectl config current-context); case "$ctx" in *app-bird-3*) ;; *) echo "중단: 현재 클러스터가 app-bird-3이 아님($ctx)" >&2; exit 1;; esac
reg="$(aws sts get-caller-identity --query Account --output text).dkr.ecr.ap-northeast-2.amazonaws.com"
aws ecr describe-images --region ap-northeast-2 --repository-name "app-bird-3/$app" --image-ids imageTag="$tag" >/dev/null \
  || { echo "중단: ECR app-bird-3/$app에 태그 $tag 이미지가 없음" >&2; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp -r "$dir/base/." "$work/"
python3 - "$work/kustomization.yaml" "app-bird-3/$app" "$reg/app-bird-3/$app" "$tag" <<'PY'
import re, sys
p, img, name, tag = sys.argv[1:]
s = open(p).read()
s, n = re.subn(r'(- name: ' + re.escape(img) + r'\n)(\s+)newTag: "[0-9a-f]+"', lambda m: f'{m.group(1)}{m.group(2)}newName: {name}\n{m.group(2)}newTag: "{tag}"', s)
assert n == 1, "kustomization.yaml에서 이미지 항목을 못 찾음"
open(p, "w").write(s)
PY
echo "적용: $app → 네임스페이스 $ns, 이미지 app-bird-3/$app:$tag"
kubectl apply -k "$work"
for d in $(kubectl -n "$ns" get deploy -o name); do kubectl -n "$ns" rollout status "$d" --timeout=180s; done
kubectl -n "$ns" get pods -o wide
