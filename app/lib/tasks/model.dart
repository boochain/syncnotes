import '../sync/inbox.dart';
import '../sync/models.dart';

/// Importance stored as payload.priority 0–4 (无 / 低 / 中 / 高 / 紧急).
enum TaskImportance { none, low, medium, high, urgent }

enum TaskStatus { todo, inProgress, done, cancelled }

enum ProgressMode { weighted, equal, manual }

enum ProgressItemKind { check, percent, subtask }

enum TaskHealth { done, cancelled, overdue, atRisk, onTrack, notStarted, inProgress }

enum SmartList { overview, today, upcoming, overdue, inProgress, atRisk, incomplete, done, milestone }

TaskImportance importanceFrom(Object? raw) {
  if (raw is num) {
    return switch (raw.toInt()) {
      4 => TaskImportance.urgent,
      3 => TaskImportance.high,
      2 => TaskImportance.medium,
      1 => TaskImportance.low,
      _ => TaskImportance.none,
    };
  }
  return switch ((raw ?? '').toString()) {
    'urgent' || '4' => TaskImportance.urgent,
    'high' || 'important' || '3' => TaskImportance.high,
    'medium' || '2' => TaskImportance.medium,
    'low' || '1' => TaskImportance.low,
    _ => TaskImportance.none,
  };
}

int importanceWire(TaskImportance p) => switch (p) {
      TaskImportance.none => 0,
      TaskImportance.low => 1,
      TaskImportance.medium => 2,
      TaskImportance.high => 3,
      TaskImportance.urgent => 4,
    };

String importanceLabel(TaskImportance p) => switch (p) {
      TaskImportance.urgent => '紧急',
      TaskImportance.high => '高',
      TaskImportance.medium => '中',
      TaskImportance.low => '低',
      TaskImportance.none => '无',
    };

TaskStatus statusFrom(Object? raw) => switch ((raw ?? '').toString()) {
      'in_progress' || 'in-progress' || 'doing' => TaskStatus.inProgress,
      'done' || 'completed' || 'complete' => TaskStatus.done,
      'cancelled' || 'canceled' => TaskStatus.cancelled,
      _ => TaskStatus.todo,
    };

String statusWire(TaskStatus s) => switch (s) {
      TaskStatus.todo => 'todo',
      TaskStatus.inProgress => 'in_progress',
      TaskStatus.done => 'done',
      TaskStatus.cancelled => 'cancelled',
    };

String statusLabel(TaskStatus s) => switch (s) {
      TaskStatus.todo => '待办',
      TaskStatus.inProgress => '进行中',
      TaskStatus.done => '已完成',
      TaskStatus.cancelled => '已取消',
    };

ProgressMode progressModeFrom(Object? raw) => switch ((raw ?? '').toString()) {
      'equal' => ProgressMode.equal,
      'manual' => ProgressMode.manual,
      _ => ProgressMode.weighted,
    };

String progressModeWire(ProgressMode m) => switch (m) {
      ProgressMode.weighted => 'weighted',
      ProgressMode.equal => 'equal',
      ProgressMode.manual => 'manual',
    };

String progressModeLabel(ProgressMode m) => switch (m) {
      ProgressMode.weighted => '加权',
      ProgressMode.equal => '均分',
      ProgressMode.manual => '手动',
    };

ProgressItemKind itemKindFrom(Object? raw) => switch ((raw ?? '').toString()) {
      'percent' || 'percentage' => ProgressItemKind.percent,
      'subtask' => ProgressItemKind.subtask,
      _ => ProgressItemKind.check,
    };

String itemKindWire(ProgressItemKind k) => switch (k) {
      ProgressItemKind.check => 'check',
      ProgressItemKind.percent => 'percent',
      ProgressItemKind.subtask => 'subtask',
    };

String healthLabel(TaskHealth h) => switch (h) {
      TaskHealth.done => '已完成',
      TaskHealth.cancelled => '已取消',
      TaskHealth.overdue => '逾期',
      TaskHealth.atRisk => '有风险',
      TaskHealth.onTrack => '进度正常',
      TaskHealth.notStarted => '未开始',
      TaskHealth.inProgress => '进行中',
    };

String smartListLabel(SmartList l) => switch (l) {
      SmartList.overview => '总览',
      SmartList.today => '今天',
      SmartList.upcoming => '即将',
      SmartList.overdue => '逾期',
      SmartList.inProgress => '进行中',
      SmartList.atRisk => '有风险',
      SmartList.incomplete => '全部未完成',
      SmartList.done => '已完成',
      SmartList.milestone => '里程碑',
    };

/// A custom progress item on a task (checkbox, percentage, or linked subtask).
class ProgressItem {
  ProgressItem({
    required this.id,
    this.title = '',
    this.weight = 1,
    this.kind = ProgressItemKind.check,
    this.done = false,
    this.percent = 0,
    this.subtaskId,
    this.startAt,
    this.dueAt,
    this.completedAt,
  });

  String id;
  String title;
  double weight;
  ProgressItemKind kind;
  bool done;
  /// 0–1. Values above 1 are treated as 0–100 percentages.
  double percent;
  String? subtaskId;
  int? startAt;
  int? dueAt;
  int? completedAt;

  double get ratio {
    final p = percent > 1 ? percent / 100 : percent;
    return p.clamp(0.0, 1.0);
  }

  ProgressItem copy() => ProgressItem(
        id: id,
        title: title,
        weight: weight,
        kind: kind,
        done: done,
        percent: percent,
        subtaskId: subtaskId,
        startAt: startAt,
        dueAt: dueAt,
        completedAt: completedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'weight': weight,
        'kind': itemKindWire(kind),
        'done': done,
        'percent': percent,
        'subtask_id': subtaskId,
        'start_at': startAt,
        'due_at': dueAt,
        'completed_at': completedAt,
      };

  factory ProgressItem.fromJson(Map<String, dynamic> j) => ProgressItem(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        weight: (j['weight'] as num?)?.toDouble() ?? 1,
        kind: itemKindFrom(j['kind']),
        done: j['done'] == true,
        percent: (j['percent'] as num?)?.toDouble() ?? 0,
        subtaskId: j['subtask_id'] as String?,
        startAt: (j['start_at'] as num?)?.toInt(),
        dueAt: (j['due_at'] as num?)?.toInt(),
        completedAt: (j['completed_at'] as num?)?.toInt(),
      );
}

/// A task item (`type = task`) viewed through the dashboard model.
class TaskRecord {
  TaskRecord({
    required this.id,
    this.parentId,
    this.title = '',
    this.notes = '',
    this.status = TaskStatus.todo,
    this.importance = TaskImportance.none,
    this.startAt,
    this.dueAt,
    this.completedAt,
    this.allDay = true,
    this.progressMode = ProgressMode.weighted,
    this.manualProgress = 0,
    this.autoCompleteParent = true,
    this.autoCompleteChildren = false,
    this.milestone = false,
    this.flagged = false,
    List<ProgressItem>? items,
    this.sourceBlockId,
    this.createdAt = 0,
    this.revision = 0,
    Map<String, dynamic>? extra,
  })  : items = items ?? [],
        extra = extra ?? {};

  final String id;
  String? parentId;
  String title;
  String notes;
  TaskStatus status;
  TaskImportance importance;
  int? startAt;
  int? dueAt;
  int? completedAt;
  bool allDay;
  ProgressMode progressMode;
  double manualProgress;
  bool autoCompleteParent;
  bool autoCompleteChildren;
  bool milestone;
  bool flagged;
  List<ProgressItem> items;
  String? sourceBlockId;
  int createdAt;
  int revision;
  Map<String, dynamic> extra;

  bool get isOpen => status == TaskStatus.todo || status == TaskStatus.inProgress;

  bool get isCancelled => status == TaskStatus.cancelled;

  bool get isDone => status == TaskStatus.done;

  double get manualRatio {
    final p = manualProgress > 1 ? manualProgress / 100 : manualProgress;
    return p.clamp(0.0, 1.0);
  }

  static bool isTaskItem(Item item) => item.type == 'task';

  factory TaskRecord.fromItem(Item item) => TaskRecord.fromPayload(
        id: item.id,
        parentId: item.parentId,
        payload: item.payload,
        createdAt: item.createdAt,
        revision: item.revision,
      );

  factory TaskRecord.fromPayload({
    required String id,
    String? parentId,
    required Map<String, dynamic> payload,
    int createdAt = 0,
    int revision = 0,
  }) {
    const reserved = {
      'schema',
      'is_task',
      'title',
      'name',
      'text',
      'notes',
      'status',
      'priority',
      'start_at',
      'due_at',
      'completed_at',
      'all_day',
      'progress_mode',
      'manual_progress',
      'auto_complete_parent',
      'auto_complete_children',
      'milestone',
      'flagged',
      'progress_items',
      'done',
      'completed',
      'source_block_id',
    };
    final extra = <String, dynamic>{
      for (final e in payload.entries)
        if (!reserved.contains(e.key)) e.key: e.value,
    };
    final status = statusFrom(payload['status']);
    final completedFlag = payload['completed'] == true || payload['done'] == true;
    return TaskRecord(
      id: id,
      parentId: parentId,
      title: (payload['title'] ?? payload['name'] ?? payload['text'] ?? '').toString(),
      notes: (payload['notes'] ?? payload['body'] ?? '').toString(),
      status: status == TaskStatus.todo && completedFlag ? TaskStatus.done : status,
      importance: importanceFrom(payload['priority']),
      startAt: (payload['start_at'] as num?)?.toInt(),
      dueAt: (payload['due_at'] as num?)?.toInt(),
      completedAt: (payload['completed_at'] as num?)?.toInt(),
      allDay: payload['all_day'] != false,
      progressMode: progressModeFrom(payload['progress_mode']),
      manualProgress: (payload['manual_progress'] as num?)?.toDouble() ?? 0,
      autoCompleteParent: payload['auto_complete_parent'] != false,
      autoCompleteChildren: payload['auto_complete_children'] == true,
      milestone: payload['milestone'] == true,
      flagged: payload['flagged'] == true,
      items: [
        for (final raw in (payload['progress_items'] as List? ?? const []))
          if (raw is Map) ProgressItem.fromJson(Map<String, dynamic>.from(raw)),
      ],
      sourceBlockId: payload['source_block_id'] as String?,
      createdAt: createdAt,
      revision: revision,
      extra: extra,
    );
  }

  Map<String, dynamic> toPayload() => {
        ...extra,
        'schema': 1,
        'is_task': true,
        'title': title,
        'text': title,
        'notes': notes,
        'status': statusWire(status),
        'priority': importanceWire(importance),
        'start_at': startAt,
        'due_at': dueAt,
        'completed_at': completedAt,
        'all_day': allDay,
        'progress_mode': progressModeWire(progressMode),
        'manual_progress': manualProgress,
        'auto_complete_parent': autoCompleteParent,
        'auto_complete_children': autoCompleteChildren,
        'milestone': milestone,
        'flagged': flagged,
        'progress_items': [for (final i in items) i.toJson()],
        'done': status == TaskStatus.done,
        'completed': status == TaskStatus.done,
        if (sourceBlockId != null) 'source_block_id': sourceBlockId,
      };

  TaskRecord copy() => TaskRecord(
        id: id,
        parentId: parentId,
        title: title,
        notes: notes,
        status: status,
        importance: importance,
        startAt: startAt,
        dueAt: dueAt,
        completedAt: completedAt,
        allDay: allDay,
        progressMode: progressMode,
        manualProgress: manualProgress,
        autoCompleteParent: autoCompleteParent,
        autoCompleteChildren: autoCompleteChildren,
        milestone: milestone,
        flagged: flagged,
        items: [for (final i in items) i.copy()],
        sourceBlockId: sourceBlockId,
        createdAt: createdAt,
        revision: revision,
        extra: Map<String, dynamic>.from(extra),
      );
}

List<TaskRecord> tasksFromItems(Map<String, Item> items) {
  return [
    for (final item in items.values)
      if (item.lifecycle == Lifecycle.active && TaskRecord.isTaskItem(item)) TaskRecord.fromItem(item),
  ];
}

/// When a task's local notification fires, in minutes before its due time.
/// `null` means no reminder (the default, so existing tasks stay quiet).
/// All-day tasks are reminded relative to 09:00 on the due date.
int? taskReminderMinutes(TaskRecord task) {
  final v = task.extra['reminder_minutes'];
  return v is num && v >= 0 ? v.toInt() : null;
}

void setTaskReminderMinutes(TaskRecord task, int? minutes) {
  if (minutes == null) {
    task.extra.remove('reminder_minutes');
  } else {
    task.extra['reminder_minutes'] = minutes;
  }
}

/// Tags stored in `payload.tags` (same normalized wire format as inbox items).
List<String> taskTags(TaskRecord task) {
  final raw = task.extra['tags'];
  if (raw is! List) return const [];
  return normalizeTags([
    for (final t in raw)
      if (t is String) t,
  ]);
}

void setTaskTags(TaskRecord task, Iterable<String> tags) {
  final next = normalizeTags(tags);
  if (next.isEmpty) {
    task.extra.remove('tags');
  } else {
    task.extra['tags'] = next;
  }
}

const taskReminderChoices = <(int, String)>[
  (0, '截止时'),
  (10, '提前 10 分钟'),
  (30, '提前 30 分钟'),
  (60, '提前 1 小时'),
  (1440, '提前 1 天'),
];
