import 'package:colophon/services/bulk_tags.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('一括タグ編集の計算', () {
    test('付けるタグはまだ付いていない書籍の末尾に足し、外すタグは付いている書籍から外す', () {
      final result = applyTagEdits(
        {
          1: ['SF', '名作'],
          2: ['歴史'],
          3: [],
        },
        {'名作': TagEdit.add, 'SF': TagEdit.remove},
      );
      expect(result, {
        1: ['名作'],
        2: ['歴史', '名作'],
        3: ['名作'],
      });
    });

    test('変わらない書籍は結果に含めない', () {
      final result = applyTagEdits(
        {
          1: ['SF'],
          2: ['歴史'],
        },
        {'SF': TagEdit.add},
      );
      expect(result, {
        2: ['歴史', 'SF'],
      });
    });

    test('「元のまま」のタグは何も変えない', () {
      final result = applyTagEdits(
        {
          1: ['SF'],
          2: <String>[],
        },
        {'SF': TagEdit.keep, '歴史': TagEdit.keep},
      );
      expect(result, isEmpty);
    });

    test('大文字小文字・全角半角だけが違うタグは同じタグとみなし、重ねて付けない・まとめて外す', () {
      final before = {
        1: ['ＳＦ'],
        2: ['sf', '歴史'],
      };
      expect(applyTagEdits(before, {'SF': TagEdit.add}), isEmpty, reason: 'どちらにも付いている');
      expect(applyTagEdits(before, {'SF': TagEdit.remove}), {
        1: <String>[],
        2: ['歴史'],
      });
    });
  });

  test('タグの組が同じかどうかは、並び順と表記ゆれを問わない', () {
    expect(sameTags(['SF', '歴史'], ['歴史', 'ｓｆ']), isTrue);
    expect(sameTags(['SF'], ['SF', '歴史']), isFalse);
    expect(sameTags([], []), isTrue);
  });
}
