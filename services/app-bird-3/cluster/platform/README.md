# 플랫폼 부품 (ApplicationSet `platform`)

부품마다 폴더 하나: `component.yaml`(name, namespace, chart, repoURL, version) + `values.yaml`.
폴더를 추가하면 ArgoCD가 Application `platform-<부품>`을 만들고, 지우면 지운다.
| 부품 | 차트(고정) | 네임스페이스 | 하는 일 | 파드 역할 |
|---|---|---|---|---|
| `aws-load-balancer-controller` | eks-charts 3.7.1 | kube-system | Ingress → ALB(그룹 `app-bird-3` 하나를 모든 앱이 공유) | `app-bird-3-lbc` |
| `external-dns` | external-dns 1.24.0 | external-dns | Ingress host → Route 53 레코드(sync, TXT 소유 `app-bird-3`, 범위 `origin-lab.nc2030.com`) | `app-bird-3-external-dns` |
| `kube-prometheus-stack` | prometheus-community 94.5.0 | monitoring | Prometheus(메트릭, emptyDir 2일)·Grafana·kube-state-metrics·node-exporter. 알림 끔. 화면은 port-forward `svc/kube-prometheus-stack-grafana` | 없음(AWS 권한 불필요) |
| `loki` | grafana 7.7.0 | monitoring | 로그 저장·조회. SingleBinary 1개(관리 노드), 저장은 S3 `app-bird-3-loki-…`(base), 보관 7일(수명 주기 14일). 캐시·gateway·canary 끔 | `app-bird-3-loki`(cluster 스택 LokiIdentity) |
| `alloy` | grafana 1.16.0 | monitoring | 모든 네임스페이스 파드 로그(쿠버네티스 API로 읽음) + 쿠버네티스 이벤트 → Loki. Deployment 1개(관리 노드) | 없음 |

나중: 메트릭 S3 보관(Thanos), Tempo(`infra/infrastructure.md` 6장).
값에 AWS ID를 적지 않는다: LB Controller는 VPC를 이름 태그(`Name=app-bird-3`)로 찾는다.
