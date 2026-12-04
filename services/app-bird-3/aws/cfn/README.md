# app-bird-3 CloudFormation 템플릿

손으로 만든 자원(runbook 4-2·4-4, 2026-12-03~04 실측)을 그대로 옮긴 템플릿. 배치는 infra 10-2(lab-D022)·10-6·10-8.

| 파일 | 스택 이름 | 리전 | 내용 | 수명 |
|---|---|---|---|---|
| `base.yaml` | `app-bird-3-base` | 서울 | VPC·IGW·서브넷 2개·S3/DynamoDB 엔드포인트, 역할 4개(eks-cluster·eks-node·lbc·external-dns), 실행 템플릿 `app-bird-3-node`(IMDSv2·홉 1) | 유지(모두 Retain) |
| `app-lab-data.yaml` | `app-bird-3-app-lab-data` | 서울 | DynamoDB `app-bird-3-data`(삭제 방지, TTL), ECR `app-bird-3/lab`(태그 변경 불가, 30개) | 보존(Retain) |
| `app-lab-edge.yaml` | `app-bird-3-app-lab-edge` | us-east-1 | CloudFront 인증서 `lab.nc2030.com` | 유지 |
| `app-lab.yaml` | `app-bird-3-app-lab` | 서울 | 파드 역할 `app-bird-3-lab`, 원본 인증서 `origin-lab`, S3 화면, CloudFront(정책·SPA 함수·비밀 헤더), Route 53 `lab` A/AAAA | 유지 |
| `cluster.yaml` | `app-bird-3-cluster` | 서울 | EKS, 애드온 4개(vpc-cni 프리픽스 위임), 노드그룹, Pod Identity 3개, 접근 항목(`lab`, 배포 역할) | **켰다 껐다** |

## 설계 메모
- **역할은 base에 둔다**(10-6 표에서는 cluster였음): 무료이고 `check-keep.sh`가 "남아야 할 것"으로 확인하므로 켜고 끌 때마다 만들 이유가 없다. cluster 스택은 비용이 나는 것만 가진다.
- **비밀 값은 템플릿에 없다**: `app-lab.yaml`의 `OriginVerify`(NoEcho)는 배포 스크립트가 SSM `/app-bird-3/origin-verify`에서 읽어 넘긴다(10-6 b안). 배포 키·관리자 해시는 SSM에 둔다(손).
- **계정 ID 없음**: `${AWS::AccountId}`, `Export/ImportValue`로 연결한다.
- **접근 항목**: `BootstrapClusterCreatorAdminPermissions: false` + 사용자 `lab`·배포 역할을 명시(10-9 1번). CloudShell과 GitHub Actions 어느 쪽이 만들어도 같은 결과.
- **CoreDNS는 노드그룹 뒤**: 노드가 없으면 DEGRADED로 멈춘다.
- **정책은 `../iam/*.json`과 같아야 한다**: `python3 services/app-bird-3/cluster/tools/check-cfn.py`.
- **origin-lab 레코드는 템플릿에 없다**: ALB가 생길 때 external-dns가 만든다.

## 검사
```bash
python3 services/app-bird-3/cluster/tools/check-cfn.py            # 정책 일치
cfn-lint --regions ap-northeast-2 -- services/app-bird-3/aws/cfn/{base,cluster,app-lab,app-lab-data}.yaml
cfn-lint --regions us-east-1 -- services/app-bird-3/aws/cfn/app-lab-edge.yaml
```
2026-12-04: cfn-lint 1.61.0 경고·오류 0(가용 영역 고정 W3010은 의도, 무시 표시), 정책 일치 6/6.

## 배포 순서 (아직 실행하지 않음)
**지금 계정에는 같은 이름의 자원이 손으로 만들어져 있다.** 그대로 `deploy`하면 이름 충돌로 실패한다. 처음 한 번은 둘 중 하나(lab-Q07, 결정 필요):
- **가져오기(import)**: 기존 자원을 스택으로 편입(`create-change-set --change-set-type IMPORT`). 데이터·인증서·CloudFront처럼 다시 만들기 아까운 것에 맞다. 유형마다 가져오기 지원 여부를 확인해야 한다(예: `AWS::EC2::Route`·`VPCGatewayAttachment`는 지원 안 될 수 있음).
- **새로 만들기**: 무료이고 다시 만들어도 되는 base(VPC·역할·실행 템플릿)는 손으로 만든 것을 지우고 스택으로 새로 만든다. 서브넷 CIDR은 매개변수.

그 다음부터의 순서:
1. `app-bird-3-base` → 2. `app-bird-3-app-lab-data` → 3. `app-bird-3-app-lab-edge`(us-east-1) → 4. `app-bird-3-app-lab`(3의 인증서 ARN, SSM 비밀 값을 매개변수로)
5. 켜기: `app-bird-3-cluster`(`KubernetesVersion` 지정) → `aws eks update-kubeconfig` → `install.sh`
6. 끄기: `kubectl -n argocd delete applicationset apps` → ALB 0개 → `app-bird-3-cluster` 삭제 → `check-keep.sh post`

1~6을 묶은 `up.sh`/`down.sh`는 다음 작업(lab-D029).
