#!/usr/bin/env python3
"""Sparkle에 든 한국어를 Config/Sparkle.ko.strings로 바꾼다. 서명하기 전에 부른다.

  sparkle_ko.py <Sparkle.framework>

빠진 문장이나 자리표시(%@)가 다른 문장이 하나라도 있으면 바꾸지 않고 멈춘다. Sparkle을 올린 뒤 영어가 섞여 나가는 것을 막는다.
"""
import json, re, shutil, subprocess, sys
from pathlib import Path

if len(sys.argv) != 2: sys.exit(__doc__)
resources, ours = Path(sys.argv[1]) / 'Versions/B/Resources', Path(__file__).resolve().parent.parent / 'Config/Sparkle.ko.strings'
read = lambda path: json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', path]))
base, korean = read(resources / 'Base.lproj/Sparkle.strings'), read(ours)


def places(text):
    """몇 번째 자리에 어떤 값을 쓰는지. "%@ %@"는 "%1$@ %2$@"와 같다"""
    found = re.findall(r'%(?:(\d+)\$)?([-+0-9.]*[a-zA-Z@]+)', text)
    return {(int(number) if number else order, kind[-1]) for order, (number, kind) in enumerate(found, 1)}


wrong = [f'빠짐: {key}' for key in base if key not in korean] + [f'Sparkle에 없음: {key}' for key in korean if key not in base]
wrong += [f'자리표시가 다름: {key}' for key in base if key in korean and places(key) != places(korean[key])]
if wrong: sys.exit('\n'.join(wrong))
shutil.copy(ours, resources / 'ko.lproj/Sparkle.strings')
print(f'Sparkle의 한국어 {len(korean)}문장을 넣었습니다')
