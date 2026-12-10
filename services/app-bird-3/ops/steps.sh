# up.sh·down.sh 공용: 단계 실행기와 공용 함수(직접 실행하지 않음).
# 옵션: --only a,b  --skip a,b  --from a  --to a  --pause  --dry-run  --list   (down.sh만: --level cluster|app|data|all, --purge a,b|all / up.sh만: --orphan stop|import)
set -euo pipefail
export PATH="$HOME/bin:$PATH"
OPS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cfg() { python3 "$OPS/config.py" "$@"; }   # 값: services/app-bird-3/settings.yaml(공통) + cluster/apps/<앱>/app.yaml(앱)
_env=$(cfg env) || { echo "중단: 값 파일 오류(python3 services/app-bird-3/ops/config.py check)" >&2; exit 2; }
eval "$_env"; export AWS_REGION AWS_DEFAULT_REGION; unset _env
ROOT="$(cd "$OPS/../../.." && pwd)"          # 저장소 맨 위
SVC="$ROOT/services/app-bird-3"
CFN="$SVC/aws/cfn"

only=""; skip=""; from=""; to=""; pause=0; dry=0; list=0; level=cluster; purge=""; orphan=stop
parse_opts() {
  while (($#)); do case $1 in
    --only) only=",$2,"; shift 2;; --skip) skip=",$2,"; shift 2;;
    --from) from=$2; shift 2;; --to) to=$2; shift 2;;
    --pause) pause=1; shift;; --dry-run) dry=1; shift;; --list) list=1; shift;;
    --level) level=$2; shift 2; [[ $level =~ ^(cluster|app|data|all)$ ]] || { echo "--level은 cluster|app|data|all" >&2; exit 2; };;
    --purge) purge=",$2,"; shift 2;;
    --orphan) orphan=$2; shift 2; [[ $orphan =~ ^(stop|import)$ ]] || { echo "--orphan은 stop|import" >&2; exit 2; };;
    -h|--help) sed -n '2,/^set /p' "$0" | sed '$d'; exit 0;;
    *) echo "모르는 옵션: $1 (--help)" >&2; exit 2;;
  esac; done
}

# run_steps "이름|설명" ... : 각 이름에 대해 함수 step_<이름>을 순서대로 실행
# 걸린 시간(사용자 2026-12-10): 단계마다 끝나면 표시, 끝날 때(멈춰도) 단계별·합계 표를 보여 준다
TIMES=(); CUR=""; CUR_T0=0; RUN_T0=$SECONDS
mmss() { printf '%dm%02ds' $(($1 / 60)) $(($1 % 60)); }
time_summary() {
  ((${#TIMES[@]})) || [[ -n $CUR ]] || return 0
  echo; echo "━━ 걸린 시간"
  local t; for t in "${TIMES[@]}"; do printf '   %-10s %s\n' "${t% *}" "$(mmss "${t#* }")"; done
  [[ -n $CUR ]] && printf '   %-10s %s (여기서 멈춤)\n' "$CUR" "$(mmss $((SECONDS - CUR_T0)))"
  printf '   합계       %s\n' "$(mmss $((SECONDS - RUN_T0)))"
}
trap time_summary EXIT
run_steps() {
  local names=() e n d started=0 hit_from=0
  for e in "$@"; do names+=("${e%%|*}"); done
  for n in ${only//,/ } ${skip//,/ } $from $to; do
    [[ " ${names[*]} " == *" $n "* ]] || { echo "중단: 없는 단계 '$n'(단계: ${names[*]})" >&2; exit 2; }
  done
  [[ -z $from ]] && hit_from=1
  for e in "$@"; do
    n=${e%%|*}; d=${e#*|}
    [[ $n == "$from" ]] && hit_from=1
    local run=$hit_from
    [[ -n $only && $only != *",$n,"* ]] && run=0
    [[ $skip == *",$n,"* ]] && run=0
    if ((list)); then printf '  %-10s %s %s\n' "$n" "$d" "$( ((run)) && echo || echo '(건너뜀)')"
    elif ((run)); then
      echo; echo "━━ [$n] $(date -u +%T) UTC $d"
      if ((pause)); then read -r -p "   실행할까요? [Enter=실행 / s=건너뜀 / q=그만] " a </dev/tty
        case $a in s) echo "   건너뜀(손으로 했다면 다음 단계가 이어서 동작)"; [[ $n == "$to" ]] && break; continue;; q) echo "그만"; exit 0;; esac; fi
      if ((dry)); then echo "   (dry-run: 실행 안 함)"; else
        CUR=$n; CUR_T0=$SECONDS; "step_$n"; CUR=""
        local el=$((SECONDS - CUR_T0)); echo "   ⏱ $n $(mmss $el)"; TIMES+=("$n $el"); fi
    else echo "━━ [$n] 건너뜀"; fi
    [[ $n == "$to" ]] && break
  done
  return 0
}

# CloudFormation 배포(멱등: 바뀐 게 없으면 그대로). $1 스택 $2 템플릿 $3 리전, 나머지는 매개변수 KEY=VAL
deploy() {
  local stack=$1 tpl=$2 region=$3; shift 3
  local args=(--region "$region" --stack-name "$stack" --template-file "$CFN/$tpl" --no-fail-on-empty-changeset --tags "${TAGS[@]}")
  ((${#@})) && args+=(--parameter-overrides "$@")
  case $tpl in base.yaml|app.yaml) args+=(--capabilities CAPABILITY_NAMED_IAM);; cluster.yaml) args+=(--capabilities CAPABILITY_AUTO_EXPAND);; esac
  aws cloudformation deploy "${args[@]}" >/dev/null
  echo "   ✅ $stack($(aws cloudformation describe-stacks --region "$region" --stack-name "$stack" --query 'Stacks[0].StackStatus' --output text))"
}
out() { aws cloudformation describe-stacks --region "${3:-$AWS_REGION}" --stack-name "$1" --query "Stacks[0].Outputs[?OutputKey=='$2'].OutputValue" --output text; }
stack_exists() { aws cloudformation describe-stacks --region "${2:-$AWS_REGION}" --stack-name "$1" >/dev/null 2>&1; }
cluster_exists() { aws eks describe-cluster --name $NAME >/dev/null 2>&1; }
alb_count() { aws elbv2 describe-load-balancers --query "length(LoadBalancers[?starts_with(LoadBalancerName,'k8s-appbird3')])" --output text; }
die() { echo "중단: $*" >&2; exit 1; }
