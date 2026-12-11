import '../models/book.dart';

/// 今日の一節の日付。テストで差し替えられるようにする。
LocalDate Function() dailyPassageToday = LocalDate.today;

/// [candidates] から [date] の一節を選ぶ。候補がなければ null。
///
/// 候補を日付から決まる順に並べ、1日に1件ずつ進める。一巡するまで同じ候補は出さず、
/// 一巡するたびに並べ直す。[skip] は「ほかの一節」を押した回数で、同じ順のまま先へ進める。
/// 並べ方は日付だけで決まるため、同じ候補（同じ順）を持つパソコンどうしでは同じ日に同じ一節になる。
T? pickDailyPassage<T>(List<T> candidates, LocalDate date, {int skip = 0}) {
  final n = candidates.length;
  if (n == 0) return null;
  final day = DateTime.utc(date.year, date.month, date.day).difference(DateTime.utc(2000)).inDays;
  final position = day % n;
  final round = (day - position) ~/ n;
  final order = List.generate(n, (i) => i);
  final random = _Mulberry32(round);
  for (var i = n - 1; i > 0; i--) {
    final j = random.nextInt(i + 1);
    final swap = order[i];
    order[i] = order[j];
    order[j] = swap;
  }
  return candidates[order[(position + skip) % n]];
}

/// 小さな擬似乱数（Mulberry32）。
// dart:math の Random は、同じ種でも SDK の版で並びが変わらない保証がないため、
// パソコン間・版の間で同じ一節にそろえる目的には使わない
class _Mulberry32 {
  _Mulberry32(int seed) : _state = seed & _mask;

  static const _mask = 0xFFFFFFFF;
  int _state;

  int nextInt(int max) => _next() % max;

  int _next() {
    _state = (_state + 0x6D2B79F5) & _mask;
    var t = _state;
    t = _mul(t ^ (t >>> 15), t | 1);
    t = (t ^ (t + _mul(t ^ (t >>> 7), t | 61))) & _mask;
    return (t ^ (t >>> 14)) & _mask;
  }

  static int _mul(int a, int b) => (a * b) & _mask;
}
