import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/editor/spans.dart';

void main() {
  test('transformMarks shifts after an insert and shrinks a deletion', () {
    final marks = [
      InlineSpanMark(start: 0, end: 4, marks: {'bold'}),
      InlineSpanMark(start: 5, end: 9, marks: {'italic'}),
    ];
    final afterInsert = transformMarks(marks, offset: 4, deleted: 0, inserted: 3);
    expect(afterInsert[0].end, 4);
    expect(afterInsert[1].start, 8);
    expect(afterInsert[1].end, 12);

    final afterDelete = transformMarks(marks, offset: 3, deleted: 6, inserted: 0);
    expect(afterDelete.single.start, 0);
    expect(afterDelete.single.end, 3);
    expect(afterDelete.single.marks, {'bold'});
  });

  test('toggleMarks adds and removes a mark over a range and preserves unknown names', () {
    var marks = [InlineSpanMark(start: 0, end: 6, marks: {'custom'})];
    marks = toggleMarks(marks, start: 1, end: 4, mark: 'bold');
    expect(marksAt(marks, 2), {'custom', 'bold'});
    expect(marksAt(marks, 0), {'custom'});
    marks = toggleMarks(marks, start: 1, end: 4, mark: 'bold');
    expect(marksAt(marks, 2), {'custom'});
  });
}
