import { useEffect, useState } from 'react';
import type { SyncEngine } from '../sync/engine';
import { Icons } from '../ui/icons';
import { Popup } from '../ui/presence';
import { askConfirm } from '../ui/dialog';
import {
  ROLE_LABELS,
  addMonths,
  agenda,
  calendarEntry,
  countdownPhrase,
  cycleLabel,
  draftFromBlock,
  draftToPayload,
  fmtYmd,
  isCalendarBlock,
  newCalendarDraft,
  nextBilling,
  nextDate,
  occursOn,
  ymdOf,
  type CalendarDraft,
  type CalendarEntry,
  type CalendarRole,
  type RecurFreq,
  type Ymd,
} from '../features/calendar';
import { isTaskBlock, taskData } from '../features/tasks';
import type { Block } from '../protocol/types';
import { PageHead } from './PageHead';

type Tab = 'month' | 'agenda' | 'subscription' | 'countdown';

const ROLE_COLORS: Record<CalendarRole, string> = {
  event: '#0A84FF',
  subscription: '#FF9F0A',
  important: '#FF453A',
  countdown: '#BF5AF2',
};
const NAMED_COLORS: Record<string, string> = { blue: '#0A84FF', orange: '#FF9F0A', red: '#FF453A', purple: '#BF5AF2', green: '#30D158', pink: '#FF375F' };
const colorOf = (b: Block | undefined, role: CalendarRole) => (b && typeof b.payload.color === 'string' && NAMED_COLORS[b.payload.color]) || ROLE_COLORS[role];

const STATUS_LABELS: Record<string, string> = {
  active: '使用中',
  trial: '试用中',
  paused: '已暂停',
  cancelled: '已取消',
  expired: '已到期',
  pending: '待续',
};
const ROLE_HINTS: Record<CalendarRole, string> = {
  event: '一次或重复的日程',
  subscription: '会员、订阅、定期扣费',
  important: '生日、纪念日（每年重复）',
  countdown: '出发、考试、截止日期',
};

/**
 * 日历（SyncNotes 自己的日历，不读写系统日历）：月 / 议程 / 订阅 / 倒数日，
 * 可新建、编辑、删除日程、订阅、重要日和倒数日（字段与 App 相同）。
 */
export function CalendarPage({ sync, tick, focus, onClose }: { sync: SyncEngine; tick: number; focus?: string; onClose: () => void }) {
  const [tab, setTab] = useState<Tab>('month');
  const [month, setMonth] = useState<Ymd>(() => { const t = ymdOf(new Date()); return { y: t.y, m: t.m, d: 1 }; });
  const [selected, setSelected] = useState<Ymd>(() => ymdOf(new Date()));
  const [editing, setEditing] = useState<{ id: string | null; draft: CalendarDraft } | null>(null);
  const [addMenu, setAddMenu] = useState<{ x: number; y: number } | null>(null);
  const [, setT] = useState(0);
  useEffect(() => sync.subscribe(() => setT((n) => n + 1)), [sync]);
  useEffect(() => {
    if (!focus) return;
    const b = sync.byId(focus);
    if (b && isCalendarBlock(b)) setEditing({ id: b.id, draft: draftFromBlock(b) });
  }, [focus, sync]);
  void tick;

  const today = ymdOf(new Date());
  const blocks = sync.visible();
  const calBlocks = blocks.filter(isCalendarBlock);
  const entries = calBlocks.map(calendarEntry).filter((e): e is CalendarEntry => e != null);
  const rows = agenda(blocks, today, 60);
  const subs = entries.filter((e) => e.role === 'subscription');
  const counts = entries.filter((e) => e.role === 'countdown' || e.role === 'important');
  const monthly = subs.reduce((sum, e) => sum + monthlyCost(e), 0);
  const freqOf = (id: string): RecurFreq => {
    const r = sync.byId(id)?.payload.recur as Record<string, unknown> | undefined;
    return (r?.freq as RecurFreq) ?? 'none';
  };
  const onDay = (day: Ymd) => entries.filter((e) => occursOn(e, day, freqOf(e.id)));
  const tasksOn = (day: Ymd) => blocks.filter((b) => {
    if (!isTaskBlock(b)) return false;
    const t = taskData(b);
    if (t.status === 'done' || t.status === 'cancelled' || t.dueAt == null) return false;
    const d = ymdOf(new Date(t.dueAt));
    return d.y === day.y && d.m === day.m && d.d === day.d;
  });

  const openEditor = (id: string) => { const b = sync.byId(id); if (b) setEditing({ id, draft: draftFromBlock(b) }); };
  const startNew = (role: CalendarRole, date: Ymd = selected) => setEditing({ id: null, draft: newCalendarDraft(role, date) });

  // 月历 6×7，周一开始
  const first = new Date(month.y, month.m - 1, 1);
  const lead = (first.getDay() + 6) % 7;
  const cells: Ymd[] = Array.from({ length: 42 }, (_, i) => ymdOf(new Date(month.y, month.m - 1, 1 - lead + i)));
  const same = (a: Ymd, b: Ymd) => a.y === b.y && a.m === b.m && a.d === b.d;
  const dayItems = onDay(selected);
  const dayTasks = tasksOn(selected);

  return (
    <section className="page" aria-label="日历">
      <PageHead title="日历" onBack={onClose}>
        <button className="primary" style={{ height: 34 }} data-testid="calendarAdd" onClick={(e) => { const r = e.currentTarget.getBoundingClientRect(); setAddMenu({ x: r.right, y: r.bottom }); }}><Icons.plus size={16} /> 新建</button>
      </PageHead>
      <div className="page-body">
        <div className="toolbar" style={{ padding: '4px 0 12px' }} role="tablist" aria-label="日历视图">
          {(['month', 'agenda', 'subscription', 'countdown'] as Tab[]).map((t) => (
            <button key={t} role="tab" aria-selected={tab === t} className={`pill ${tab === t ? 'active' : ''}`} onClick={() => setTab(t)}>
              {t === 'month' ? '月' : t === 'agenda' ? '议程' : t === 'subscription' ? `订阅 · ${subs.length}` : `倒数日 · ${counts.length}`}
            </button>
          ))}
        </div>

        {tab === 'month' && (
          <>
            <div style={{ display: 'flex', alignItems: 'center', gap: 4, marginBottom: 8 }}>
              <h3 style={{ margin: 0, flex: 1, fontSize: 18 }}>{month.y} 年 {month.m} 月</h3>
              <button className="icon-btn" aria-label="上个月" onClick={() => setMonth(addMonths(month, -1))}><Icons.back size={18} /></button>
              <button className="pill" onClick={() => { const t = ymdOf(new Date()); setMonth({ y: t.y, m: t.m, d: 1 }); setSelected(t); }}>回到今天</button>
              <button className="icon-btn" aria-label="下个月" onClick={() => setMonth(addMonths(month, 1))}><span style={{ display: 'inline-flex', transform: 'scaleX(-1)' }}><Icons.back size={18} /></span></button>
            </div>
            <div className="cal-month" role="grid" aria-label={`${month.y} 年 ${month.m} 月`}>
              {['一', '二', '三', '四', '五', '六', '日'].map((w) => <div key={w} className="dow">{w}</div>)}
              {cells.map((c) => {
                const items = onDay(c);
                const hasTask = tasksOn(c).length > 0;
                return (
                  <button key={fmtYmd(c)} role="gridcell" aria-selected={same(c, selected)} aria-label={`${c.m}月${c.d}日${items.length ? `，${items.length} 项` : ''}`}
                    className={`cal-cell ${c.m !== month.m ? 'other' : ''} ${same(c, today) ? 'today' : ''} ${same(c, selected) ? 'sel' : ''}`}
                    onClick={() => setSelected(c)} onDoubleClick={() => startNew('event', c)}>
                    <span className="n">{c.d}</span>
                    <span className="dots">
                      {items.slice(0, 3).map((e) => <span key={e.id} className="cal-dot" style={{ width: 5, height: 5, background: colorOf(sync.byId(e.id), e.role) }} />)}
                      {hasTask && <span className="cal-dot" style={{ width: 5, height: 5, background: '#30D158' }} />}
                    </span>
                  </button>
                );
              })}
            </div>
            <div style={{ display: 'flex', alignItems: 'center', marginBottom: 6 }}>
              <div className="section-h" style={{ flex: 1, margin: '4px' }}>{selected.m} 月 {selected.d} 日{same(selected, today) ? ' · 今天' : ''}</div>
              <button className="pill" onClick={() => startNew('event', selected)}><Icons.plus size={14} /> 在这天添加</button>
            </div>
            {dayItems.length === 0 && dayTasks.length === 0 && <div className="hint" style={{ padding: '8px 4px' }}>没有安排</div>}
            {dayItems.map((e) => (
              <div key={e.id} className="list-row" style={{ cursor: 'pointer' }} onClick={() => openEditor(e.id)}>
                <span className="cal-dot" style={{ background: colorOf(sync.byId(e.id), e.role) }} />
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div className="title">{e.pinned ? '📌 ' : ''}{e.title}</div>
                  <div className="hint">{ROLE_LABELS[e.role]}{e.startTime ? ` · ${e.startTime}` : ''}</div>
                </div>
              </div>
            ))}
            {dayTasks.map((b) => (
              <div key={b.id} className="list-row"><span className="cal-dot" style={{ background: '#30D158' }} /><div style={{ flex: 1, minWidth: 0 }}><div className="title">{b.title || '任务'}</div><div className="hint">任务截止</div></div></div>
            ))}
          </>
        )}

        {tab === 'agenda' && (
          <>
            {rows.length === 0 && <div className="empty">接下来两个月没有日程</div>}
            {rows.map((r) => (
              <div key={`${r.source}-${r.id}`} className="list-row" style={{ cursor: r.source === 'calendar' ? 'pointer' : undefined }} onClick={() => { if (r.source === 'calendar') openEditor(r.id); }}>
                <span className="cal-date">{r.date.m}/{r.date.d}</span>
                <span className="cal-dot" style={{ background: r.source === 'task' ? '#30D158' : colorOf(sync.byId(r.id), r.role ?? 'event') }} />
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div className="title">{r.pinned ? '📌 ' : ''}{r.title}</div>
                  <div className="hint">{r.subtitle}</div>
                </div>
              </div>
            ))}
          </>
        )}
        {tab === 'subscription' && (
          <>
            {subs.length > 0 && <p className="hint">每月折合约 {monthly.toFixed(2)} · 每年折合约 {(monthly * 12).toFixed(2)}（按各订阅自己的币种直接相加，仅供参考）</p>}
            {subs.length === 0 && <div className="empty">还没有订阅</div>}
            {subs.map((e) => {
              const next = nextBilling(e, today);
              const b = e.billing;
              return (
                <div key={e.id} className="list-row" style={{ cursor: 'pointer' }} onClick={() => openEditor(e.id)}>
                  <span className="cal-dot" style={{ background: colorOf(sync.byId(e.id), 'subscription') }} />
                  <div style={{ flex: 1, minWidth: 0 }}>
                    <div className="title">{e.title}</div>
                    <div className="hint">
                      {b ? `${cycleLabel(b)} · ${b.autoRenew ? '自动续费' : '不自动续费'} · ${STATUS_LABELS[b.status] ?? b.status}` : '订阅'}
                      {e.end ? ` · 结束 ${fmtYmd(e.end)}` : ''}
                    </div>
                  </div>
                  <div style={{ textAlign: 'right' }}>
                    {b?.amount != null && <div className="title" style={{ fontSize: 14 }}>{b.currency} {b.amount}</div>}
                    <div className="hint">{next ? `${fmtYmd(next)} · ${countdownPhrase(today, next)}` : '无下次扣款'}</div>
                  </div>
                </div>
              );
            })}
          </>
        )}
        {tab === 'countdown' && (
          <>
            {counts.length === 0 && <div className="empty">还没有倒数日</div>}
            {counts
              .map((e) => ({ e, d: nextDate(e, today) ?? e.start }))
              .sort((a, b) => Number(b.e.pinned) - Number(a.e.pinned) || fmtYmd(a.d).localeCompare(fmtYmd(b.d)))
              .map(({ e, d }) => (
                <div key={e.id} className="list-row" style={{ cursor: 'pointer' }} onClick={() => openEditor(e.id)}>
                  <span className="cal-dot" style={{ background: colorOf(sync.byId(e.id), e.role) }} />
                  <div style={{ flex: 1, minWidth: 0 }}>
                    <div className="title">{e.pinned ? '📌 ' : ''}{e.title}</div>
                    <div className="hint">{ROLE_LABELS[e.role]} · {fmtYmd(d)}{e.yearly ? ' · 每年' : ''}</div>
                  </div>
                  <b className="countdown">{countdownPhrase(today, d, e.countMode)}</b>
                </div>
              ))}
          </>
        )}
      </div>

      <Popup open={!!addMenu} onClose={() => setAddMenu(null)} kind="menu" label="新建" anchor={addMenu ?? undefined}>
        <div className="menu popup-card" role="menu" style={addMenu ? { right: Math.max(12, window.innerWidth - addMenu.x), top: addMenu.y + 6 } : undefined}>
          {(['event', 'subscription', 'important', 'countdown'] as CalendarRole[]).map((r) => (
            <button key={r} role="menuitem" className="side-item" style={{ height: 'auto', minHeight: 44, flexDirection: 'column', alignItems: 'flex-start', justifyContent: 'center', gap: 0 }} onClick={() => { setAddMenu(null); startNew(r); }}>
              <span><span className="cal-dot" style={{ display: 'inline-block', background: ROLE_COLORS[r], marginRight: 8 }} />{ROLE_LABELS[r]}</span>
              <small className="hint" style={{ fontSize: 12 }}>{ROLE_HINTS[r]}</small>
            </button>
          ))}
        </div>
      </Popup>

      <CalendarEditor
        state={editing}
        onChange={(draft) => setEditing((s) => (s ? { ...s, draft } : s))}
        onClose={() => setEditing(null)}
        onSave={() => {
          if (!editing) return;
          const d = editing.draft;
          if (!d.title.trim()) return;
          if (editing.id) {
            const b = sync.byId(editing.id);
            if (b) sync.update(b.id, { title: d.title.trim(), payload: draftToPayload(d, b.payload), viewedMode: 'global' });
          } else {
            sync.create({ kind: 'calendar', title: d.title.trim(), payload: draftToPayload(d), parentId: null, viewedMode: 'global' });
          }
          setEditing(null);
        }}
        onDelete={() => {
          if (!editing?.id) return;
          const id = editing.id;
          void askConfirm('移入回收站？', { danger: true, ok: '移入回收站' }).then((ok) => { if (ok) { sync.delete(id); setEditing(null); } });
        }}
      />
    </section>
  );
}

function CalendarEditor({ state, onChange, onClose, onSave, onDelete }: { state: { id: string | null; draft: CalendarDraft } | null; onChange: (d: CalendarDraft) => void; onClose: () => void; onSave: () => void; onDelete: () => void }) {
  const d = state?.draft;
  const set = (p: Partial<CalendarDraft>) => d && onChange({ ...d, ...p });
  return (
    <Popup open={!!state} onClose={onClose} kind="sheet" label="编辑日历条目">
      <div className="dialog-wrap">
        {d && (
          <form className="dialog wide popup-card" role="dialog" aria-modal="true" aria-label={state?.id ? `编辑${ROLE_LABELS[d.role]}` : `新建${ROLE_LABELS[d.role]}`} data-testid="calendarEditor" onSubmit={(e) => { e.preventDefault(); onSave(); }}>
            <div className="sheet-handle" />
            <h3>{state?.id ? '编辑' : '新建'}{ROLE_LABELS[d.role]}</h3>
            <div className="form-grid">
              <label>类型</label>
              <div className="segmented" role="radiogroup" aria-label="类型">
                {(['event', 'subscription', 'important', 'countdown'] as CalendarRole[]).map((r) => (
                  <button type="button" key={r} role="radio" aria-checked={d.role === r} className={d.role === r ? 'on' : ''} onClick={() => set({ role: r, count: { ...d.count, repeatYearly: r === 'important' ? true : d.count.repeatYearly } })}>{ROLE_LABELS[r]}</button>
                ))}
              </div>
              <label htmlFor="cal-title">标题</label>
              <input id="cal-title" className="field" data-testid="calendarTitle" value={d.title} autoFocus placeholder={d.role === 'subscription' ? '如 Netflix、Apple iCloud+' : '标题'} onChange={(e) => set({ title: e.target.value })} />
              <label htmlFor="cal-start">{d.role === 'subscription' ? '首次扣费 / 起始日' : '开始日期'}</label>
              <input id="cal-start" className="field" type="date" data-testid="calendarStart" value={d.startDate} onChange={(e) => set({ startDate: e.target.value })} />
              <label htmlFor="cal-end">{d.role === 'event' ? '结束日期（可选）' : '结束日（可选）'}</label>
              <div style={{ display: 'flex', gap: 6 }}>
                <input id="cal-end" className="field" type="date" data-testid="calendarEnd" value={d.endDate} min={d.startDate} onChange={(e) => set({ endDate: e.target.value })} />
                {d.endDate && <button type="button" className="icon-btn" aria-label="清除结束日" onClick={() => set({ endDate: '' })}><Icons.close size={16} /></button>}
              </div>
              {d.role === 'event' && (
                <>
                  <label>全天</label>
                  <div><button type="button" className="switch" role="switch" aria-label="全天" aria-checked={d.allDay} onClick={() => set({ allDay: !d.allDay })} /></div>
                  {!d.allDay && (
                    <>
                      <label>开始时刻</label>
                      <input className="field" type="time" aria-label="开始时刻" value={d.startTime} onChange={(e) => set({ startTime: e.target.value })} />
                      <label>结束时刻</label>
                      <input className="field" type="time" aria-label="结束时刻" value={d.endTime} onChange={(e) => set({ endTime: e.target.value })} />
                    </>
                  )}
                  <label>重复</label>
                  <select className="field" aria-label="重复" value={d.recur.freq} onChange={(e) => set({ recur: { ...d.recur, freq: e.target.value as RecurFreq } })}>
                    <option value="none">不重复</option><option value="daily">每天</option><option value="weekly">每周</option><option value="monthly">每月</option><option value="yearly">每年</option>
                  </select>
                </>
              )}
              {d.role === 'subscription' && (
                <>
                  <label htmlFor="cal-amount">金额</label>
                  <div style={{ display: 'flex', gap: 6 }}>
                    <input id="cal-amount" className="field" data-testid="calendarAmount" inputMode="decimal" value={d.billing.amount} placeholder="0" onChange={(e) => set({ billing: { ...d.billing, amount: e.target.value.replace(/[^0-9.]/g, '') } })} />
                    <input className="field" aria-label="币种" value={d.billing.currency} style={{ width: 84 }} onChange={(e) => set({ billing: { ...d.billing, currency: e.target.value.toUpperCase() } })} />
                  </div>
                  <label>周期</label>
                  <select className="field" aria-label="周期" value={d.billing.cycle} onChange={(e) => set({ billing: { ...d.billing, cycle: e.target.value as CalendarDraft['billing']['cycle'] } })}>
                    <option value="weekly">每周</option><option value="monthly">每月 / 单月</option><option value="quarterly">每季 / 单季</option><option value="yearly">每年 / 单年</option><option value="custom">自定义</option><option value="once">一次性</option>
                  </select>
                  {d.billing.cycle === 'custom' && (
                    <>
                      <label>间隔</label>
                      <div style={{ display: 'flex', gap: 6 }}>
                        <input className="field" type="number" min={1} aria-label="间隔" value={d.billing.interval} style={{ width: 90 }} onChange={(e) => set({ billing: { ...d.billing, interval: Math.max(1, Number(e.target.value) || 1) } })} />
                        <select className="field" aria-label="单位" value={d.billing.intervalUnit} onChange={(e) => set({ billing: { ...d.billing, intervalUnit: e.target.value as CalendarDraft['billing']['intervalUnit'] } })}>
                          <option value="day">天</option><option value="week">周</option><option value="month">月</option><option value="year">年</option>
                        </select>
                      </div>
                    </>
                  )}
                  <label>自动续费</label>
                  <div><button type="button" className="switch" role="switch" aria-label="自动续费" aria-checked={d.billing.autoRenew} onClick={() => set({ billing: { ...d.billing, autoRenew: !d.billing.autoRenew } })} /></div>
                  <label>状态</label>
                  <select className="field" aria-label="状态" value={d.billing.status} onChange={(e) => set({ billing: { ...d.billing, status: e.target.value as CalendarDraft['billing']['status'] } })}>
                    {Object.entries(STATUS_LABELS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
                  </select>
                  <label>试用结束日（可选）</label>
                  <input className="field" type="date" aria-label="试用结束日" value={d.billing.trialEnds} onChange={(e) => set({ billing: { ...d.billing, trialEnds: e.target.value } })} />
                  <label>管理页链接（可选）</label>
                  <input className="field" type="url" aria-label="管理页链接" value={d.billing.url} placeholder="https://" onChange={(e) => set({ billing: { ...d.billing, url: e.target.value } })} />
                </>
              )}
              {(d.role === 'countdown' || d.role === 'important') && (
                <>
                  <label>显示</label>
                  <div className="segmented" role="radiogroup" aria-label="显示方式">
                    {([['both', '还有 / 已过'], ['countdown', '倒数'], ['countup', '已过']] as const).map(([k, v]) => (
                      <button type="button" key={k} role="radio" aria-checked={d.count.mode === k} className={d.count.mode === k ? 'on' : ''} onClick={() => set({ count: { ...d.count, mode: k } })}>{v}</button>
                    ))}
                  </div>
                  <label>每年重复</label>
                  <div><button type="button" className="switch" role="switch" aria-label="每年重复" aria-checked={d.count.repeatYearly} onClick={() => set({ count: { ...d.count, repeatYearly: !d.count.repeatYearly } })} /></div>
                  <label>显示年龄 / 周年</label>
                  <div><button type="button" className="switch" role="switch" aria-label="显示年龄 / 周年" aria-checked={d.count.showAge} onClick={() => set({ count: { ...d.count, showAge: !d.count.showAge } })} /></div>
                </>
              )}
              <label>颜色</label>
              <div style={{ display: 'flex', gap: 6 }}>
                <button type="button" aria-label="默认颜色" className="icon-btn" style={{ minWidth: 26, height: 26, padding: 0, borderRadius: 13, background: ROLE_COLORS[d.role], outline: !d.color ? '2px solid var(--text)' : undefined, outlineOffset: 2 }} onClick={() => set({ color: '' })} />
                {Object.entries(NAMED_COLORS).map(([k, c]) => (
                  <button type="button" key={k} aria-label={k} className="icon-btn" style={{ minWidth: 26, height: 26, padding: 0, borderRadius: 13, background: c, outline: d.color === k ? '2px solid var(--text)' : undefined, outlineOffset: 2 }} onClick={() => set({ color: k })} />
                ))}
              </div>
              <label>图钉</label>
              <label style={{ display: 'flex', alignItems: 'center', gap: 8, color: 'var(--text)' }}><input type="checkbox" checked={d.pinned} onChange={() => set({ pinned: !d.pinned })} /> 在月历上用图针标出</label>
              <label htmlFor="cal-cat">分类</label>
              <input id="cal-cat" className="field" value={d.category} placeholder="娱乐、工作、生活…" onChange={(e) => set({ category: e.target.value })} />
              <label htmlFor="cal-notes">备注</label>
              <textarea id="cal-notes" className="field" value={d.notes} onChange={(e) => set({ notes: e.target.value })} style={{ minHeight: 60 }} />
            </div>
            <div className="dialog-actions">
              {state?.id && <button type="button" className="ghost danger" data-testid="calendarDelete" onClick={onDelete}><Icons.trash size={16} /> 移入回收站</button>}
              <span style={{ flex: 1 }} />
              <button type="button" className="ghost" onClick={onClose}>放弃</button>
              <button type="submit" className="primary" data-testid="calendarSave" disabled={!d.title.trim() || !d.startDate}>保存</button>
            </div>
          </form>
        )}
      </div>
    </Popup>
  );
}

function monthlyCost(e: CalendarEntry): number {
  const b = e.billing;
  if (!b || b.amount == null || !b.amount) return 0;
  if (b.status === 'paused' || b.status === 'cancelled' || b.status === 'expired') return 0;
  const n = b.interval;
  switch (b.cycle) {
    case 'monthly':
      return b.amount / n;
    case 'quarterly':
      return b.amount / (3 * n);
    case 'yearly':
      return b.amount / (12 * n);
    case 'weekly':
      return (b.amount * 52) / 12 / n;
    case 'once':
      return 0;
    default:
      return b.unit === 'day' ? (b.amount * 365.25) / 12 / n : b.unit === 'week' ? (b.amount * 52) / 12 / n : b.unit === 'year' ? b.amount / 12 / n : b.amount / n;
  }
}
