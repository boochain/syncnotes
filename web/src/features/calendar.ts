/**
 * 日历（kind = "calendar"）的只读解析：订阅、重要日、倒数日、日程。
 *
 * 载荷格式以原生客户端为准（docs/calendar.md，schema = 1）。日期是公历 YYYY-MM-DD，
 * 不转时间戳，避免时区把“那天”挪走。网页版只读，不写回日历块。
 */

import type { Block } from '../protocol/types';
import { isTaskBlock, taskData } from './tasks';

export type CalendarRole = 'event' | 'subscription' | 'important' | 'countdown';
export type BillingCycle = 'weekly' | 'monthly' | 'quarterly' | 'yearly' | 'custom' | 'once';

export interface Ymd {
  y: number;
  m: number;
  d: number;
}

export function isCalendarBlock(b: Block): boolean {
  return b.kind === 'calendar';
}

export function parseYmd(v: unknown): Ymd | null {
  if (typeof v !== 'string') return null;
  const m = /^(\d{4})-(\d{1,2})-(\d{1,2})/.exec(v.trim());
  if (!m) return null;
  const y = Number(m[1]);
  const mo = Number(m[2]);
  const d = Number(m[3]);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  return { y, m: mo, d };
}

export function ymdOf(date: Date): Ymd {
  return { y: date.getFullYear(), m: date.getMonth() + 1, d: date.getDate() };
}

export function fmtYmd(v: Ymd): string {
  return `${v.y}-${String(v.m).padStart(2, '0')}-${String(v.d).padStart(2, '0')}`;
}

const utc = (v: Ymd) => Date.UTC(v.y, v.m - 1, v.d);
export const cmp = (a: Ymd, b: Ymd) => utc(a) - utc(b);
export const daysBetween = (from: Ymd, to: Ymd) => Math.round((utc(to) - utc(from)) / 86_400_000);

export function addDays(v: Ymd, n: number): Ymd {
  const t = new Date(utc(v) + n * 86_400_000);
  return { y: t.getUTCFullYear(), m: t.getUTCMonth() + 1, d: t.getUTCDate() };
}

export function addMonths(v: Ymd, n: number): Ymd {
  const total = v.y * 12 + (v.m - 1) + n;
  const y = Math.floor(total / 12);
  const m = (total % 12) + 1;
  const last = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return { y, m, d: Math.min(v.d, last) };
}

export interface Billing {
  cycle: BillingCycle;
  interval: number;
  unit: 'day' | 'week' | 'month' | 'year';
  autoRenew: boolean;
  amount: number | null;
  currency: string;
  status: string;
  trialEnds: Ymd | null;
  lastPaid: Ymd | null;
}

export interface CalendarEntry {
  id: string;
  title: string;
  role: CalendarRole;
  start: Ymd;
  end: Ymd | null;
  startTime: string | null;
  yearly: boolean;
  countMode: 'both' | 'countdown' | 'countup';
  pinned: boolean;
  notes: string;
  billing: Billing | null;
}

function roleOf(v: unknown): CalendarRole {
  return v === 'subscription' || v === 'important' || v === 'countdown' ? v : 'event';
}

export function calendarEntry(b: Block): CalendarEntry | null {
  const p = b.payload;
  const start = parseYmd(p.start_date);
  if (!start) return null;
  const role = roleOf(p.role);
  const recur = p.recur && typeof p.recur === 'object' ? (p.recur as Record<string, unknown>) : {};
  const count = p.count && typeof p.count === 'object' ? (p.count as Record<string, unknown>) : {};
  const bl = p.billing && typeof p.billing === 'object' ? (p.billing as Record<string, unknown>) : null;
  const cycles: BillingCycle[] = ['weekly', 'monthly', 'quarterly', 'yearly', 'custom', 'once'];
  const billing: Billing | null = bl
    ? {
        cycle: cycles.includes(bl.cycle as BillingCycle) ? (bl.cycle as BillingCycle) : 'monthly',
        interval: typeof bl.interval === 'number' && bl.interval >= 1 ? Math.trunc(bl.interval) : 1,
        unit: bl.interval_unit === 'day' || bl.interval_unit === 'week' || bl.interval_unit === 'year' ? bl.interval_unit : 'month',
        autoRenew: bl.auto_renew === true,
        amount: typeof bl.amount === 'number' ? bl.amount : null,
        currency: typeof bl.currency === 'string' && bl.currency ? bl.currency : 'CNY',
        status: typeof bl.status === 'string' ? bl.status : 'active',
        trialEnds: parseYmd(bl.trial_ends),
        lastPaid: parseYmd(bl.last_paid),
      }
    : null;
  return {
    id: b.id,
    title: b.title || '未命名',
    role,
    start,
    end: parseYmd(p.end_date),
    startTime: typeof p.start_time === 'string' ? p.start_time : null,
    yearly: count.repeat_yearly === true || recur.freq === 'yearly',
    countMode: count.mode === 'countdown' || count.mode === 'countup' ? count.mode : 'both',
    pinned: p.pinned === true,
    notes: typeof p.notes === 'string' ? p.notes : '',
    billing,
  };
}

export function advanceBilling(b: Billing, start: Ymd, periods: number): Ymd {
  if (periods <= 0 || b.cycle === 'once') return start;
  const n = b.interval * periods;
  switch (b.cycle) {
    case 'weekly':
      return addDays(start, 7 * n);
    case 'monthly':
      return addMonths(start, n);
    case 'quarterly':
      return addMonths(start, 3 * n);
    case 'yearly':
      return addMonths(start, 12 * n);
    default:
      return b.unit === 'day' ? addDays(start, n) : b.unit === 'week' ? addDays(start, 7 * n) : b.unit === 'year' ? addMonths(start, 12 * n) : addMonths(start, n);
  }
}

/** 下次扣款日（与原生 nextBillingDate 一致的简化版）。暂停 / 取消 / 到期返回 null。 */
export function nextBilling(e: CalendarEntry, today: Ymd): Ymd | null {
  const b = e.billing;
  if (!b) return null;
  if (b.status === 'paused' || b.status === 'cancelled' || b.status === 'expired') return null;
  if (b.trialEnds && cmp(today, b.trialEnds) <= 0) return b.trialEnds;
  if (b.cycle === 'once' || !b.autoRenew) return cmp(e.start, today) >= 0 ? e.start : null;
  if (e.end && cmp(today, e.end) > 0) return null;
  for (let n = 0; n < 20000; n++) {
    const c = advanceBilling(b, e.start, n);
    if (cmp(c, today) >= 0 && (!b.lastPaid || cmp(c, b.lastPaid) > 0)) {
      return e.end && cmp(c, e.end) > 0 ? null : c;
    }
  }
  return null;
}

function nextAnniversary(start: Ymd, today: Ymd): Ymd {
  let c = { ...start };
  let k = 0;
  while (cmp(c, today) < 0 && k < 400) c = addMonths(start, 12 * ++k);
  return c;
}

/** 条目“下一次”的日期：订阅取下次扣款或到期日；按年重复的取下一个周年；其余取开始日。 */
export function nextDate(e: CalendarEntry, today: Ymd): Ymd | null {
  if (e.role === 'subscription') return nextBilling(e, today) ?? e.end;
  if (e.yearly) return nextAnniversary(e.start, today);
  return e.start;
}

export function countdownPhrase(today: Ymd, target: Ymd, mode: CalendarEntry['countMode'] = 'both'): string {
  const days = daysBetween(today, target);
  if (days === 0) return '就是今天';
  if (days > 0) return mode === 'countup' ? '已经 0 天' : `还有 ${days} 天`;
  return mode === 'countdown' ? `已过 ${-days} 天` : `已经 ${-days} 天`;
}

export const ROLE_LABELS: Record<CalendarRole, string> = {
  event: '日程',
  subscription: '订阅',
  important: '重要日',
  countdown: '倒数日',
};

export function cycleLabel(b: Billing): string {
  const n = b.interval;
  switch (b.cycle) {
    case 'weekly':
      return n === 1 ? '每周' : `每 ${n} 周`;
    case 'monthly':
      return n === 1 ? '单月' : `每 ${n} 个月`;
    case 'quarterly':
      return n === 1 ? '单季度' : `每 ${n} 个季度`;
    case 'yearly':
      return n === 1 ? '单年' : `每 ${n} 年`;
    case 'once':
      return '一次性';
    default:
      return `每 ${n} ${b.unit === 'day' ? '天' : b.unit === 'week' ? '周' : b.unit === 'year' ? '年' : '个月'}`;
  }
}

export interface AgendaRow {
  id: string;
  title: string;
  date: Ymd;
  source: 'calendar' | 'task';
  role: CalendarRole | null;
  subtitle: string;
  pinned: boolean;
}

/** 未来 [horizon] 天内的日程 + 带日期的未完成任务（任务只读叠加，与原生日历一致）。 */
export function agenda(blocks: Iterable<Block>, today: Ymd, horizon = 60): AgendaRow[] {
  const out: AgendaRow[] = [];
  const limit = addDays(today, horizon);
  for (const b of blocks) {
    if (b.deleted || b.deleted_at != null) continue;
    if (isCalendarBlock(b)) {
      const e = calendarEntry(b);
      if (!e) continue;
      const d = nextDate(e, today);
      if (!d) continue;
      const span = e.end && e.role === 'event' ? e.end : d;
      if (cmp(span, today) < 0 || cmp(d, limit) > 0) continue;
      let sub = ROLE_LABELS[e.role];
      if (e.billing) sub += ` · ${cycleLabel(e.billing)}${e.billing.autoRenew ? ' · 自动续费' : ''}`;
      if (e.role !== 'event') sub += ` · ${countdownPhrase(today, d, e.countMode)}`;
      out.push({ id: e.id, title: e.title, date: d, source: 'calendar', role: e.role, subtitle: sub, pinned: e.pinned });
    } else if (isTaskBlock(b)) {
      const t = taskData(b);
      if (t.status === 'done' || t.status === 'cancelled') continue;
      const ms = t.dueAt ?? t.startAt;
      if (ms == null) continue;
      const d = ymdOf(new Date(ms));
      if (cmp(d, limit) > 0) continue;
      const overdue = cmp(d, today) < 0;
      out.push({
        id: b.id,
        title: b.title || '任务',
        date: overdue ? today : d,
        source: 'task',
        role: null,
        subtitle: overdue ? `任务 · 已逾期 ${daysBetween(d, today)} 天` : '任务',
        pinned: false,
      });
    }
  }
  return out.sort((a, b) => cmp(a.date, b.date) || Number(b.pinned) - Number(a.pinned) || a.title.localeCompare(b.title));
}

// ------------------------------------------------------------------ editing (v0.8.3)

export type RecurFreq = 'none' | 'daily' | 'weekly' | 'monthly' | 'yearly';
export type SubscriptionStatus = 'active' | 'trial' | 'paused' | 'cancelled' | 'expired' | 'pending';

/** 编辑用的完整条目（字段与 App CalendarItem 一一对应）。 */
export interface CalendarDraft {
  title: string;
  role: CalendarRole;
  allDay: boolean;
  startDate: string; // YYYY-MM-DD
  endDate: string; // '' = 无
  startTime: string; // HH:MM
  endTime: string;
  timezone: string;
  notes: string;
  color: string;
  pinned: boolean;
  category: string;
  reminders: number[];
  recur: { freq: RecurFreq; interval: number; until: string };
  billing: {
    cycle: BillingCycle;
    interval: number;
    intervalUnit: 'day' | 'week' | 'month' | 'year';
    autoRenew: boolean;
    amount: string;
    currency: string;
    status: SubscriptionStatus;
    trialEnds: string;
    lastPaid: string;
    url: string;
  };
  count: { mode: 'both' | 'countdown' | 'countup'; repeatYearly: boolean; showAge: boolean };
}

const KNOWN = new Set(['schema', 'role', 'all_day', 'start_date', 'end_date', 'start_time', 'end_time', 'timezone', 'notes', 'color', 'pinned', 'category', 'reminders', 'recur', 'billing', 'count']);
const obj = (v: unknown) => (v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : {});
const str = (v: unknown, d = '') => (typeof v === 'string' ? v : d);

export function newCalendarDraft(role: CalendarRole, date: Ymd): CalendarDraft {
  return {
    title: '',
    role,
    allDay: true,
    startDate: fmtYmd(date),
    endDate: '',
    startTime: '09:00',
    endTime: '',
    timezone: 'Asia/Shanghai',
    notes: '',
    color: '',
    pinned: false,
    category: '',
    reminders: [0, 1, 7],
    recur: { freq: role === 'important' ? 'yearly' : 'none', interval: 1, until: '' },
    billing: { cycle: 'monthly', interval: 1, intervalUnit: 'month', autoRenew: true, amount: '', currency: 'CNY', status: 'active', trialEnds: '', lastPaid: '', url: '' },
    count: { mode: 'both', repeatYearly: role === 'important', showAge: false },
  };
}

export function draftFromBlock(b: Block): CalendarDraft {
  const p = b.payload;
  const start = parseYmd(p.start_date) ?? ymdOf(new Date());
  const d = newCalendarDraft(roleOf(p.role), start);
  const rec = obj(p.recur);
  const bl = obj(p.billing);
  const cnt = obj(p.count);
  const startTime = str(p.start_time);
  const cycles: BillingCycle[] = ['weekly', 'monthly', 'quarterly', 'yearly', 'custom', 'once'];
  const statuses: SubscriptionStatus[] = ['active', 'trial', 'paused', 'cancelled', 'expired', 'pending'];
  return {
    ...d,
    title: b.title,
    allDay: p.all_day !== false && !startTime,
    endDate: parseYmd(p.end_date) ? fmtYmd(parseYmd(p.end_date)!) : '',
    startTime: startTime || '09:00',
    endTime: str(p.end_time),
    timezone: str(p.timezone).trim() || 'Asia/Shanghai',
    notes: str(p.notes),
    color: str(p.color),
    pinned: p.pinned === true,
    category: str(p.category),
    reminders: Array.isArray(p.reminders) ? p.reminders.map(Number).filter((n) => Number.isInteger(n) && n >= 0 && n <= 365) : p.reminders == null ? [0, 1, 7] : [],
    recur: {
      freq: ['daily', 'weekly', 'monthly', 'yearly'].includes(String(rec.freq)) ? (rec.freq as RecurFreq) : 'none',
      interval: typeof rec.interval === 'number' && rec.interval >= 1 ? Math.trunc(rec.interval) : 1,
      until: parseYmd(rec.until) ? fmtYmd(parseYmd(rec.until)!) : '',
    },
    billing: {
      cycle: cycles.includes(bl.cycle as BillingCycle) ? (bl.cycle as BillingCycle) : 'monthly',
      interval: typeof bl.interval === 'number' && bl.interval >= 1 ? Math.trunc(bl.interval) : 1,
      intervalUnit: bl.interval_unit === 'day' || bl.interval_unit === 'week' || bl.interval_unit === 'year' ? bl.interval_unit : 'month',
      autoRenew: bl.auto_renew !== false,
      amount: typeof bl.amount === 'number' ? String(bl.amount) : '',
      currency: str(bl.currency).trim().toUpperCase() || 'CNY',
      status: statuses.includes(bl.status as SubscriptionStatus) ? (bl.status as SubscriptionStatus) : 'active',
      trialEnds: parseYmd(bl.trial_ends) ? fmtYmd(parseYmd(bl.trial_ends)!) : '',
      lastPaid: parseYmd(bl.last_paid) ? fmtYmd(parseYmd(bl.last_paid)!) : '',
      url: str(bl.url),
    },
    count: {
      mode: cnt.mode === 'countdown' || cnt.mode === 'countup' ? cnt.mode : 'both',
      repeatYearly: cnt.repeat_yearly === true,
      showAge: cnt.show_age === true,
    },
  };
}

/** 与 App `CalendarItem.toPayload()` 同样的键与省略规则；未识别的键原样保留。 */
export function draftToPayload(d: CalendarDraft, existing: Record<string, unknown> = {}): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(existing)) if (!KNOWN.has(k)) out[k] = v;
  out.schema = 1;
  out.role = d.role;
  out.all_day = d.allDay;
  out.start_date = d.startDate;
  if (d.endDate && d.endDate >= d.startDate) out.end_date = d.endDate;
  if (!d.allDay && d.startTime) out.start_time = d.startTime;
  if (!d.allDay && d.endTime) out.end_time = d.endTime;
  out.timezone = d.timezone || 'Asia/Shanghai';
  if (d.notes) out.notes = d.notes;
  if (d.color) out.color = d.color;
  if (d.pinned) out.pinned = true;
  if (d.category) out.category = d.category;
  out.reminders = [...new Set(d.reminders)].sort((a, b) => a - b);
  if (d.recur.freq !== 'none') out.recur = { freq: d.recur.freq, interval: Math.max(1, d.recur.interval), ...(d.recur.until ? { until: d.recur.until } : {}) };
  if (d.role === 'subscription') {
    const b = d.billing;
    const amount = b.amount.trim() === '' ? null : Number(b.amount);
    out.billing = {
      cycle: b.cycle,
      interval: Math.max(1, b.interval),
      interval_unit: b.intervalUnit,
      auto_renew: b.autoRenew,
      ...(amount != null && Number.isFinite(amount) ? { amount } : {}),
      currency: b.currency.trim().toUpperCase() || 'CNY',
      status: b.status,
      ...(b.trialEnds ? { trial_ends: b.trialEnds } : {}),
      ...(b.lastPaid ? { last_paid: b.lastPaid } : {}),
      ...(b.url ? { url: b.url } : {}),
    };
  }
  if (d.role === 'countdown' || d.role === 'important') out.count = { mode: d.count.mode, repeat_yearly: d.count.repeatYearly, show_age: d.count.showAge };
  return out;
}

/** 某天是否有这个条目（月历圆点）：按 nextDate/重复规则近似判断。 */
export function occursOn(e: CalendarEntry, day: Ymd, recurFreq: RecurFreq = 'none'): boolean {
  if (cmp(day, e.start) < 0) return false;
  if (e.end && e.role === 'event' && cmp(day, e.end) <= 0) return true;
  if (cmp(day, e.start) === 0) return true;
  if (e.billing && e.role === 'subscription') {
    const n = nextBilling(e, day);
    return !!n && cmp(n, day) === 0;
  }
  if (e.yearly || recurFreq === 'yearly') return day.m === e.start.m && day.d === e.start.d;
  if (recurFreq === 'monthly') return day.d === e.start.d;
  if (recurFreq === 'weekly') return daysBetween(e.start, day) % 7 === 0;
  if (recurFreq === 'daily') return true;
  return false;
}
