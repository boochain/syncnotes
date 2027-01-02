import '../calendar/model.dart';
import '../calendar/natural.dart';
import '../l10n/strings.dart';
import 'model.dart';

/// A task draft from one line, Todoist style:
/// "明天下午3点 交周报 p1 每天" → due tomorrow 15:00, urgent, daily repeat.
class QuickTask {
  const QuickTask({
    required this.title,
    this.dueAt,
    this.allDay = true,
    this.importance = TaskImportance.none,
    this.recur,
    this.hints = const [],
    this.openEditor = true,
  });

  final String title;
  final int? dueAt;
  final bool allDay;
  final TaskImportance importance;
  final RecurRule? recur;

  /// Human-readable summary of what was recognised.
  final List<String> hints;

  /// Whether the caller should open the full [TaskEditor] right after creation.
  final bool openEditor;
}

const _importanceWords = <String, TaskImportance>{
  'p1': TaskImportance.urgent,
  'p2': TaskImportance.high,
  'p3': TaskImportance.medium,
  'p4': TaskImportance.low,
  '!1': TaskImportance.urgent,
  '!2': TaskImportance.high,
  '!3': TaskImportance.medium,
  '!4': TaskImportance.low,
};

final _recurWords = <RegExp, RecurFreq>{
  RegExp(r'(^|\s)(每天|每日)(?=\s|$)'): RecurFreq.daily,
  RegExp(r'(^|\s)(每周|每星期)(?=\s|$)'): RecurFreq.weekly,
  RegExp(r'(^|\s)每月(?=\s|$)'): RecurFreq.monthly,
  RegExp(r'(^|\s)每年(?=\s|$)'): RecurFreq.yearly,
};

final _dateWords = RegExp(
  r'(\d{4}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}/\d{1,2}|大后天|后天|明天|今天|(下个?|下|本|这)?(周|星期)[一二三四五六日天]|(每月)?\d{1,2}月\d{1,2}[日号]?|每月\d{1,2}[日号])',
);

QuickTask parseQuickTask(String input, {DateTime? now}) {
  var rest = input.trim();
  var importance = TaskImportance.none;
  for (final e in _importanceWords.entries) {
    final re = RegExp('(^|\\s)${RegExp.escape(e.key)}(?=\\s|\$)', caseSensitive: false);
    if (re.hasMatch(rest)) {
      importance = e.value;
      rest = rest.replaceFirst(re, ' ').trim();
    }
  }
  RecurFreq? freq;
  for (final e in _recurWords.entries) {
    if (e.key.hasMatch(rest)) {
      freq = e.value;
      rest = rest.replaceFirst(e.key, ' ').trim();
    }
  }
  rest = rest.replaceAll(RegExp(r'\s+'), ' ');

  DateTime? due;
  var allDay = true;
  final dateHit = _dateWords.firstMatch(rest);
  if (dateHit != null) {
    // Parse the full phrase so time-before-date (e.g. "下午3点 明天 开会")
    // and date-before-time both extract cleanly.
    final parsed = parseNaturalEvent(rest, today: now);
    if (parsed != null) {
      var d = parsed.date;
      if (parsed.time != null) {
        final parts = parsed.time!.split(':');
        d = DateTime(d.year, d.month, d.day, int.parse(parts[0]), int.parse(parts[1]));
        allDay = false;
      }
      due = d;
      rest = _isPlaceholder(parsed.title) ? '' : parsed.title;
    }
  }
  rest = rest.replaceAll(RegExp(r'\s+'), ' ').trim();
  final hints = <String>[
    if (due != null)
      allDay
          ? tr('截止 ${due.month}月${due.day}日', 'Due ${due.month}/${due.day}')
          : tr(
              '截止 ${due.month}月${due.day}日 ${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}',
              'Due ${due.month}/${due.day} ${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}',
            ),
    if (importance != TaskImportance.none) importanceLabel(importance),
    if (freq != null)
      switch (freq) {
        RecurFreq.daily => tr('每天重复', 'Repeats daily'),
        RecurFreq.weekly => tr('每周重复', 'Repeats weekly'),
        RecurFreq.monthly => tr('每月重复', 'Repeats monthly'),
        RecurFreq.yearly => tr('每年重复', 'Repeats yearly'),
        RecurFreq.none => '',
      },
  ];
  return QuickTask(
    title: rest,
    dueAt: due?.millisecondsSinceEpoch,
    allDay: allDay,
    importance: importance,
    recur: freq == null ? null : RecurRule(freq: freq),
    hints: hints,
  );
}

bool _isPlaceholder(String title) => title == '订阅' || title == '日程';
