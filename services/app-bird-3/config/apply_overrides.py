#!/usr/bin/env python3
"""lab 설정 덮어쓰기: app-bird-2 설정 도구가 만든 settings.json(과 config.json)에 lab-overrides.yaml 값을 쓴다.

    apply_overrides.py <overrides.yaml> <settings.json> [config.json]

- 경로는 settings.json의 values 기준(예: service.origin). 없는 경로, 원래와 형식이 다른 값이면 멈춘다(오타 방지).
- config.json(브라우저용 일부)에 같은 경로가 있으면 같이 바꾼다.
- 표준 라이브러리만 쓴다(CI에 별도 설치 없음). YAML은 'key: value' 한 줄 형식만 받는다.
"""
import json
import pathlib
import sys


def parse(path: pathlib.Path) -> dict:
    out = {}
    for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if ":" not in line:
            sys.exit(f"{path}:{n}: 'key: value' 형식이 아님: {raw}")
        key, val = line.split(":", 1)
        key, val = key.strip(), val.strip()
        if val.startswith('"'):
            val = json.loads(val[: val.index('"', 1) + 1])  # "문자열"  # 주석
        else:
            val = val.split(" #", 1)[0].strip()
            try:
                val = json.loads(val)  # 숫자, true/false
            except json.JSONDecodeError:
                pass  # 따옴표 없는 문자열(주소 등)
        if key in out:
            sys.exit(f"{path}:{n}: 같은 키가 두 번: {key}")
        out[key] = val
    return out


def kind(v):
    return "number" if isinstance(v, (int, float)) and not isinstance(v, bool) else type(v).__name__


def set_path(root: dict, key: str, val, required: bool) -> bool:
    *parents, last = key.split(".")
    cur = root
    for p in parents:
        if not isinstance(cur, dict) or p not in cur:
            if required:
                sys.exit(f"없는 설정 경로: {key}")
            return False
        cur = cur[p]
    if not isinstance(cur, dict) or last not in cur:
        if required:
            sys.exit(f"없는 설정 경로: {key}")
        return False
    if kind(cur[last]) != kind(val):
        sys.exit(f"{key}: 원래 형식 {kind(cur[last])}, 덮어쓸 값 {kind(val)} ({val!r})")
    cur[last] = val
    return True


def main() -> None:
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    ov = parse(pathlib.Path(sys.argv[1]))
    sp = pathlib.Path(sys.argv[2])
    s = json.loads(sp.read_text(encoding="utf-8"))
    for k, v in ov.items():
        set_path(s["values"], k, v, required=True)
    sp.write_text(json.dumps(s, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    hit = []
    if len(sys.argv) == 4:
        cp = pathlib.Path(sys.argv[3])
        c = json.loads(cp.read_text(encoding="utf-8"))
        hit = [k for k, v in ov.items() if set_path(c, k, v, required=False)]
        cp.write_text(json.dumps(c, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"lab 설정 덮어쓰기: {len(ov)}개 ({', '.join(ov)})" + (f", 브라우저 설정에도 {len(hit)}개" if len(sys.argv) == 4 else ""))


if __name__ == "__main__":
    main()
