"""lib/services/cp932_table.dart を作る。

Windows の Shift_JIS（CP932。NEC 特殊文字・IBM 拡張文字を含む）の2バイト文字の対応表を、
Python 標準の cp932 コーデックから書き出す。ブクログなど、Windows 向けに Shift_JIS で
書き出された CSV を読むために使う。

使い方（リポジトリのルートで）: python tool/cp932/generate.py
"""

import pathlib

LEADS = list(range(0x81, 0xA0)) + list(range(0xE0, 0xFD))
TRAILS = range(0x40, 0xFD)
REPLACEMENT = '�'


def char_of(lead, trail):
    if trail == 0x7F:
        return REPLACEMENT
    try:
        c = bytes([lead, trail]).decode('cp932')
    except UnicodeDecodeError:
        return REPLACEMENT
    return c if len(c) == 1 else REPLACEMENT


def dart_escape(c):
    code = ord(c)
    if c == '\\':
        return '\\\\'
    if c in "'$":
        return '\\' + c
    # 置換文字・私用領域・制御文字は、見えないか紛らわしいため \u で書く
    if code < 0x20 or code == 0xFFFD or 0xE000 <= code <= 0xF8FF:
        return '\\u%04X' % code
    return c


def main():
    root = pathlib.Path(__file__).resolve().parents[2]
    lines = [
        '// tool/cp932/generate.py で生成したファイル。手で編集しない。',
        '',
        '/// CP932 の2バイト文字の表。先頭バイトの番号（0x81〜0x9F、0xE0〜0xFC の順で 0 から）× 189 +',
        '/// （2バイト目 - 0x40）の位置に、その文字が入っている。割り当てのない位置は U+FFFD。',
        'const cp932DoubleByteTable =',
    ]
    for i, lead in enumerate(LEADS):
        row = ''.join(dart_escape(char_of(lead, t)) for t in TRAILS)
        end = ';' if i == len(LEADS) - 1 else ''
        lines.append(f"    '{row}'{end} // 0x{lead:02X}")
    out = root / 'lib' / 'services' / 'cp932_table.dart'
    out.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    print('wrote', out)


if __name__ == '__main__':
    main()
