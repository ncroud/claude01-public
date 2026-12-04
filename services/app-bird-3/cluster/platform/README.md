# 플랫폼 부품 (ApplicationSet `platform`)

부품마다 폴더 하나: `component.yaml`(name, namespace, chart, repoURL, version) + `values.yaml`.
폴더를 추가하면 ArgoCD가 Application `platform-<부품>`을 만들고, 지우면 지운다.
5단계에서 `aws-load-balancer-controller`, `external-dns`를 추가한다(lab-D021).
