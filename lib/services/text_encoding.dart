import 'dart:convert';

import 'cp932_table.dart';

/// 外から受け取ったテキストファイルを文字列にする。UTF-8（BOM の有無は問わない）として正しく
/// 読めればそれを使い、読めなければ Windows の Shift_JIS（CP932）として読む。
/// 日本語を含む Shift_JIS のファイルが、たまたま正しい UTF-8 にもなることはまずない。
String decodeTextFile(List<int> bytes) {
  final body = bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF
      ? bytes.sublist(3)
      : bytes;
  try {
    return utf8.decode(body);
  } on FormatException {
    return decodeCp932(body);
  }
}

/// Windows の Shift_JIS（CP932）を文字列にする。読めないバイトは U+FFFD にする。
String decodeCp932(List<int> bytes) {
  final out = StringBuffer();
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    if (b < 0x80) {
      out.writeCharCode(b);
    } else if (b >= 0xA1 && b <= 0xDF) {
      out.writeCharCode(0xFF61 + b - 0xA1); // 半角カタカナ
    } else if (_leadIndex(b) case final lead? when i + 1 < bytes.length && _isTrail(bytes[i + 1])) {
      out.write(cp932DoubleByteTable[lead * 189 + bytes[i + 1] - 0x40]);
      i++;
    } else {
      out.writeCharCode(0xFFFD);
    }
  }
  return out.toString();
}

int? _leadIndex(int b) => switch (b) {
      >= 0x81 && <= 0x9F => b - 0x81,
      >= 0xE0 && <= 0xFC => b - 0xE0 + 31,
      _ => null,
    };

bool _isTrail(int b) => b >= 0x40 && b <= 0xFC;
