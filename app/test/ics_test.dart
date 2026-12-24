import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/calendar/ics.dart';
import 'package:syncnotes/calendar/model.dart';

void main() {
  test('all-day DTEND is exclusive on export and import', () {
    final one = CalendarEntry(
      id: 'one',
      title: '单日',
      role: CalendarRole.event,
      startDate: DateTime(2026, 3, 1),
      allDay: true,
    );
    final span = CalendarEntry(
      id: 'span',
      title: '三天',
      role: CalendarRole.event,
      startDate: DateTime(2026, 3, 1),
      endDate: DateTime(2026, 3, 3),
      allDay: true,
    );
    final text = exportIcs([one, span], now: DateTime.utc(2026, 1, 1));
    expect(text, contains('DTEND;VALUE=DATE:20260302'));
    expect(text, contains('DTEND;VALUE=DATE:20260304'));
    expect(text, contains('DTSTAMP:20260101T000000Z'));
    final back = importIcs(text);
    expect(back[0].end, isNull, reason: 'a one-day event has no separate end day');
    expect(back[1].end, DateTime(2026, 3, 3));

    // What Google / Outlook export for a single all-day event.
    final google = importIcs('BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20260510\r\nDTEND;VALUE=DATE:20260511\r\n'
        'SUMMARY:母亲节\r\nEND:VEVENT');
    expect(google.single.start, DateTime(2026, 5, 10));
    expect(google.single.end, isNull);
  });

  test('parameters, UTC times, escapes, folding and COUNT', () {
    final drafts = importIcs([
      'BEGIN:VCALENDAR',
      'BEGIN:VEVENT',
      'UID:abc@example.com',
      'SUMMARY;LANGUAGE=zh-CN:周会\\, 例行',
      'DESCRIPTION:第一行\\n第二行 C:\\\\temp',
      'DTSTART:20260105T013000Z',
      'DTEND:20260105T023000Z',
      'RRULE:FREQ=WEEKLY;COUNT=3',
      'END:VEVENT',
      'END:VCALENDAR',
    ].join('\r\n'));
    final d = drafts.single;
    expect(d.title, '周会, 例行');
    expect(d.notes, '第一行\n第二行 C:\\temp');
    final local = DateTime.utc(2026, 1, 5, 1, 30).toLocal();
    expect(d.startTime, '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}');
    expect(d.allDay, isFalse);
    expect(d.recur.freq, RecurFreq.weekly);
    expect(d.recur.until, DateTime(d.start.year, d.start.month, d.start.day + 14));

    final long = CalendarEntry(
      id: 'long',
      title: '很长的标题' * 20,
      role: CalendarRole.event,
      startDate: DateTime(2026, 1, 1),
      allDay: true,
      notes: 'a\r\nb',
    );
    final text = exportIcs([long]);
    for (final line in text.split('\r\n')) {
      expect(line.codeUnits.length <= 75 * 3, isTrue);
      expect(line.runes.fold<int>(0, (n, r) => n + (r < 0x80 ? 1 : r < 0x800 ? 2 : 3)), lessThanOrEqualTo(75));
    }
    final back = importIcs(text).single;
    expect(back.title, '很长的标题' * 20);
    expect(back.notes, 'a\nb');
  });
}
