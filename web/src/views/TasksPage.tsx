import { useEffect, useRef, useState } from 'react';
import type { SyncEngine } from '../sync/engine';
import { Icons } from '../ui/icons';
import { Popup } from '../ui/presence';
import {
  PRIORITY_LABELS,
  STATUS_LABELS,
  TASK_VIEW_LABELS,
  emptyTask,
  formatTaskDate,
  inTaskView,
  isOverdue,
  isTaskBlock,
  sortedRootTasks,
  subtasksOf,
  taskData,
  taskProgress,
  taskToPayload,
  toggledTaskPayload,
  withStatus,
  type ProgressItem,
  type TaskData,
  type TaskStatus,
  type TaskView,
} from '../features/tasks';
import { newId, type Block, type ViewedMode } from '../protocol/types';
import { PageHead } from './PageHead';

const PRIORITY_COLORS = ['var(--text3)', '#34C759', '#FF9F0A', '#FF453A', '#BF5AF2'];
const VIEWS: TaskView[] = ['active', 'today', 'upcoming', 'overdue', 'inProgress', 'atRisk', 'completed', 'milestones'];
const MAX_DEPTH = 5;

/** 任务（与 App 任务仪表盘同名同字段）：智能视图、勾选、新建、完整编辑（进度组成 / 权重 / 子任务 / 时间）。 */
export function TasksPage({ sync, tick, focus, create, parentId, defaultViewedMode, onClose }: {
  sync: SyncEngine;
  tick: number;
  focus?: string;
  create?: boolean;
  parentId?: string | null;
  defaultViewedMode: ViewedMode;
  onClose: () => void;
}) {
  const [view, setView] = useState<TaskView>('active');
  const [editing, setEditing] = useState<string | null>(focus ?? null);
  const [, setT] = useState(0);
  const created = useRef(false);
  useEffect(() => sync.subscribe(() => setT((n) => n + 1)), [sync]);
  void tick;

  function newTask(parent: string | null = parentId ?? null) {
    const b = sync.create({ kind: 'task', title: '', payload: taskToPayload(emptyTask()), parentId: parent, viewedMode: defaultViewedMode });
    setEditing(b.id);
    return b;
  }

  useEffect(() => {
    if (create && !created.current) {
      created.current = true;
      newTask();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [create]);

  const all = sync.blockMap();
  const now = Date.now();
  const roots = sortedRootTasks(sync.visible().filter(isTaskBlock), all, now);
  const counts = {
    open: roots.filter((b) => inTaskView(b, 'active', all, now)).length,
    overdue: roots.filter((b) => isOverdue(b, now)).length,
    done: roots.filter((b) => taskData(b).status === 'done').length,
  };
  const shown = roots.filter((b) => inTaskView(b, view, all, now));
  const editBlock = editing ? sync.byId(editing) : undefined;

  return (
    <section className="page" aria-label="任务">
      <PageHead title="任务" onBack={onClose}>
        <button className="primary" style={{ height: 34 }} onClick={() => newTask()}><Icons.plus size={16} /> 新任务</button>
      </PageHead>
      <div className="page-body">
        <div className="stat-row">
          <div className="stat"><b>{counts.open}</b><span>未完成</span></div>
          <div className="stat"><b style={{ color: counts.overdue ? 'var(--danger)' : undefined }}>{counts.overdue}</b><span>逾期</span></div>
          <div className="stat"><b>{counts.done}</b><span>已完成</span></div>
        </div>
        <div className="toolbar" style={{ padding: '4px 0 12px' }} role="tablist" aria-label="任务视图">
          {VIEWS.map((v) => (
            <button key={v} role="tab" aria-selected={view === v} className={`pill ${view === v ? 'active' : ''}`} onClick={() => setView(v)}>{TASK_VIEW_LABELS[v]}</button>
          ))}
        </div>
        {shown.length === 0 && <div className="empty">{roots.length === 0 ? '还没有任务。点右上角「新任务」开始。' : '这个视图下没有任务'}</div>}
        {shown.map((b) => <TaskRow key={b.id} block={b} sync={sync} all={all} depth={0} now={now} onEdit={setEditing} />)}
      </div>
      <TaskEditor sync={sync} block={editBlock && isTaskBlock(editBlock) ? editBlock : undefined} onClose={() => setEditing(null)} onOpen={setEditing} onAddSubtask={(pid) => newTask(pid)} />
    </section>
  );
}

function TaskRow({ block, sync, all, depth, now, onEdit }: { block: Block; sync: SyncEngine; all: ReadonlyMap<string, Block>; depth: number; now: number; onEdit: (id: string) => void }) {
  const [expanded, setExpanded] = useState(false);
  const d = taskData(block);
  const progress = taskProgress(block, all);
  const overdue = isOverdue(block, now);
  const done = d.status === 'done';
  const subs = subtasksOf(block.id, all);
  const dates = [d.startAt != null ? `开始 ${formatTaskDate(d.startAt, d.allDay)}` : '', d.dueAt != null ? `截止 ${formatTaskDate(d.dueAt, d.allDay)}` : ''].filter(Boolean).join(' · ');
  return (
    <div style={{ marginLeft: depth * 20 }} data-testid={`task-${block.id}`}>
      <div className="list-row task-row" onClick={() => onEdit(block.id)}>
        <button className={`task-check ${done ? 'on' : ''}`} aria-label={done ? '标为未完成' : '标为完成'} onClick={(e) => { e.stopPropagation(); toggleTask(sync, block); }}>
          {done && <Icons.check size={14} strokeWidth={3} />}
        </button>
        <div style={{ flex: 1, minWidth: 0 }}>
          <div className={`title ${done ? 'done' : ''}`}>{d.flagged ? '⚑ ' : ''}{d.milestone ? '◆ ' : ''}{block.title || '未命名任务'}</div>
          <div className="task-meta">
            {d.priority > 0 && <span className="prio" style={{ color: PRIORITY_COLORS[d.priority], background: `color-mix(in srgb, ${PRIORITY_COLORS[d.priority]} 16%, transparent)` }}>{PRIORITY_LABELS[d.priority]}</span>}
            <span>{STATUS_LABELS[d.status]}</span>
            {dates && <span className={overdue ? 'overdue' : ''}>{dates}{overdue ? '（已逾期）' : ''}</span>}
            {subs.length > 0 && (
              <button className="link" style={{ padding: 0, fontSize: 12 }} onClick={(e) => { e.stopPropagation(); setExpanded(!expanded); }}>{expanded ? '收起' : `${subs.length} 个子任务`}</button>
            )}
          </div>
        </div>
        <div style={{ width: 96, display: 'flex', alignItems: 'center', gap: 8 }}>
          <div className="progress" style={{ flex: 1 }}><span style={{ transform: `scaleX(${progress})`, background: overdue ? 'var(--danger)' : done ? 'var(--success)' : undefined }} /></div>
          <span className="hint" style={{ width: 34, textAlign: 'right', fontVariantNumeric: 'tabular-nums' }}>{Math.round(progress * 100)}%</span>
        </div>
      </div>
      {expanded && subs.map((c) => <TaskRow key={c.id} block={c} sync={sync} all={all} depth={depth + 1} now={now} onEdit={onEdit} />)}
    </div>
  );
}

/** 勾选完成 + 联动（与 App 相同）：完成时可一并完成子任务；子项全部完成时可自动完成父任务。 */
export function toggleTask(sync: SyncEngine, b: Block) {
  const payload = toggledTaskPayload(b);
  sync.update(b.id, { payload });
  const nowDone = payload.status === 'done';
  const all = sync.blockMap();
  if (nowDone && taskData(b).autoCompleteChildren) {
    for (const c of subtasksOf(b.id, all)) if (taskData(c).status !== 'done') sync.update(c.id, { payload: toggledTaskPayload(c) });
  }
  const parent = b.parent_id ? sync.byId(b.parent_id) : undefined;
  if (nowDone && parent && isTaskBlock(parent) && taskData(parent).autoCompleteParent && taskData(parent).status !== 'done') {
    const siblings = subtasksOf(parent.id, sync.blockMap());
    if (siblings.every((c) => taskData(c).status === 'done' || taskData(c).status === 'cancelled')) toggleTask(sync, parent);
  }
}

// ------------------------------------------------------------------ editor

const pad = (n: number) => String(n).padStart(2, '0');
function toInput(ms: number | null, allDay: boolean): string {
  if (ms == null) return '';
  const d = new Date(ms);
  const day = `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  return allDay ? day : `${day}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}
function fromInput(v: string): number | null {
  if (!v) return null;
  const [date, time] = v.split('T');
  const [y, m, dd] = date!.split('-').map(Number);
  const [hh, mm] = (time ?? '00:00').split(':').map(Number);
  return new Date(y!, m! - 1, dd!, hh!, mm!).getTime();
}

function depthOf(sync: SyncEngine, id: string): number {
  let n = 0;
  let cur = sync.byId(id);
  while (cur?.parent_id) {
    const p = sync.byId(cur.parent_id);
    if (!p || !isTaskBlock(p)) break;
    n++;
    cur = p;
  }
  return n;
}

/** 任务编辑：手机为底部面板、宽屏为居中卡片（只覆盖一部分，后面的列表透出来）。改动即时写回。 */
function TaskEditor({ sync, block, onClose, onOpen, onAddSubtask }: { sync: SyncEngine; block?: Block; onClose: () => void; onOpen: (id: string) => void; onAddSubtask: (parentId: string) => void }) {
  const d = block ? taskData(block) : emptyTask();
  const all = sync.blockMap();
  const subs = block ? subtasksOf(block.id, all) : [];
  const parent = block?.parent_id ? sync.byId(block.parent_id) : undefined;
  const save = (next: TaskData, title?: string) => { if (block) sync.update(block.id, { payload: taskToPayload(next, block.payload), title }); };
  const setItem = (i: number, patch: Partial<ProgressItem>) => save({ ...d, items: d.items.map((it, j) => (j === i ? { ...it, ...patch } : it)) });
  const progress = block ? taskProgress(block, all) : 0;
  const startAfterDue = d.startAt != null && d.dueAt != null && d.startAt > d.dueAt;

  return (
    <Popup open={!!block} onClose={onClose} kind="sheet" label="编辑任务">
      <div className="dialog-wrap">
        {block && (
          <div className="dialog wide popup-card" role="dialog" aria-modal="true" aria-label="编辑任务" data-testid="taskEditor">
            <div className="sheet-handle" />
            {parent && isTaskBlock(parent) && (
              <button className="link" style={{ padding: 0, marginBottom: 6, fontSize: 13 }} onClick={() => onOpen(parent.id)}>← {parent.title || '未命名任务'}</button>
            )}
            <input className="field" data-testid="taskTitleField" placeholder="任务标题" aria-label="任务标题" value={block.title} autoFocus={!block.title}
              onChange={(e) => sync.update(block.id, { title: e.target.value })} style={{ fontSize: 18, fontWeight: 650, height: 46 }} />
            <textarea className="field" data-testid="taskNotesField" placeholder="补充说明（可选）" aria-label="备注" value={d.notes} onChange={(e) => save({ ...d, notes: e.target.value })} style={{ marginTop: 10, minHeight: 64 }} />

            <div className="section-h">状态与优先级</div>
            <div className="form-grid">
              <label>状态</label>
              <div className="segmented" role="radiogroup" aria-label="状态">
                {(Object.keys(STATUS_LABELS) as TaskStatus[]).map((s) => (
                  <button key={s} role="radio" aria-checked={d.status === s} className={d.status === s ? 'on' : ''} onClick={() => save(withStatus(d, s))}>{STATUS_LABELS[s]}</button>
                ))}
              </div>
              <label>优先级</label>
              <div className="segmented" role="radiogroup" aria-label="优先级">
                {PRIORITY_LABELS.map((p, i) => (
                  <button key={p} role="radio" aria-checked={d.priority === i} className={d.priority === i ? 'on' : ''} onClick={() => save({ ...d, priority: i })}>{p}</button>
                ))}
              </div>
              <label>标记</label>
              <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                <button className={`pill ${d.flagged ? 'active' : ''}`} onClick={() => save({ ...d, flagged: !d.flagged })}>⚑ {d.flagged ? '取消旗标' : '标为今天（旗标）'}</button>
                <button className={`pill ${d.milestone ? 'active' : ''}`} title="在仪表盘里单独列出的关键节点" onClick={() => save({ ...d, milestone: !d.milestone })}>◆ 里程碑</button>
              </div>
            </div>

            <div className="section-h">时间</div>
            <div className="form-grid">
              <label>全天</label>
              <div><button className="switch" role="switch" aria-label="全天" aria-checked={d.allDay} onClick={() => save({ ...d, allDay: !d.allDay })} /></div>
              <label>开始</label>
              <div style={{ display: 'flex', gap: 6 }}>
                <input className="field" aria-label="开始" type={d.allDay ? 'date' : 'datetime-local'} value={toInput(d.startAt, d.allDay)} onChange={(e) => save({ ...d, startAt: fromInput(e.target.value) })} />
                {d.startAt != null && <button className="icon-btn" aria-label="清除开始时间" onClick={() => save({ ...d, startAt: null })}><Icons.close size={16} /></button>}
              </div>
              <label>截止</label>
              <div style={{ display: 'flex', gap: 6 }}>
                <input className="field" aria-label="截止" type={d.allDay ? 'date' : 'datetime-local'} value={toInput(d.dueAt, d.allDay)} onChange={(e) => save({ ...d, dueAt: fromInput(e.target.value) })} />
                {d.dueAt != null && <button className="icon-btn" aria-label="清除截止时间" onClick={() => save({ ...d, dueAt: null })}><Icons.close size={16} /></button>}
              </div>
              {d.status === 'done' && (
                <>
                  <label>完成</label>
                  <input className="field" data-testid="taskCompletedAt" aria-label="完成时间" type="datetime-local" value={toInput(d.completedAt, false)} onChange={(e) => save({ ...d, completedAt: fromInput(e.target.value) })} />
                </>
              )}
            </div>
            {startAfterDue && <p className="error">开始时间晚于截止时间，建议调整。</p>}

            <div className="section-h">进度组成 · {Math.round(progress * 100)}%</div>
            <div className="segmented" role="radiogroup" aria-label="进度方式" style={{ marginBottom: 8 }}>
              {(['weighted', 'equal', 'manual'] as const).map((m) => (
                <button key={m} role="radio" aria-checked={d.progressMode === m} className={d.progressMode === m ? 'on' : ''} onClick={() => save({ ...d, progressMode: m })}>{m === 'weighted' ? '加权' : m === 'equal' ? '均分' : '手动'}</button>
              ))}
            </div>
            {d.progressMode === 'manual' ? (
              <div className="checklist-row">
                <input type="range" data-testid="taskManualSlider" aria-label="手动进度" min={0} max={1} step={0.05} value={d.manualProgress} onChange={(e) => save({ ...d, manualProgress: Number(e.target.value) })} style={{ flex: 1 }} />
                <span className="hint" style={{ width: 40, textAlign: 'right' }}>{Math.round(d.manualProgress * 100)}%</span>
              </div>
            ) : (
              <div className="stack" style={{ gap: 6 }}>
                {d.items.filter((it) => it.kind !== 'subtask').map((it) => {
                  const i = d.items.indexOf(it);
                  return (
                    <div key={it.id} className="checklist-row">
                      {it.kind === 'check' ? (
                        <button className={`task-check ${it.done ? 'on' : ''}`} aria-label={it.done ? '标为未完成' : '标为完成'} onClick={() => setItem(i, { done: !it.done, completedAt: !it.done ? Date.now() : null })}>{it.done && <Icons.check size={14} strokeWidth={3} />}</button>
                      ) : (
                        <input className="field" aria-label="百分比" type="number" min={0} max={100} value={Math.round(it.percent * 100)} onChange={(e) => setItem(i, { percent: Math.max(0, Math.min(100, Number(e.target.value))) / 100 })} style={{ width: 70 }} />
                      )}
                      <input className="field" placeholder="进度项标题" aria-label="进度项标题" value={it.title} onChange={(e) => setItem(i, { title: e.target.value })} />
                      {d.progressMode === 'weighted' && (
                        <input className="field" type="number" min={0} step={0.5} aria-label="权重" title="权重" value={it.weight} onChange={(e) => setItem(i, { weight: Math.max(0, Number(e.target.value)) })} style={{ width: 64 }} />
                      )}
                      <button className="icon-btn" aria-label="删除进度项" onClick={() => save({ ...d, items: d.items.filter((_, j) => j !== i) })}><Icons.close size={16} /></button>
                    </div>
                  );
                })}
                <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                  <button className="pill" onClick={() => save({ ...d, items: [...d.items, { id: newId(), title: '', weight: 1, kind: 'check', done: false, percent: 0, subtaskId: null }] })}><Icons.plus size={14} /> 添加进度项（勾选项）</button>
                  <button className="pill" onClick={() => save({ ...d, items: [...d.items, { id: newId(), title: '', weight: 1, kind: 'percent', done: false, percent: 0, subtaskId: null }] })}><Icons.plus size={14} /> 部分完成项（百分比）</button>
                </div>
              </div>
            )}

            <div className="section-h">子任务</div>
            <div className="stack" style={{ gap: 2 }}>
              {subs.map((c) => {
                const cd = taskData(c);
                return (
                  <div key={c.id} className="list-row" style={{ minHeight: 40, padding: '4px 6px' }}>
                    <button className={`task-check ${cd.status === 'done' ? 'on' : ''}`} aria-label={cd.status === 'done' ? '标为未完成' : '标为完成'} onClick={() => toggleTask(sync, c)}>{cd.status === 'done' && <Icons.check size={14} strokeWidth={3} />}</button>
                    <span className={`title ${cd.status === 'done' ? 'done' : ''}`} style={{ fontWeight: 500 }}>{c.title || '未命名任务'}</span>
                    {d.progressMode === 'weighted' && (() => {
                      const idx = d.items.findIndex((it) => it.kind === 'subtask' && it.subtaskId === c.id);
                      const w = idx >= 0 ? d.items[idx]!.weight : 1;
                      return <input className="field" type="number" min={0} step={0.5} aria-label="子任务权重" title="权重" value={w} style={{ width: 64, height: 32 }} onChange={(e) => {
                        const weight = Math.max(0, Number(e.target.value));
                        const items = idx >= 0 ? d.items.map((it, j) => (j === idx ? { ...it, weight } : it)) : [...d.items, { id: newId(), title: c.title, weight, kind: 'subtask' as const, done: false, percent: 0, subtaskId: c.id }];
                        save({ ...d, items });
                      }} />;
                    })()}
                    <button className="icon-btn" aria-label="打开子任务" onClick={() => onOpen(c.id)}><Icons.back size={16} strokeWidth={2} /></button>
                  </div>
                );
              })}
              {depthOf(sync, block.id) + 1 < MAX_DEPTH ? (
                <button className="pill" data-testid="addSubtaskButton" style={{ alignSelf: 'flex-start' }} onClick={() => onAddSubtask(block.id)}><Icons.plus size={14} /> 添加子任务</button>
              ) : (
                <p className="hint">不能再往下拆分了（最多 5 层）</p>
              )}
            </div>
            <div className="form-grid" style={{ marginTop: 12 }}>
              <label>自动完成</label>
              <div className="stack" style={{ gap: 6 }}>
                <label style={{ display: 'flex', gap: 8, alignItems: 'center' }}><input type="checkbox" checked={d.autoCompleteParent} onChange={() => save({ ...d, autoCompleteParent: !d.autoCompleteParent })} /> 子项全部完成时自动完成此任务</label>
                <label style={{ display: 'flex', gap: 8, alignItems: 'center' }}><input type="checkbox" checked={d.autoCompleteChildren} onChange={() => save({ ...d, autoCompleteChildren: !d.autoCompleteChildren })} /> 完成此任务时一并完成子任务</label>
              </div>
            </div>

            <div className="dialog-actions">
              <button className="ghost danger" data-testid="taskTrashButton" onClick={() => { sync.delete(block.id); onClose(); }}><Icons.trash size={16} /> 移入回收站</button>
              <span style={{ flex: 1 }} />
              <button className="primary" onClick={onClose}>完成</button>
            </div>
          </div>
        )}
      </div>
    </Popup>
  );
}
