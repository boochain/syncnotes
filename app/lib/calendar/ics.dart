import 'model.dart';

/// File-based iCalendar text (RFC 5545). This does not touch the device calendar.
///
/// All-day `DTEND` is exclusive in iCalendar, while SyncNotes stores an
/// inclusive `end_date`; export adds a day and import takes one away.
String exportIcs(Iterable<CalendarEntry> entries, {DateTime? now}) {
  final stamp = _utcStamp((now ?? DateTime.now()).toUtc());
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//SyncNotes//syncnotes-9//CN',
    'CALSCALE:GREGORIAN',
  ];
  for (final entry in entries) {
    final start = entry.startDate;
    if (start == null) continue;
    final timed = !entry.allDay && (entry.startTime ?? '').isNotEmpty;
    lines.add('BEGIN:VEVENT');
    lines.add('UID:${_escape(entry.id)}@syncnotes');
    lines.add('DTSTAMP:$stamp');
    lines.add('SUMMARY:${_escape(entry.title)}');
    if ((entry.notes ?? '').isNotEmpty) lines.add('DESCRIPTION:${_escape(entry.notes!)}');
    if (timed) {
      lines.add('DTSTART${_dt(start, entry.startTime!)}');
      final endTime = entry.endTime ?? '';
      if (endTime.isNotEmpty) lines.add('DTEND${_dt(entry.endDate ?? start, endTime)}');
    } else {
      final last = entry.endDate != null && !entry.endDate!.isBefore(start) ? entry.endDate! : start;
      lines.add('DTSTART;VALUE=DATE:${_stamp(start)}');
      lines.add('DTEND;VALUE=DATE:${_stamp(DateTime(last.year, last.month, last.day + 1))}');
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
  return '${lines.map(_fold).join('\r\n')}\r\n';
}

/// Fold a content line at 75 UTF-8 octets without splitting a character.
String _fold(String line) {
  final out = StringBuffer();
  var width = 0;
  var limit = 75;
  for (final rune in line.runes) {
    final ch = String.fromCharCode(rune);
    final size = rune < 0x80 ? 1 : rune < 0x800 ? 2 : rune < 0x10000 ? 3 : 4;
    if (width + size > limit) {
      out.write('\r\n ');
      width = 0;
      limit = 74; // the leading space counts toward the next 75
    }
    out.write(ch);
    width += size;
  }
  return out.toString();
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
    // Property name -> (parameters, value). `SUMMARY;LANGUAGE=zh:…` is SUMMARY.
    // Skip nested BEGIN:VALARM…END:VALARM blocks so alarm DESCRIPTION/SUMMARY
    // properties never overwrite the parent VEVENT fields.
    final fields = <String, ({String params, String value})>{};
    var inAlarm = false;
    for (final rawLine in body.split(RegExp(r'\r\n|\n|\r'))) {
      final line = rawLine.trim();
      final upper = line.toUpperCase();
      if (upper == 'BEGIN:VALARM') {
        inAlarm = true;
        continue;
      }
      if (upper == 'END:VALARM') {
        inAlarm = false;
        continue;
      }
      if (inAlarm) continue;
      final idx = _valueColon(line);
      if (idx <= 0) continue;
      final head = line.substring(0, idx);
      final semi = head.indexOf(';');
      final name = (semi < 0 ? head : head.substring(0, semi)).toUpperCase();
      final params = semi < 0 ? '' : head.substring(semi + 1).toUpperCase();
      fields.putIfAbsent(name, () => (params: params, value: line.substring(idx + 1).trim()));
    }
    String? text(String name) {
      final f = fields[name];
      return f == null ? null : _unescape(f.value);
    }

    final startRaw = fields['DTSTART'];
    if (startRaw == null) continue;
    final parsedStart = _parseDt(startRaw.params, startRaw.value);
    if (parsedStart == null) continue;
    final endRaw = fields['DTEND'];
    var parsedEnd = endRaw == null ? null : _parseDt(endRaw.params, endRaw.value);
    if (parsedEnd != null && parsedStart.allDay) {
      // Exclusive all-day end: a one-day event has DTEND = DTSTART + 1.
      final last = DateTime(parsedEnd.date.year, parsedEnd.date.month, parsedEnd.date.day - 1);
      parsedEnd = last.isAfter(parsedStart.date) ? (date: last, allDay: true, time: '') : null;
    }
    final lunar = (text('X-SYNCNOTES-CALENDAR') ?? '').toUpperCase() == 'LUNAR';
    final summary = text('SUMMARY') ?? '';
    out.add(IcsDraft(
      uid: (text('UID') ?? '').replaceAll('@syncnotes', ''),
      title: summary.trim().isEmpty ? '日程' : summary,
      start: parsedStart.date,
      end: parsedEnd?.date,
      allDay: parsedStart.allDay,
      startTime: parsedStart.time,
      endTime: parsedEnd?.time ?? '',
      notes: text('DESCRIPTION') ?? '',
      recur: _rrule(fields['RRULE']?.value, lunar: lunar, start: parsedStart.date),
    ));
  }
  return out;
}

/// Index of the colon that separates name/params from the value. A quoted
/// parameter (`TZID="A:B"`) may itself contain a colon.
int _valueColon(String line) {
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') quoted = !quoted;
    if (c == ':' && !quoted) return i;
  }
  return -1;
}

({DateTime date, bool allDay, String time})? _parseDt(String params, String value) {
  final allDay = params.contains('VALUE=DATE') && !params.contains('VALUE=DATE-TIME') ||
      RegExp(r'^\d{8}$').hasMatch(value);
  if (allDay && value.length >= 8) {
    final y = int.tryParse(value.substring(0, 4));
    final m = int.tryParse(value.substring(4, 6));
    final d = int.tryParse(value.substring(6, 8));
    if (y == null || m == null || d == null) return null;
    return (date: DateTime(y, m, d), allDay: true, time: '');
  }
  final match = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})?(Z?)').firstMatch(value);
  if (match == null) return null;
  var at = DateTime(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
  );
  if (match.group(7) == 'Z') {
    // UTC (what most calendar exports use): show it in this device's time.
    final utc = DateTime.utc(at.year, at.month, at.day, at.hour, at.minute).toLocal();
    at = utc;
  }
  String two(int n) => n.toString().padLeft(2, '0');
  return (date: DateTime(at.year, at.month, at.day), allDay: false, time: '${two(at.hour)}:${two(at.minute)}');
}

RecurRule _rrule(String? raw, {required bool lunar, required DateTime start}) {
  if ((raw == null || raw.isEmpty) && !lunar) return const RecurRule();
  final parts = <String, String>{};
  for (final bit in (raw ?? '').split(';')) {
    final idx = bit.indexOf('=');
    if (idx <= 0) continue;
    parts[bit.substring(0, idx).toUpperCase()] = bit.substring(idx + 1);
  }
  final freq = switch (parts['FREQ']?.toUpperCase()) {
    'DAILY' => RecurFreq.daily,
    'WEEKLY' => RecurFreq.weekly,
    'MONTHLY' => RecurFreq.monthly,
    'YEARLY' => RecurFreq.yearly,
    _ => lunar ? RecurFreq.yearly : RecurFreq.none,
  };
  final parsedInterval = int.tryParse(parts['INTERVAL'] ?? '') ?? 1;
  final interval = parsedInterval < 1 ? 1 : parsedInterval;
  var until = _until(parts['UNTIL']);
  final count = int.tryParse(parts['COUNT'] ?? '');
  if (until == null && count != null && count > 0 && freq != RecurFreq.none) {
    // COUNT=n ends at the n-th occurrence; without BYxxx rules that is a
    // fixed step from the start. Dropping it made the event repeat forever.
    final steps = (count - 1) * interval;
    until = switch (freq) {
      RecurFreq.daily => DateTime(start.year, start.month, start.day + steps),
      RecurFreq.weekly => DateTime(start.year, start.month, start.day + 7 * steps),
      RecurFreq.monthly => DateTime(start.year, start.month + steps, start.day),
      RecurFreq.yearly => DateTime(start.year + steps, start.month, start.day),
      RecurFreq.none => null,
    };
  }
  return RecurRule(freq: freq, interval: interval, until: until, lunar: lunar);
}

DateTime? _until(String? raw) {
  if (raw == null || raw.length < 8) return null;
  final y = int.tryParse(raw.substring(0, 4));
  final m = int.tryParse(raw.substring(4, 6));
  final d = int.tryParse(raw.substring(6, 8));
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

String _dt(DateTime date, String time) {
  final parts = time.split(':');
  final hh = (parts.isNotEmpty ? parts[0] : '00').padLeft(2, '0');
  final mm = (parts.length > 1 ? parts[1] : '00').padLeft(2, '0');
  return ':${_stamp(date)}T$hh${mm}00';
}

String _utcStamp(DateTime utc) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${_stamp(utc)}T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
}

String _stamp(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';

String _escape(String value) => value
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll('\\', '\\\\')
    .replaceAll('\n', '\\n')
    .replaceAll(',', '\\,')
    .replaceAll(';', '\\;');

String _unescape(String value) => value.replaceAllMapped(
      RegExp(r'\\([\\nN,;])'),
      (m) => switch (m.group(1)) {
        'n' || 'N' => '\n',
        final other => other!,
      },
    );
