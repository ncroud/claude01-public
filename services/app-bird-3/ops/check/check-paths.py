#!/usr/bin/env python3
"""파일 경로 참조 검사: 스크립트·문서가 가리키는 파일이 실제로 있는지.

파일 이름을 바꾸고 부르는 쪽을 안 고친 실수(troubleshooting 15 옆, 2026-12-05 appset-settings.yaml)를 CI에서 막는다.
검사 대상(services/app-bird-3, docs/services/app-bird-3, .github/workflows/app-bird-3-*):
  1. 셸의 "$here/..." → 스크립트 폴더 기준
  2. 전체 경로 services/app-bird-3/... · docs/services/app-bird-3/... → 저장소 기준
  3. README의 `파일이름.확장자`(경로 없이) → 저장소 어딘가에 그 이름의 파일이 있어야 함
와일드카드(*, ?, <, {, $)가 든 경로는 건너뛴다. 사용: python3 check-paths.py (저장소 어디서나)
"""
import pathlib, re, subprocess, sys

root = pathlib.Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip())
SKIP = re.compile(r"[*?<>{}$]")
EXT = r"(?:sh|py|ya?ml|json|md|toml|txt)"
full_re = re.compile(r"((?:docs/)?services/app-bird-3/[A-Za-z0-9_./\-<>{}*$]+)")
here_re = re.compile(r"\$here/([A-Za-z0-9_./\-]+)")
bare_re = re.compile(r"`([A-Za-z0-9_\-]+\." + EXT + r")`")

def files():
    for base in ["services/app-bird-3", "docs/services/app-bird-3"]:
        for p in (root / base).rglob("*"):
            if p.is_file() and p.suffix in {".sh", ".py", ".yaml", ".yml", ".md"} and "node_modules" not in p.parts and "target" not in p.parts:
                yield p
    yield from (root / ".github/workflows").glob("app-bird-3-*.yml")

names = {pathlib.PurePath(x).name for x in subprocess.check_output(["git", "ls-files"], cwd=root, text=True).split()}
bad = []
for f in files():
    text = f.read_text(errors="ignore")
    rel = f.relative_to(root)
    for n, line in enumerate(text.splitlines(), 1):
        for m in full_re.finditer(line):
            p = m.group(1).rstrip(".,:;)`'\"")
            if SKIP.search(p) or "://" in line[max(0, m.start() - 8):m.start()]:
                continue
            if not (root / p).exists():
                bad.append(f"{rel}:{n}: {p}")
        if f.suffix == ".sh":
            for m in here_re.finditer(line):
                p = m.group(1).rstrip(".,:;)`'\"")
                if not SKIP.search(p) and not (f.parent / p).exists():
                    bad.append(f"{rel}:{n}: $here/{p}")
        if f.name == "README.md":
            for m in bare_re.finditer(line):
                if m.group(1) not in names:
                    bad.append(f"{rel}:{n}: `{m.group(1)}`(저장소에 이 이름의 파일 없음)")

if bad:
    print("없는 파일을 가리키는 곳(이름을 바꿨다면 부르는 쪽도 고친다):")
    print("\n".join("  " + b for b in bad))
    sys.exit(1)
print("경로 참조: 모두 있음")
