import { memo, useRef, useState, type PointerEvent as RPointerEvent } from 'react';
import { KindIcon } from '../ui/icons';
import { plainPreview } from '../ui/markdown';
import { formatSize } from '../store/transfers';
import type { SyncEngine } from '../sync/engine';
import type { FilterKind } from '../store/session';
import { blockPriority, isCompleted, isViewed, stickyColorOf, type Block } from '../protocol/types';
import { isTaskBlock, taskProgress } from '../features/tasks';
import { calendarEntry, ROLE_LABELS } from '../features/calendar';

/** 与 App 收件箱筛选一致：全部 / 消息 / 页面（页面 + Markdown 笔记）/ 文件（文件 + 文件夹）。 */
export const FILTERS: Array<{ key: FilterKind; label: string }> = [
  { key: 'all', label: '全部' },
  { key: 'msg', label: '消息' },
  { key: 'page', label: '页面' },
  { key: 'file', label: '文件' },
];

export function matchFilter(b: Block, f: FilterKind): boolean {
  if (f === 'all') return true;
  if (f === 'msg') return b.kind === 'message';
  if (f === 'page') return b.kind === 'page' || b.kind === 'note';
  return b.kind === 'file' || b.kind === 'folder';
}

export function kindLabel(k: string): string {
  return k === 'message' ? '消息' : k === 'note' ? '笔记' : k === 'file' ? '文件' : k === 'folder' ? '文件夹' : k === 'page' ? '笔记' : k === 'task' ? '任务' : k === 'calendar' ? '日历' : k;
}

export function compareInbox(a: Block, b: Block): number {
  const dp = (isCompleted(a) ? 1 : 0) - (isCompleted(b) ? 1 : 0);
  if (dp) return dp;
  const pr = blockPriority(b) - blockPriority(a);
  if (pr) return pr;
  return a.created_at - b.created_at;
}

export function matchQuery(b: Block, q: string): boolean {
  if (!q.trim()) return true;
  const s = q.trim().toLowerCase();
  return b.title.toLowerCase().includes(s) || JSON.stringify(b.payload).toLowerCase().includes(s);
}

export function previewOf(b: Block, sync: SyncEngine): string {
  if (b.kind === 'message') return String(b.payload.text ?? '');
  if (b.kind === 'note') return plainPreview(String(b.payload.markdown ?? ''), b.title);
  if (b.kind === 'file') return `${b.payload.name ?? b.title} · ${formatSize(Number(b.payload.size ?? 0))}`;
  if (b.kind === 'folder') return `${sync.childrenOf(b.id).length} 项`;
  if (b.kind === 'page') {
    const first = sync.childrenOf(b.id).find((c) => c.kind === 'text' && String(c.payload.text ?? '').trim());
    return first ? String(first.payload.text) : '空白笔记';
  }
  if (isTaskBlock(b)) return `任务 · 进度 ${Math.round(taskProgress(b, sync.blockMap()) * 100)}%`;
  if (b.kind === 'calendar') {
    const e = calendarEntry(b);
    return e ? `${ROLE_LABELS[e.role]} · ${String(b.payload.start_date ?? '')}` : '日历条目';
  }
  return '';
}

export function timeAgo(ms: number): string {
  const d = Date.now() - ms;
  if (d < 60_000) return '刚刚';
  if (d < 3_600_000) return `${Math.floor(d / 60_000)} 分钟前`;
  if (d < 86_400_000) return `${Math.floor(d / 3_600_000)} 小时前`;
  const dt = new Date(ms);
  return `${dt.getMonth() + 1}/${dt.getDate()}`;
}

/** 触屏长按 500ms = 右键菜单（与 App 长按一致）；长按后吞掉随后的 click。 */
export function useLongPress(onLong: (x: number, y: number) => void) {
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const start = useRef<{ x: number; y: number } | null>(null);
  const fired = useRef(false);
  const clear = () => {
    if (timer.current) clearTimeout(timer.current);
    timer.current = null;
  };
  return {
    onPointerDown(e: RPointerEvent) {
      fired.current = false;
      if (e.pointerType !== 'touch') return;
      start.current = { x: e.clientX, y: e.clientY };
      clear();
      timer.current = setTimeout(() => {
        fired.current = true;
        navigator.vibrate?.(10);
        onLong(start.current!.x, start.current!.y);
      }, 500);
    },
    onPointerMove(e: RPointerEvent) {
      if (start.current && Math.hypot(e.clientX - start.current.x, e.clientY - start.current.y) > 8) clear();
    },
    onPointerUp: clear,
    onPointerCancel: clear,
    /** click 处理里先问一下：刚刚是不是长按 */
    consumed() {
      const f = fired.current;
      fired.current = false;
      return f;
    },
  };
}

type CardProps = {
  block: Block;
  preview: string;
  progress: number | null;
  onOpen: (id: string) => void;
  onCtx: (id: string, x: number, y: number) => void;
};

/**
 * 收件箱卡片。memo：只有这张卡片对应的块（引擎里块是不可变替换）或预览变了才重绘，
 * 同步时其它卡片不动——长列表保持 120fps 的关键之一。
 */
export const Card = memo(function Card({ block, preview, progress, onOpen, onCtx }: CardProps) {
  const color = stickyColorOf(block);
  const done = isCompleted(block);
  const unread = !isViewed(block) && !done;
  const lp = useLongPress((x, y) => onCtx(block.id, x, y));
  return (
    <article
      className="card"
      data-id={block.id}
      tabIndex={0}
      onClick={() => { if (!lp.consumed()) onOpen(block.id); }}
      onKeyDown={(e) => { if (e.key === 'Enter') onOpen(block.id); }}
      onContextMenu={(e) => { e.preventDefault(); e.stopPropagation(); onCtx(block.id, e.clientX, e.clientY); }}
      onPointerDown={lp.onPointerDown}
      onPointerMove={lp.onPointerMove}
      onPointerUp={lp.onPointerUp}
      onPointerCancel={lp.onPointerCancel}
      style={{ borderColor: color.color ? `${color.color}66` : undefined }}
    >
      <div className="card-head">
        <span className="kind-dot" style={{ background: color.color ?? 'var(--fill2)', color: color.color ? '#111' : 'var(--text2)' }}><KindIcon kind={block.kind} /></span>
        <div className={`title ${done ? 'done' : ''}`}>{block.title || kindLabel(block.kind)}</div>
        {unread && <span className="unread" aria-label="未读" />}
      </div>
      {preview && <div className="preview">{preview}</div>}
      <div className="meta">
        {color.tag && !done && <span className="tag" style={{ color: color.color ?? undefined, background: `${color.color}22` }}>{color.tag}</span>}
        {done && <span className="tag" style={{ color: 'var(--success)', background: 'color-mix(in srgb, var(--success) 18%, transparent)' }}>已完成</span>}
        {progress != null && <span>{Math.round(progress * 100)}%</span>}
        <span>{timeAgo(block.updated_at)}</span>
      </div>
    </article>
  );
});

export function posOf(b: Block, i: number) {
  const x = Number(b.payload.sticky_x);
  const y = Number(b.payload.sticky_y);
  if (Number.isFinite(x) && Number.isFinite(y)) return { x, y };
  return { x: 16 + (i % 3) * 250, y: 8 + Math.floor(i / 3) * 180 };
}

export function arrange(sync: SyncEngine, items: Block[]) {
  items.forEach((b, i) => {
    sync.update(b.id, { payload: { ...b.payload, sticky_x: 16 + (i % 3) * 250, sticky_y: 8 + Math.floor(i / 3) * 180, sticky_z: i + 1 } });
  });
}

/** 画布视图：拖动时只改 transform（合成层），松手才写入位置。 */
export function Canvas({ items, sync, onOpen, onCtx }: { items: Block[]; sync: SyncEngine; onOpen: (id: string) => void; onCtx: (id: string, x: number, y: number) => void }) {
  const [drag, setDrag] = useState<{ id: string; dx: number; dy: number; z: number } | null>(null);
  const maxZ = items.reduce((m, b) => Math.max(m, Number(b.payload.sticky_z ?? 0)), 0);
  return (
    <div className="canvas" style={{ height: Math.max(640, ...items.map((b, i) => posOf(b, i).y + 200)) }}>
      {items.map((b, i) => {
        const p = posOf(b, i);
        const d = drag?.id === b.id ? drag : null;
        const color = stickyColorOf(b);
        return (
          <article
            key={b.id}
            className={`sticky ${d ? 'dragging' : ''}`}
            style={{ left: p.x, top: p.y, zIndex: d ? undefined : Number(b.payload.sticky_z ?? i), transform: d ? `translate3d(${d.dx}px, ${d.dy}px, 0)` : undefined, borderColor: color.color ? `${color.color}66` : undefined }}
            onContextMenu={(e) => { e.preventDefault(); e.stopPropagation(); onCtx(b.id, e.clientX, e.clientY); }}
            onPointerDown={(e) => {
              if (e.button !== 0) return;
              const start = { x: e.clientX, y: e.clientY };
              let moved = false;
              const el = e.currentTarget;
              el.setPointerCapture?.(e.pointerId);
              const longTimer = e.pointerType === 'touch' ? setTimeout(() => { if (!moved) { cleanup(); onCtx(b.id, start.x, start.y); } }, 500) : null;
              const onMove = (ev: PointerEvent) => {
                const dx = ev.clientX - start.x;
                const dy = ev.clientY - start.y;
                if (!moved && Math.hypot(dx, dy) > 4) moved = true;
                if (moved) setDrag({ id: b.id, dx: Math.max(-p.x, dx), dy: Math.max(-p.y, dy), z: maxZ + 1 });
              };
              const cleanup = () => {
                if (longTimer) clearTimeout(longTimer);
                window.removeEventListener('pointermove', onMove);
                window.removeEventListener('pointerup', onUp);
              };
              const onUp = (ev: PointerEvent) => {
                cleanup();
                if (moved) {
                  const x = Math.max(0, p.x + ev.clientX - start.x);
                  const y = Math.max(0, p.y + ev.clientY - start.y);
                  sync.update(b.id, { payload: { ...b.payload, sticky_x: Math.round(x), sticky_y: Math.round(y), sticky_z: maxZ + 1 } });
                } else onOpen(b.id);
                setDrag(null);
              };
              window.addEventListener('pointermove', onMove);
              window.addEventListener('pointerup', onUp);
            }}
          >
            <div className="sticky-head">
              <span className="kind-dot" style={{ background: color.color ?? 'var(--fill2)' }}><KindIcon kind={b.kind} /></span>
              <div className={`title ${isCompleted(b) ? 'done' : ''}`}>{b.title || kindLabel(b.kind)}</div>
            </div>
            <div className="preview">{previewOf(b, sync)}</div>
            <div className="meta"><span>{timeAgo(b.updated_at)}</span></div>
          </article>
        );
      })}
    </div>
  );
}
