import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/data/night_list.dart';
import 'package:stock_bar/shifts.dart';

void main() {
  group('NightList · progreso de montaje', () {
    NightList list({
      Set<int> mounted = const {},
      Set<int> mountable = const {},
    }) =>
        NightList(
          id: 1,
          date: '2026-12-07',
          floor: Floor.plantaBaja,
          listNo: 1,
          mounted: mounted,
          mountable: mountable,
        );

    test('cuenta solo los marcados que siguen en la lista', () {
      final night = list(mounted: {1, 2, 99}, mountable: {1, 2, 3});

      expect(night.mountedCount, 2);
      expect(night.mountTotal, 3);
      expect(night.mountComplete, isFalse);
      expect(night.mountProgress, closeTo(2 / 3, 0.0001));
    });

    test('se completa cuando están todos los productos del montaje', () {
      final night = list(mounted: {1, 2, 3}, mountable: {1, 2, 3});

      expect(night.mountComplete, isTrue);
      expect(night.mountProgress, 1);
    });

    test('una lista sin productos de montaje no cuenta como completa', () {
      final night = list(mounted: {1}, mountable: {});

      expect(night.mountTotal, 0);
      expect(night.mountComplete, isFalse);
      expect(night.mountProgress, 0);
    });
  });
}
