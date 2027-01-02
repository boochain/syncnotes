import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/widgets/back_scope.dart';

void main() {
  test('the first back press is a warning; the second within the window exits', () {
    var now = DateTime(2026, 12, 3, 23, 0, 0);
    final c = BackExitController(clock: () => now);
    expect(c.shouldExit(), isFalse);
    now = now.add(const Duration(seconds: 1));
    expect(c.shouldExit(), isTrue);
  });

  test('a late second press is treated as a new warning', () {
    var now = DateTime(2026, 12, 3, 23, 0, 0);
    final c = BackExitController(clock: () => now);
    expect(c.shouldExit(), isFalse);
    now = now.add(const Duration(seconds: 3));
    expect(c.shouldExit(), isFalse);
    now = now.add(const Duration(milliseconds: 500));
    expect(c.shouldExit(), isTrue);
  });
}
