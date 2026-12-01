import { describe, expect, it } from 'vitest';
import { detectShortcut, docRows, filterCommands, orderAfter, coverKey, emojiIcon } from '../src/features/doc';
import { emptyTask, inTaskView, taskData, taskToPayload, withStatus } from '../src/features/tasks';
import { draftFromBlock, draftToPayload, newCalendarDraft } from '../src/features/calendar';
import { STICKY_COLORS, blockPriority, docTypeOf, stickyColorOf, type Block } from '../src/protocol/types';
import { migrateSettings } from '../src/store/session';
import { materialVars } from '../src/ui/glass';
import { containerTransformFrames, emphasized } from '../src/ui/motion';

let n = 0;
function blk(p: Partial<Block> & { payload?: Record<string, unknown> }): Block {
  n++;
  return {
    id: p.id ?? `b${n}`,
    kind: p.kind ?? 'text',
    title: p.title ?? '',
    payload: p.payload ?? {},
    parent_id: p.parent_id ?? null,
    viewed_mode: 'global',
    viewed_global: false,
    created_at: n,
    updated_at: n,
    created_by: 'd',
    deleted: false,
    deleted_at: null,
    deleted_by: null,
    seq: 0,
    viewed_local: false,
    pending: false,
  } as Block;
}

describe('doc model (App parity)', () => {
  it('reads legacy heading names as App names', () => {
    expect(docTypeOf(blk({ payload: { type: 'heading2' } }))).toBe('h2');
    expect(docTypeOf(blk({ payload: { type: 'h3' } }))).toBe('h3');
    expect(docTypeOf(blk({ payload: { type: 'callout' } }))).toBe('callout');
  });
  it('markdown shortcuts prefer the longest prefix', () => {
    expect(detectShortcut('## 标题')).toEqual(['h2', '标题']);
    expect(detectShortcut('>> 折叠')).toEqual(['toggle', '折叠']);
    expect(detectShortcut('[x] 完成')).toEqual(['todo_checked', '完成']);
    expect(detectShortcut('普通')).toBeNull();
  });
  it('slash commands match label or keyword prefix', () => {
    expect(filterCommands('h1').map((c) => c.label)).toEqual(['一级标题']);
    expect(filterCommands('标题').length).toBe(3);
    expect(filterCommands('ym')[0]!.special).toBe('page');
  });
  it('rows nest children, hide collapsed toggles, number lists', () => {
    const page = blk({ kind: 'page', id: 'P' });
    const a = blk({ id: 'a', parent_id: 'P', payload: { type: 'numbered', text: '一', order: 1 } });
    const b = blk({ id: 'b', parent_id: 'P', payload: { type: 'numbered', text: '二', order: 2 } });
    const c = blk({ id: 'c', parent_id: 'b', payload: { type: 'paragraph', text: '子', order: 1 } });
    const t = blk({ id: 't', parent_id: 'P', payload: { type: 'toggle', text: '折', order: 3, collapsed: true } });
    const h = blk({ id: 'h', parent_id: 't', payload: { type: 'paragraph', text: '藏', order: 1 } });
    const rows = docRows('P', [page, a, b, c, t, h]);
    expect(rows.map((r) => [r.block.id, r.depth, r.number])).toEqual([['a', 0, 1], ['b', 0, 2], ['c', 1, 0], ['t', 0, 0]]);
  });
  it('orders between siblings', () => {
    const s = [blk({ payload: { order: 1000 } }), blk({ payload: { order: 2000 } })];
    expect(orderAfter(s, s[0]!)).toBe(1500);
    expect(orderAfter(s, s[1]!)).toBe(3000);
    expect(orderAfter(s, null)).toBe(0);
  });
  it('maps covers and icons like the App', () => {
    expect(coverKey('ocean')).toBe('blue');
    expect(coverKey('graphite')).toBe('graphite');
    expect(emojiIcon('doc')).toBeNull();
    expect(emojiIcon('📌')).toBe('📌');
  });
});

describe('task writer', () => {
  it('round-trips through the App payload shape and keeps unknown keys', () => {
    const d = { ...emptyTask(), priority: 3, items: [{ id: 'i', title: 'x', weight: 2, kind: 'check' as const, done: true, percent: 0, subtaskId: null }] };
    const p = taskToPayload(withStatus(d, 'done', 42), { custom: 1 });
    expect(p).toMatchObject({ schema: 1, is_task: true, status: 'done', completed: true, completed_at: 42, priority: 3, custom: 1, progress_mode: 'weighted' });
    expect((p.progress_items as unknown[])[0]).toMatchObject({ id: 'i', kind: 'check', weight: 2, subtask_id: null });
    const back = taskData(blk({ kind: 'task', payload: p }));
    expect(back.status).toBe('done');
    const reopened = taskToPayload(withStatus(back, 'todo'), p);
    expect(reopened.completed).toBeUndefined();
    expect(reopened.completed_at).toBeNull();
  });
  it('smart views', () => {
    const now = new Date(2026, 11, 1, 12).getTime();
    const overdue = blk({ kind: 'task', payload: taskToPayload({ ...emptyTask(), dueAt: now - 3 * 86_400_000 }) });
    const ms = blk({ kind: 'task', payload: taskToPayload({ ...emptyTask(), milestone: true }) });
    const all = new Map([overdue, ms].map((b) => [b.id, b]));
    expect(inTaskView(overdue, 'overdue', all, now)).toBe(true);
    expect(inTaskView(overdue, 'today', all, now)).toBe(true);
    expect(inTaskView(ms, 'milestones', all, now)).toBe(true);
    expect(inTaskView(ms, 'overdue', all, now)).toBe(false);
  });
});

describe('calendar writer', () => {
  it('matches App CalendarItem.toPayload omissions', () => {
    const d = newCalendarDraft('subscription', { y: 2026, m: 12, d: 1 });
    d.title = 'Netflix';
    d.billing.amount = '15.5';
    const p = draftToPayload(d, { extra_key: 'x', end_date: 'old' });
    expect(p).toMatchObject({ schema: 1, role: 'subscription', all_day: true, start_date: '2026-12-01', timezone: 'Asia/Shanghai', extra_key: 'x', reminders: [0, 1, 7] });
    expect(p.end_date).toBeUndefined();
    expect(p.count).toBeUndefined();
    expect(p.billing).toMatchObject({ cycle: 'monthly', interval: 1, interval_unit: 'month', auto_renew: true, amount: 15.5, currency: 'CNY', status: 'active' });
    const back = draftFromBlock(blk({ kind: 'calendar', title: 'Netflix', payload: p }));
    expect(back.billing.amount).toBe('15.5');
    expect(back.role).toBe('subscription');
  });
  it('countdown keeps count spec; timed events keep times', () => {
    const c = newCalendarDraft('countdown', { y: 2027, m: 1, d: 5 });
    expect(draftToPayload(c).count).toEqual({ mode: 'both', repeat_yearly: false, show_age: false });
    const e = { ...newCalendarDraft('event', { y: 2027, m: 1, d: 5 }), allDay: false, startTime: '10:30', endTime: '11:00' };
    expect(draftToPayload(e)).toMatchObject({ all_day: false, start_time: '10:30', end_time: '11:00' });
  });
});

describe('settings + material', () => {
  it('migrates v0.8.2 settings', () => {
    const s = migrateSettings({ quality: 'high', refraction: 0.6, glassOpacity: 0.95 });
    expect(['standard', 'premium', 'minimal']).toContain(s.quality);
    expect(s.glassOpacity).toBeLessThanOrEqual(0.88);
    expect((s as unknown as Record<string, unknown>).refraction).toBeUndefined();
  });
  it('material alpha / blur follow the App formula', () => {
    expect(materialVars({ glassOpacity: 0.22, quality: 'standard', material: true })).toEqual({ alpha: 0.72, blur: 16 });
    expect(materialVars({ glassOpacity: 0.88, quality: 'premium', material: true })).toEqual({ alpha: 0.94, blur: 24 });
    expect(materialVars({ glassOpacity: 0.5, quality: 'minimal', material: true }).blur).toBe(0);
    expect(materialVars({ glassOpacity: 0.5, quality: 'standard', material: false })).toEqual({ alpha: 1, blur: 0 });
  });
});

describe('motion', () => {
  it('emphasized curve endpoints and monotonic', () => {
    expect(emphasized(0)).toBe(0);
    expect(emphasized(1)).toBe(1);
    expect(emphasized(0.5)).toBeGreaterThan(0.8);
  });
  it('container transform starts at the origin rect and ends at identity, transform/opacity only', () => {
    const f = containerTransformFrames({ left: 100, top: 200, width: 50, height: 20 }, { left: 0, top: 0, width: 500, height: 400 });
    const first = f.container[0]!;
    const last = f.container[f.container.length - 1]!;
    expect(String(first.transform)).toContain('translate');
    expect(String(last.transform)).toMatch(/translate3d\(0\.00px, 0\.00px, 0\) scale\(1(\.0+)?, 1(\.0+)?\)/);
    for (const k of f.container) for (const key of Object.keys(k)) expect(['offset', 'transform', 'opacity', 'borderRadius', 'easing', 'clipPath']).toContain(key);
  });
});

describe('sticky colors match the App keys', () => {
  const mk = (sticky_color?: string) => ({ id: 'x', kind: 'message', title: '', payload: sticky_color ? { sticky_color } : {}, parent_id: null, viewed_mode: 'per_device', viewed_global: false, created_at: 0, updated_at: 0, created_by: '', deleted: false, seq: 0 }) as unknown as Block;
  it('uses red/amber/blue/purple/green/default like stickyColorOptions', () => {
    expect(STICKY_COLORS.map((c) => c.key)).toEqual(['red', 'amber', 'blue', 'purple', 'green', 'default']);
    expect(stickyColorOf(mk('red')).tag).toBe('紧急');
    expect(stickyColorOf(mk()).key).toBe('default');
  });
  it('reads keys written by older web versions', () => {
    expect(stickyColorOf(mk('urgent')).key).toBe('red');
    expect(stickyColorOf(mk('memo')).key).toBe('green');
    expect(blockPriority(mk('important'))).toBe(4);
  });
});
