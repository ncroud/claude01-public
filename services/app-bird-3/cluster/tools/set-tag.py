#!/usr/bin/env python3
"""앱 하나의 base/kustomization.yaml 이미지 태그를 바꾼다(이미지 CI가 부름, lab-D016 방식 A, 다중 앱 lab-D021).

사용: set-tag.py <앱> <새 태그(커밋 7자리)>   (저장소 안에서, 전체 기록이 있는 checkout)
- 대상: cluster/apps/<앱>/base/kustomization.yaml 의 이미지 app-bird-3/<앱>. 다른 앱은 건드리지 않음.
- 이미 같은 태그면 아무것도 안 함.
- 지금 태그가 새 태그보다 나중 커밋이면 바꾸지 않음(늦게 끝난 옛 실행이 새 배포를 덮어쓰지 않게).
결과를 표준 출력 마지막 줄에 changed / same / older 로 알린다.
"""
from __future__ import annotations

import pathlib
import re
import subprocess
import sys

APPS = pathlib.Path(__file__).resolve().parent.parent / "apps"


def git(*a: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *a], capture_output=True, text=True)


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit("사용: set-tag.py <앱> <새 태그>")
    app, new = sys.argv[1], sys.argv[2]
    if not re.fullmatch(r"[a-z0-9-]+", app):
        sys.exit(f"앱 이름 형식이 아님: {app}")
    if not re.fullmatch(r"[0-9a-f]{7}", new):
        sys.exit(f"태그 형식이 아님: {new}")
    KUST = APPS / app / "base" / "kustomization.yaml"
    if not KUST.exists():
        sys.exit(f"앱 {app}이 없음({KUST})")
    PAT = re.compile(r'(- name: app-bird-3/' + re.escape(app) + r'\n\s+newTag: ")([0-9a-f]{7,40})(")')
    text = KUST.read_text(encoding="utf-8")
    m = PAT.search(text)
    if not m:
        sys.exit(f"{KUST}에서 app-bird-3/{app} 태그를 못 찾음")
    cur = m.group(2)
    if cur == new:
        print(f"태그가 이미 {new}"); print("same"); return
    # 지금 태그 커밋이 새 커밋의 후손이면(= 더 새로움) 바꾸지 않는다
    if git("cat-file", "-e", f"{cur}^{{commit}}").returncode == 0 and \
            git("merge-base", "--is-ancestor", new, cur).returncode == 0:
        print(f"지금 태그 {cur}가 {new}보다 새 커밋이라 그대로 둠"); print("older"); return
    KUST.write_text(PAT.sub(lambda x: x.group(1) + new + x.group(3), text, count=1), encoding="utf-8")
    print(f"태그 {cur} → {new}"); print("changed")


if __name__ == "__main__":
    main()
