# ECR `app-bird-3/calc`

- 저장소: 서울(ap-northeast-2), 태그 변경 불가(immutable), 태그 `Service=app-bird-3`, `Env=lab`, `ManagedBy=manual`. 손으로 만듦(1단계), 나중에 `lab-base` 템플릿으로 옮긴다.
- 수명 주기: `lifecycle-policy.json` — 이미지가 30개를 넘으면 올라간 시각이 오래된 것부터 만료(보통 24시간 안). 되돌리기는 최근 30개 커밋까지.

## 콘솔 적용 (사용자 `lab`)
ECR → `app-bird-3/calc` → 수명 주기 정책 → 규칙 생성: 우선순위 1, 이미지 상태 **모두**, 조건 **이미지 수가 다음보다 많음** 30, 작업 **만료** → 저장. 저장 전에 미리보기(Test rules)로 지워질 이미지를 확인한다.

## CLI 적용(같은 결과)
```bash
aws ecr put-lifecycle-policy --region ap-northeast-2 --repository-name app-bird-3/calc \
  --lifecycle-policy-text file://services/app-bird-3/aws/ecr/lifecycle-policy.json
```
