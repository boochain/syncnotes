export type BlockKind = 'message' | 'note' | 'file' | 'folder' | 'page' | 'text' | 'task' | 'calendar' | 'unknown' | string;
export type ViewedMode = 'per_device' | 'global';
export type ConnState = 'offline' | 'connecting' | 'online' | 'authError';

export interface HealthResponse {
  status: string;
  version: string;
  protocol?: number;
  features?: string[];
  trash_retention_days?: number;
  seal_pub?: string;
}

export interface AuthResponse {
  token: string;
  user_id: string;
  username: string;
  recovery_code?: string | null;
  has_recovery_code?: boolean;
  must_change_password?: boolean;
}

export interface Block {
  id: string;
  kind: BlockKind;
  title: string;
  payload: Record<string, unknown>;
  parent_id: string | null;
  viewed_mode: ViewedMode;
  viewed_global: boolean;
  created_at: number;
  updated_at: number;
  created_by: string;
  deleted: boolean;
  deleted_at: number | null;
  deleted_by: string | null;
  seq: number;
  viewed_local: boolean;
  pending: boolean;
}

export function asInt(v: unknown): number {
  if (typeof v === 'number' && Number.isFinite(v)) return Math.trunc(v);
  if (typeof v === 'string' && v.trim()) {
    const n = Number(v);
    if (Number.isFinite(n)) return Math.trunc(n);
  }
  return 0;
}

export function asString(v: unknown, fallback = ''): string {
  return typeof v === 'string' ? v : fallback;
}

export function blockKindFrom(s: unknown): BlockKind {
  if (s === 'message' || s === 'note' || s === 'file' || s === 'folder' || s === 'page' || s === 'text') return s;
  if (typeof s === 'string' && s) return s;
  return 'unknown';
}

export function viewedModeFrom(s: unknown): ViewedMode {
  return s === 'global' ? 'global' : 'per_device';
}

export function blockFromServer(j: Record<string, unknown>, viewedLocal = false): Block {
  const payload =
    j.payload && typeof j.payload === 'object' && !Array.isArray(j.payload)
      ? { ...(j.payload as Record<string, unknown>) }
      : {};
  return {
    id: asString(j.id),
    kind: blockKindFrom(j.kind),
    title: asString(j.title),
    payload,
    parent_id: j.parent_id == null ? null : asString(j.parent_id),
    viewed_mode: viewedModeFrom(j.viewed_mode),
    viewed_global: j.viewed_global === true,
    created_at: asInt(j.created_at),
    updated_at: asInt(j.updated_at),
    created_by: asString(j.created_by),
    deleted: j.deleted === true,
    deleted_at: j.deleted_at == null ? null : asInt(j.deleted_at),
    deleted_by: j.deleted_by == null ? null : asString(j.deleted_by),
    seq: asInt(j.seq),
    viewed_local: viewedLocal,
    pending: false,
  };
}

export function inTrash(b: Block): boolean {
  return b.deleted_at != null && !b.deleted;
}

export function isViewed(b: Block): boolean {
  return b.viewed_mode === 'global' ? b.viewed_global : b.viewed_local;
}

/** 收件箱条目：不含页面内部的内容块；日历条目只在「日历」里显示（与原生客户端一致）。 */
export function isInboxItem(b: Block): boolean {
  return b.kind !== 'text' && b.kind !== 'calendar';
}

export function toUpsertMessage(b: Block): Record<string, unknown> {
  return {
    type: 'upsert_block',
    id: b.id,
    kind: b.kind,
    title: b.title,
    payload: b.payload,
    parent_id: b.parent_id,
    viewed_mode: b.viewed_mode,
    client_updated_at: b.updated_at,
    deleted: b.deleted,
    deleted_at: b.deleted_at,
  };
}

export function copyBlock(b: Block, patch: Partial<Block> & { clear_parent?: boolean; clear_deleted_at?: boolean }): Block {
  return {
    ...b,
    ...patch,
    parent_id: patch.clear_parent ? null : (patch.parent_id !== undefined ? patch.parent_id : b.parent_id),
    deleted_at: patch.clear_deleted_at ? null : (patch.deleted_at !== undefined ? patch.deleted_at : b.deleted_at),
    deleted_by: patch.clear_deleted_at ? null : (patch.deleted_by !== undefined ? patch.deleted_by : b.deleted_by),
    payload: patch.payload ? { ...patch.payload } : b.payload,
  };
}

export function newId(): string {
  return crypto.randomUUID();
}

export function nowMs(): number {
  return Date.now();
}

/** 与 App `stickyColorOptions` 完全一致（键、颜色、优先级），两端写入的 sticky_color 才能互通。 */
export const STICKY_COLORS = [
  { key: 'red', label: '紧急', tag: '紧急', color: '#ef4444', priority: 5 },
  { key: 'amber', label: '重要', tag: '重要', color: '#f59e0b', priority: 4 },
  { key: 'blue', label: '待办', tag: '待办', color: '#3b82f6', priority: 3 },
  { key: 'purple', label: '灵感', tag: '灵感', color: '#a855f7', priority: 2 },
  { key: 'green', label: '备忘', tag: '备忘', color: '#10b981', priority: 1 },
  { key: 'default', label: '默认', tag: '', color: null as string | null, priority: 0 },
] as const;

export type StickyColorKey = (typeof STICKY_COLORS)[number]['key'];

/** v0.8.0–0.8.2 网页版曾写入的旧键，读取时映射到 App 的键。 */
const LEGACY_STICKY: Record<string, StickyColorKey> = { urgent: 'red', important: 'amber', todo: 'blue', idea: 'purple', memo: 'green' };

export function stickyColorOf(b: Block) {
  const raw = asString(b.payload.sticky_color, 'default');
  const key = LEGACY_STICKY[raw] ?? raw;
  return STICKY_COLORS.find((c) => c.key === key) ?? STICKY_COLORS[STICKY_COLORS.length - 1]!;
}

export function blockPriority(b: Block): number {
  const explicit = b.payload.priority;
  if (typeof explicit === 'number' && Number.isFinite(explicit)) return explicit;
  return stickyColorOf(b).priority;
}

export function isCompleted(b: Block): boolean {
  return b.payload.completed === true;
}

export function shortTitle(text: string, max = 40): string {
  const first = text.trim().split('\n')[0] ?? '';
  const chars = [...first];
  return chars.length > max ? `${chars.slice(0, max).join('')}…` : first;
}

/** 页面内容块类型：与 App `DocType` 的线上名称完全一致（v0.8.3 起不再写 heading1/2/3）。 */
export const DOC_TYPES = ['paragraph', 'h1', 'h2', 'h3', 'bullet', 'numbered', 'todo', 'toggle', 'quote', 'callout', 'code', 'divider', 'image'] as const;

export type DocType = (typeof DOC_TYPES)[number];

/** v0.8.2 及更早的网页版写过的旧名称，读取时映射到 App 名称。 */
const LEGACY_DOC_TYPES: Record<string, DocType> = { heading1: 'h1', heading2: 'h2', heading3: 'h3' };

export function docTypeOf(b: Block): DocType {
  const t = asString(b.payload.type, 'paragraph');
  if ((DOC_TYPES as readonly string[]).includes(t)) return t as DocType;
  return LEGACY_DOC_TYPES[t] ?? 'paragraph';
}

export function orderOf(b: Block): number {
  const o = b.payload.order;
  if (typeof o === 'number' && Number.isFinite(o)) return o;
  return b.created_at;
}

export function docText(b: Block): string {
  return asString(b.payload.text);
}
