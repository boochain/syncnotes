import 'model.dart';

/// File-based iCalendar text. This does not touch the device calendar.
String exportIcs(Iterable<CalendarEntry> entries) {
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//SyncNotes//syncnotes-9//CN',
    'CALSCALE:GREGORIAN',
  ];
  for (final entry in entries) {
    final start = entry.startDate;
    if (start == null) continue;
    lines.add('BEGIN:VEVENT');
    lines.add('UID:${_escape(entry.id)}@syncnotes');
    lines.add('SUMMARY:${_escape(entry.title)}');
    if ((entry.notes ?? '').isNotEmpty) lines.add('DESCRIPTION:${_escape(entry.notes!)}');
    lines.add('DTSTART${_dt(start, entry.allDay, entry.startTime ?? '')}');
    if (entry.endDate != null || !entry.allDay) {
      final end = entry.endDate ?? start;
      lines.add('DTEND${_dt(end, entry.allDay, entry.endTime ?? '')}');
    }
    if (entry.recur.isRecurring && !entry.recur.lunar) {
      final freq = switch (entry.recur.freq) {
        RecurFreq.daily => 'DAILY',
        RecurFreq.weekly => 'WEEKLY',
        RecurFreq.monthly => 'MONTHLY',
        RecurFreq.yearly => 'YEARLY',
        RecurFreq.none => '',
      };
      if (freq.isNotEmpty) {
        final until = entry.recur.until;
        final untilText = until == null ? '' : ';UNTIL=${_stamp(until)}';
        lines.add('RRULE:FREQ=$freq;INTERVAL=${entry.recur.interval}$untilText');
      }
    }
    if (entry.recur.lunar) lines.add('X-SYNCNOTES-CALENDAR:LUNAR');
    lines.add('END:VEVENT');
  }
  lines.add('END:VCALENDAR');
  return '${lines.join('\r\n')}\r\n';
}

class IcsDraft {
  const IcsDraft({
    required this.uid,
    required this.title,
    required this.start,
    this.end,
    this.allDay = true,
    this.startTime = '',
    this.endTime = '',
    this.notes = '',
    this.recur = const RecurRule(),
  });

  final String uid;
  final String title;
  final DateTime start;
  final DateTime? end;
  final bool allDay;
  final String startTime;
  final String endTime;
  final String notes;
  final RecurRule recur;
}

List<IcsDraft> importIcs(String text) {
  final unfolded = text.replaceAll(RegExp(r'\r\n[ \t]'), '').replaceAll(RegExp(r'\n[ \t]'), '');
  final events = RegExp(r'BEGIN:VEVENT(.*?)END:VEVENT', dotAll: true).allMatches(unfolded);
  final out = <IcsDraft>[];
  for (final event in events) {
    final body = event.group(1) ?? '';
    final fields = <String, String>{};
    for (final line in body.split(RegExp(r'\r\n|\n|\r'))) {
      final idx = line.indexOf(':');
      if (idx <= 0) continue;
      fields[line.substring(0, idx).toUpperCase()] = _unescape(line.substring(idx + 1).trim());
    }
    final startRaw = fields.entries.where((e) => e.key.startsWith('DTSTART')).map((e) => MapEntry(e.key, e.value)).firstOrNull;
    if (startRaw == null) continue;
    final parsedStart = _parseDt(startRaw.key, startRaw.value);
    if (parsedStart == null) continue;
    final endRaw = fields.entries.where((e) => e.key.startsWith('DTEND')).map((e) => MapEntry(e.key, e.value)).firstOrNull;
    final parsedEnd = endRaw == null ? null : _parseDt(endRaw.key, endRaw.value);
    final lunar = (fields['X-SYNCNOTES-CALENDAR'] ?? '').toUpperCase() == 'LUNAR';
    out.add(IcsDraft(
      uid: (fields['UID'] ?? '').replaceAll('@syncnotes', ''),
      title: fields['SUMMARY'] ?? '日程',
      start: parsedStart.date,
      end: parsedEnd?.date,
      allDay: parsedStart.allDay,
      startTime: parsedStart.time,
      endTime: parsedEnd?.time ?? '',
      notes: fields['DESCRIPTION'] ?? '',
      recur: _rrule(fields['RRULE'], lunar: lunar),
    ));
  }
  return out;
}

({DateTime date, bool allDay, String time})? _parseDt(String key, String value) {
  final allDay = key.contains('VALUE=DATE') || RegExp(r'^\d{8}$').hasMatch(value);
  if (allDay && value.length >= 8) {
    final y = int.tryParse(value.substring(0, 4));
    final m = int.tryParse(value.substring(4, 6));
    final d = int.tryParse(value.substring(6, 8));
    if (y == null || m == null || d == null) return null;
    return (date: DateTime(y, m, d), allDay: true, time: '');
  }
  final match = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})').firstMatch(value);
  if (match == null) return null;
  return (
    date: DateTime(int.parse(match.group(1)!), int.parse(match.group(2)!), int.parse(match.group(3)!)),
    allDay: false,
    time: '${match.group(4)}:${match.group(5)}',
  );
}

RecurRule _rrule(String? raw, {required bool lunar}) {
  if ((raw == null || raw.isEmpty) && !lunar) return const RecurRule();
  final parts = <String, String>{};
  for (final bit in (raw ?? '').split(';')) {
    final idx = bit.indexOf('=');
    if (idx <= 0) continue;
    parts[bit.substring(0, idx).toUpperCase()] = bit.substring(idx + 1);
  }
  final freq = switch (parts['FREQ']) {
    'DAILY' => RecurFreq.daily,
    'WEEKLY' => RecurFreq.weekly,
    'MONTHLY' => RecurFreq.monthly,
    'YEARLY' => RecurFreq.yearly,
    _ => lunar ? RecurFreq.yearly : RecurFreq.none,
  };
  return RecurRule(
    freq: freq,
    interval: int.tryParse(parts['INTERVAL'] ?? '') ?? 1,
    until: _until(parts['UNTIL']),
    lunar: lunar,
  );
}

DateTime? _until(String? raw) {
  if (raw == null || raw.length < 8) return null;
  final y = int.tryParse(raw.substring(0, 4));
  final m = int.tryParse(raw.substring(4, 6));
  final d = int.tryParse(raw.substring(6, 8));
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

String _dt(DateTime date, bool allDay, String time) {
  if (allDay || time.isEmpty) return ';VALUE=DATE:${_stamp(date)}';
  final parts = time.split(':');
  final hh = (parts.isNotEmpty ? parts[0] : '00').padLeft(2, '0');
  final mm = (parts.length > 1 ? parts[1] : '00').padLeft(2, '0');
  return ':${_stamp(date)}T$hh${mm}00';
}

String _stamp(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';

String _escape(String value) => value
    .replaceAll('\\', '\\\\')
    .replaceAll('\n', '\\n')
    .replaceAll(',', '\\,')
    .replaceAll(';', '\\;');

String _unescape(String value) => value
    .replaceAll(r'\n', '\n')
    .replaceAll(r'\,', ',')
    .replaceAll(r'\;', ';')
    .replaceAll(r'\\', '\\');
