import { forwardRef, useEffect, useLayoutEffect, useRef, useState, type DragEvent, type KeyboardEvent as RKeyboardEvent, type TextareaHTMLAttributes } from 'react';
import type { SyncEngine } from '../sync/engine';
import { docText, type Block, type DocType } from '../protocol/types';
import { Icons } from '../ui/icons';
import { Popup } from '../ui/presence';
import { askText } from '../ui/dialog';
import {
  CODE_LANGUAGES,
  COVER_KEYS,
  COVER_LABELS,
  byParent,
  continuesOnEnter,
  coverKey,
  detectShortcut,
  docRows,
  emojiIcon,
  filterCommands,
  isTextual,
  labelForType,
  orderAfter,
  orderAtEnd,
  type DocRow,
  type SlashCommand,
} from '../features/doc';
import { PageHead } from './PageHead';

const PLACEHOLDER: Partial<Record<DocType, string>> = {
  paragraph: '输入文字，或按 / 插入块',
  h1: '一级标题',
  h2: '二级标题',
  h3: '三级标题',
  bullet: '列表',
  numbered: '列表',
  todo: '待办事项',
  toggle: '折叠列表',
  quote: '引用',
  callout: '输入提示内容',
  code: '代码',
};
const ICONS = ['📄', '📝', '📌', '💡', '✅', '📅', '🎯', '📚', '🚀', '⭐', '🧠', '🗂️', '🏠', '💼', '🎨', '🔖'];

export interface FileIO {
  upload: (f: File) => Promise<{ file_id: string; size: number; sha256: string }>;
  load: (fileId: string, size: number) => Promise<Uint8Array>;
}

/**
 * Notion 式页面编辑器（与 App 页面编辑器同一数据模型与命令）：
 * 块类型与名称、/ 菜单、Markdown 快捷方式、回车拆分、退格合并、Tab 缩进（嵌套块）、
 * 折叠列表、代码语言、标注、图片、子页面、拖动排序、图标与封面。
 */
export function PageEditor({ sync, page, onClose, onOpenPage, files }: { sync: SyncEngine; page: Block; onClose: () => void; onOpenPage: (id: string) => void; files?: FileIO }) {
  const live = sync.byId(page.id) ?? page;
  const pageId = live.id;
  const rows = docRows(pageId, sync.all());
  const focusReq = useRef<{ id: string; offset: number } | null>(null);
  const [slash, setSlash] = useState<{ id: string; x: number; y: number; q: string; sel: number } | null>(null);
  const [blockMenu, setBlockMenu] = useState<{ id: string; x: number; y: number } | null>(null);
  const [iconPick, setIconPick] = useState<{ x: number; y: number } | null>(null);
  const [drag, setDrag] = useState<{ id: string; over: string | null } | null>(null);

  // 编辑器自己同步订阅引擎：本地改动在同一事件里就重绘（全局重绘按帧合并，这里不能等下一帧，否则连续输入会错位）
  const [, setTick] = useState(0);
  const forceRender = () => setTick((n) => n + 1);
  useEffect(() => sync.subscribe(() => setTick((n) => n + 1)), [sync]);

  // ---------------------------------------------------------------- controller (App DocController)
  const siblings = (parent: string) => byParent(sync.all()).get(parent) ?? [];
  const focus = (id: string, offset = -1) => { focusReq.current = { id, offset }; };
  /** 写入前总是取引擎里的最新块，避免用到上一帧的旧载荷把刚改的类型 / 文本覆盖回去。 */
  const fresh = (b: Block) => sync.byId(b.id) ?? b;
  const create = (parent: string, order: number, type: DocType, text: string, extra: Record<string, unknown> = {}) =>
    sync.create({ kind: 'text', title: '', parentId: parent, viewedMode: 'global', payload: { type, text, order, ...extra } });

  function insertAfter(ref: Block | null, type: DocType = 'paragraph', text = '') {
    const parent = ref?.parent_id ?? pageId;
    const order = ref ? orderAfter(siblings(parent), ref) : orderAtEnd(siblings(pageId));
    const b = create(parent, order, type, text, type === 'todo' ? { checked: false } : {});
    focus(b.id, 0);
    return b;
  }

  function setType(b: Block, type: DocType, text?: string) {
    b = fresh(b);
    sync.update(b.id, { payload: { ...b.payload, type, ...(text != null ? { text } : {}), ...(type === 'todo' && b.payload.checked == null ? { checked: false } : {}) } });
    if (type === 'divider' || type === 'image') {
      const p = sync.byId(b.id)!;
      if (type === 'divider') {
        const parent = p.parent_id ?? pageId;
        const nb = create(parent, orderAfter(siblings(parent), p), 'paragraph', '');
        focus(nb.id, 0);
      }
      return;
    }
    focus(b.id, text?.length ?? -1);
  }

  function split(b: Block, before: string, after: string) {
    b = fresh(b);
    const t = rowType(b);
    if (continuesOnEnter(t) && !before && !after) {
      const parent = b.parent_id ? sync.byId(b.parent_id) : undefined;
      if (parent && parent.kind === 'text') outdent(b);
      else setType(b, 'paragraph', '');
      return;
    }
    sync.update(b.id, { payload: { ...b.payload, text: before } });
    const cur = sync.byId(b.id)!;
    const newType: DocType = continuesOnEnter(t) ? t : 'paragraph';
    const expandedToggle = t === 'toggle' && cur.payload.collapsed !== true && siblings(b.id).length > 0;
    const nb = expandedToggle
      ? create(b.id, orderAfter(siblings(b.id), null), 'paragraph', after)
      : create(cur.parent_id ?? pageId, orderAfter(siblings(cur.parent_id ?? pageId), cur), newType, after, newType === 'todo' ? { checked: false } : {});
    focus(nb.id, 0);
  }

  function remove(b: Block) {
    const idx = rows.findIndex((r) => r.block.id === b.id);
    const prev = idx > 0 ? rows[idx - 1]!.block : null;
    sync.purge([b.id]);
    if (prev) focus(prev.id, -1);
  }

  function mergeWithPrevious(b: Block, text: string): boolean {
    b = fresh(b);
    const idx = rows.findIndex((r) => r.block.id === b.id);
    if (idx <= 0) return false;
    const r = rows[idx - 1]!;
    if (r.isPage) return false;
    if (!isTextual(r.type)) {
      sync.purge([r.block.id]);
      focus(b.id, 0);
      return true;
    }
    const prevText = docText(r.block);
    sync.update(r.block.id, { payload: { ...r.block.payload, text: prevText + text } });
    const target = sync.byId(r.block.id)!;
    for (const c of siblings(b.id)) {
      const parent = target.parent_id ?? pageId;
      sync.update(c.id, { parentId: parent, payload: { ...c.payload, order: orderAfter(siblings(parent), target) } });
    }
    sync.purge([b.id]);
    focus(r.block.id, prevText.length);
    return true;
  }

  function indent(b: Block): boolean {
    b = fresh(b);
    const parent = b.parent_id ?? pageId;
    const sibs = siblings(parent);
    const i = sibs.findIndex((x) => x.id === b.id);
    if (i <= 0) return false;
    const np = sibs[i - 1]!;
    if (np.kind !== 'text' || !isTextual(rowType(np))) return false;
    if (rowType(np) === 'toggle' && np.payload.collapsed === true) sync.update(np.id, { payload: { ...np.payload, collapsed: false } });
    sync.update(b.id, { parentId: np.id, payload: { ...b.payload, order: orderAtEnd(siblings(np.id)) } });
    focus(b.id, -2);
    return true;
  }

  function outdent(b: Block): boolean {
    b = fresh(b);
    if (!b.parent_id || b.parent_id === pageId) return false;
    const parent = sync.byId(b.parent_id);
    if (!parent || parent.kind !== 'text') return false;
    const gp = parent.parent_id ?? pageId;
    sync.update(b.id, { parentId: gp, payload: { ...b.payload, order: orderAfter(siblings(gp), parent) } });
    focus(b.id, -2);
    return true;
  }

  function moveBefore(movingId: string, targetId: string) {
    if (movingId === targetId) return;
    const moving = sync.byId(movingId);
    const target = sync.byId(targetId);
    if (!moving || !target || sync.descendantIds(movingId).includes(targetId)) return;
    const parent = target.parent_id ?? pageId;
    const sibs = siblings(parent).filter((x) => x.id !== movingId);
    const ti = sibs.findIndex((x) => x.id === targetId);
    const hi = Number(target.payload.order ?? target.created_at);
    const lo = ti > 0 ? Number(sibs[ti - 1]!.payload.order ?? sibs[ti - 1]!.created_at) : hi - 2000;
    sync.update(movingId, { parentId: parent, payload: { ...moving.payload, order: (lo + hi) / 2 } });
  }

  function createSubpage(after: Block | null) {
    const order = !after || after.parent_id !== pageId ? orderAtEnd(siblings(pageId)) : orderAfter(siblings(pageId), after);
    const p = sync.create({ kind: 'page', title: '', parentId: pageId, viewedMode: 'global', payload: { icon: 'doc', order } });
    return p.id;
  }

  function runCommand(b: Block, c: SlashCommand) {
    setSlash(null);
    if (c.special === 'page') {
      const text = docText(b);
      if (!text || text.startsWith('/')) sync.purge([b.id]);
      onOpenPage(createSubpage(b));
      return;
    }
    if (c.type) setType(b, c.type, '');
  }

  // ---------------------------------------------------------------- focus after render
  useLayoutEffect(() => {
    const r = focusReq.current;
    if (!r) return;
    const el = document.getElementById(`doc-${r.id}`) as HTMLTextAreaElement | null;
    if (!el) return;
    focusReq.current = null;
    el.focus({ preventScroll: false });
    const len = el.value.length;
    const pos = r.offset < 0 ? len : Math.min(r.offset, len);
    if (r.offset !== -2) el.setSelectionRange(pos, pos);
  });

  // 空页面：自动放一个段落，像 Notion 一样直接可以打字
  const titleRef = useRef<HTMLTextAreaElement>(null);
  useEffect(() => {
    if (!live.title) titleRef.current?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pageId]);

  const textRows = rows.filter((r) => !r.isPage && isTextual(r.type));
  const neighbour = (id: string, dir: -1 | 1) => {
    const i = textRows.findIndex((r) => r.block.id === id);
    return textRows[i + dir]?.block ?? null;
  };
  const filtered = slash ? filterCommands(slash.q) : [];
  const cover = coverKey(live.payload.cover);
  const emoji = emojiIcon(live.payload.icon);

  function onKey(row: DocRow, e: RKeyboardEvent<HTMLTextAreaElement>) {
    const b = row.block;
    const el = e.currentTarget;
    const start = el.selectionStart;
    const end = el.selectionEnd;
    if (slash && slash.id === b.id) {
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        e.preventDefault();
        const n = filtered.length || 1;
        setSlash({ ...slash, sel: (slash.sel + (e.key === 'ArrowDown' ? 1 : n - 1)) % n });
        return;
      }
      if (e.key === 'Enter') {
        e.preventDefault();
        const c = filtered[slash.sel];
        if (c) runCommand(b, c);
        return;
      }
    }
    if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) {
      if (row.type === 'code' && !(e.metaKey || e.ctrlKey)) return; // 代码块内换行；Ctrl/⌘+Enter 跳出
      e.preventDefault();
      if (row.type === 'code') { insertAfter(b); return; }
      split(b, el.value.slice(0, start), el.value.slice(end));
      return;
    }
    if (e.key === 'Backspace' && start === 0 && end === 0) {
      if (row.type !== 'paragraph') { e.preventDefault(); setType(b, 'paragraph', el.value); return; }
      if (row.depth > 0) { e.preventDefault(); outdent(b); return; }
      if (mergeWithPrevious(b, el.value)) e.preventDefault();
      return;
    }
    if (e.key === 'Delete' && start === el.value.length && end === start) {
      const next = neighbour(b.id, 1);
      if (next && !siblings(next.id).length) { e.preventDefault(); sync.update(b.id, { payload: { ...b.payload, text: el.value + docText(next) } }); sync.purge([next.id]); focus(b.id, start); }
      return;
    }
    if (e.key === 'Tab') {
      e.preventDefault();
      if (e.shiftKey) outdent(b);
      else indent(b);
      return;
    }
    if (e.key === 'ArrowUp' && start === 0 && end === 0) {
      const p = neighbour(b.id, -1);
      if (p) { e.preventDefault(); focus(p.id, -1); setSlash(null); forceRender(); }
      return;
    }
    if (e.key === 'ArrowDown' && start === el.value.length) {
      const n = neighbour(b.id, 1);
      if (n) { e.preventDefault(); focus(n.id, 0); setSlash(null); forceRender(); }
    }
  }

  function onText(row: DocRow, value: string, el: HTMLTextAreaElement) {
    const b = fresh(row.block);
    // Markdown 快捷方式（只在普通段落段首生效，与 App 一致）
    if (row.type === 'paragraph') {
      const sc = detectShortcut(value);
      if (sc && (sc[0] === 'divider' || sc[0] === 'code' || value.length > sc[1].length)) {
        const [t, rest] = sc;
        if (t === 'todo_checked') { sync.update(b.id, { payload: { ...b.payload, type: 'todo', checked: true, text: rest } }); focus(b.id, rest.length); return; }
        setType(b, t, t === 'divider' ? '' : rest);
        setSlash(null);
        return;
      }
    }
    if (value.startsWith('/') && !value.includes(' ') && isTextual(row.type)) {
      const r = el.getBoundingClientRect();
      const below = window.innerHeight - r.bottom > 360;
      setSlash({ id: b.id, x: Math.min(r.left, window.innerWidth - 292), y: below ? r.bottom + 4 : Math.max(12, r.top - 344), q: value.slice(1), sel: slash?.id === b.id ? Math.min(slash.sel, Math.max(0, filterCommands(value.slice(1)).length - 1)) : 0 });
    } else if (slash?.id === b.id) setSlash(null);
    sync.update(b.id, { payload: { ...b.payload, text: value } });
  }

  return (
    <section className="page" aria-label={live.title || '无标题'}>
      <PageHead title={<span style={{ fontSize: 15, fontWeight: 500, color: 'var(--text2)' }}>{emoji ? `${emoji} ` : ''}{live.title || '无标题'}</span>} onBack={onClose}>
        <button className="icon-btn" aria-label="添加块" title="添加块" onClick={() => insertAfter(rows.length ? rows[rows.length - 1]!.block : null)}><Icons.plus /></button>
      </PageHead>
      <div className="page-body" onClick={(e) => { if (e.target === e.currentTarget && !rows.length) insertAfter(null); }}>
        {cover && <div className={`doc-cover cover-${cover}`} />}
        <div className="doc">
          {emoji && <button className="doc-icon" aria-label="更换图标" onClick={(e) => { const r = e.currentTarget.getBoundingClientRect(); setIconPick({ x: r.left, y: r.bottom }); }}>{emoji}</button>}
          <div className="doc-actions" style={{ marginTop: emoji ? 4 : 24 }}>
            {!emoji && <button className="pill" onClick={(e) => { const r = e.currentTarget.getBoundingClientRect(); setIconPick({ x: r.left, y: r.bottom }); }}>添加图标</button>}
            <button className="pill" onClick={() => {
              const i = cover ? COVER_KEYS.indexOf(cover as (typeof COVER_KEYS)[number]) : -1;
              const next = i + 1 >= COVER_KEYS.length ? null : COVER_KEYS[i + 1];
              sync.update(pageId, { payload: { ...live.payload, cover: next } });
            }}>{cover ? `封面：${COVER_LABELS[cover]}（点击切换）` : '添加封面'}</button>
          </div>
          <TitleField ref={titleRef} value={live.title} onChange={(v) => sync.update(pageId, { title: v })} onEnter={() => { const first = rows[0]?.block; if (first && !first.payload.text && !rows[0]!.isPage) focus(first.id, 0); else { const b = create(pageId, orderAfter(siblings(pageId), null), 'paragraph', ''); focus(b.id, 0); } forceRender(); }} />
          {rows.length === 0 && (
            <div className="hint" style={{ cursor: 'text', padding: '6px 2px' }} onClick={() => insertAfter(null)}>点击这里开始输入，或按 / 插入块</div>
          )}
          {rows.map((row) => (
            <BlockRow
              key={row.block.id}
              row={row}
              sync={sync}
              files={files}
              dropBefore={drag?.over === row.block.id && drag.id !== row.block.id}
              onKey={onKey}
              onText={onText}
              onOpenPage={onOpenPage}
              onPlus={(b) => { const nb = insertAfter(b, 'paragraph', '/'); const r = document.getElementById(`row-${b.id}`)?.getBoundingClientRect(); setSlash({ id: nb.id, x: r?.left ?? 80, y: (r?.bottom ?? 80) + 30, q: '', sel: 0 }); }}
              onHandle={(b, x, y) => setBlockMenu({ id: b.id, x, y })}
              onDragStart={(id) => setDrag({ id, over: null })}
              onDragOver={(id) => setDrag((d) => (d && d.over !== id ? { ...d, over: id } : d))}
              onDrop={(id) => { if (drag) moveBefore(drag.id, id); setDrag(null); }}
              onDragEnd={() => setDrag(null)}
            />
          ))}
          <div style={{ height: 120, cursor: 'text' }} onClick={() => { const last = rows[rows.length - 1]; if (last && !last.isPage && isTextual(last.type) && !docText(last.block)) focus(last.block.id); else insertAfter(null); forceRender(); }} />
        </div>
      </div>

      <Popup open={!!slash && filtered.length >= 0} onClose={() => setSlash(null)} kind="menu" label="插入块" anchor={slash ? { x: slash.x, y: slash.y } : undefined}>
        {slash && (
          <div className="slash popup-card" role="listbox" aria-label="插入块" style={{ left: slash.x, top: slash.y }} onMouseDown={(e) => e.preventDefault()}>
            {filtered.map((c, i) => (
              <button key={c.label} role="option" aria-selected={i === slash.sel} className={`side-item ${i === slash.sel ? 'sel' : ''}`} onMouseEnter={() => setSlash({ ...slash, sel: i })}
                onClick={() => { const b = sync.byId(slash.id); if (b) runCommand(b, c); }}>
                <span>{c.label}<small>{c.hint}</small></span>
              </button>
            ))}
            {filtered.length === 0 && <div className="hint" style={{ padding: 8 }}>没有匹配的块类型</div>}
          </div>
        )}
      </Popup>

      <Popup open={!!blockMenu} onClose={() => setBlockMenu(null)} kind="menu" label="块菜单" anchor={blockMenu ?? undefined}>
        {blockMenu && (() => {
          const b = sync.byId(blockMenu.id);
          if (!b) return null;
          const close = () => setBlockMenu(null);
          return (
            <div className="ctx popup-card" role="menu" style={{ left: Math.min(blockMenu.x, window.innerWidth - 232), top: Math.min(blockMenu.y, window.innerHeight - 420) }}>
              <div className="menu-header">{b.kind === 'page' ? '子页面' : labelForType(rowType(b))}</div>
              <button className="side-item" role="menuitem" onClick={() => { close(); insertAfter(b); forceRender(); }}><Icons.plus size={16} /> 在下方插入</button>
              {b.kind === 'text' && (
                <button className="side-item" role="menuitem" onClick={() => { close(); const parent = b.parent_id ?? pageId; const nb = create(parent, orderAfter(siblings(parent), b), rowType(b), docText(b), Object.fromEntries(['checked', 'lang', 'icon', 'url', 'file_id'].filter((k) => b.payload[k] != null).map((k) => [k, b.payload[k]]))); focus(nb.id); forceRender(); }}><Icons.copy size={16} /> 复制块</button>
              )}
              {b.kind === 'text' && (
                <>
                  <div className="menu-sep" />
                  <div className="menu-header">转换为</div>
                  {filterCommands('').filter((c) => c.type && c.type !== rowType(b)).slice(0, 12).map((c) => (
                    <button key={c.label} className="side-item" role="menuitem" onClick={() => { close(); setType(b, c.type!); forceRender(); }}>{c.label}</button>
                  ))}
                </>
              )}
              <div className="menu-sep" />
              <button className="side-item danger" role="menuitem" onClick={() => { close(); if (b.kind === 'page') sync.delete(b.id); else remove(b); }}><Icons.trash size={16} /> 删除</button>
            </div>
          );
        })()}
      </Popup>

      <Popup open={!!iconPick} onClose={() => setIconPick(null)} kind="menu" label="选择图标" anchor={iconPick ?? undefined}>
        {iconPick && (
          <div className="ctx popup-card" role="menu" style={{ left: Math.min(iconPick.x, window.innerWidth - 260), top: iconPick.y + 6, width: 248 }}>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(8, 1fr)', gap: 2 }}>
              {ICONS.map((ic) => (
                <button key={ic} className="icon-btn" style={{ minWidth: 0, padding: 0, fontSize: 20 }} onClick={() => { sync.update(pageId, { payload: { ...live.payload, icon: ic } }); setIconPick(null); }}>{ic}</button>
              ))}
            </div>
            {emoji && <button className="side-item danger" onClick={() => { sync.update(pageId, { payload: { ...live.payload, icon: 'doc' } }); setIconPick(null); }}>移除图标</button>}
          </div>
        )}
      </Popup>
    </section>
  );
}

function rowType(b: Block): DocType {
  const t = String(b.payload.type ?? 'paragraph');
  return (t === 'heading1' ? 'h1' : t === 'heading2' ? 'h2' : t === 'heading3' ? 'h3' : t) as DocType;
}

const TitleField = forwardRef<HTMLTextAreaElement, { value: string; onChange: (v: string) => void; onEnter: () => void }>(function TitleField({ value, onChange, onEnter }, ref) {
  const [v, setV] = useState(value);
  const focused = useRef(false);
  useEffect(() => { if (!focused.current) setV(value); }, [value]);
  return (
    <AutoTextarea ref={ref} className="doc-title" aria-label="页面标题" placeholder="无标题" value={v}
      onFocus={() => { focused.current = true; }} onBlur={() => { focused.current = false; }}
      onChange={(e) => { setV(e.target.value.replace(/\n/g, '')); onChange(e.target.value.replace(/\n/g, '')); }}
      onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); onEnter(); } }} />
  );
});

/** 自动长高的 textarea（只在内容变化时测量一次高度）。 */
const AutoTextarea = forwardRef<HTMLTextAreaElement, TextareaHTMLAttributes<HTMLTextAreaElement>>(function AutoTextarea(props, fwd) {
  const inner = useRef<HTMLTextAreaElement | null>(null);
  useLayoutEffect(() => {
    const el = inner.current;
    if (!el) return;
    el.style.height = '0px';
    el.style.height = `${el.scrollHeight}px`;
  }, [props.value]);
  return (
    <textarea
      rows={1}
      {...props}
      ref={(el) => {
        inner.current = el;
        if (typeof fwd === 'function') fwd(el);
        else if (fwd) fwd.current = el;
      }}
    />
  );
});

function BlockRow({ row, sync, files, dropBefore, onKey, onText, onOpenPage, onPlus, onHandle, onDragStart, onDragOver, onDrop, onDragEnd }: {
  row: DocRow;
  sync: SyncEngine;
  files?: FileIO;
  dropBefore: boolean;
  onKey: (row: DocRow, e: RKeyboardEvent<HTMLTextAreaElement>) => void;
  onText: (row: DocRow, v: string, el: HTMLTextAreaElement) => void;
  onOpenPage: (id: string) => void;
  onPlus: (b: Block) => void;
  onHandle: (b: Block, x: number, y: number) => void;
  onDragStart: (id: string) => void;
  onDragOver: (id: string) => void;
  onDrop: (id: string) => void;
  onDragEnd: () => void;
}) {
  const b = row.block;
  const t = row.type;
  const remote = docText(b);
  const [v, setV] = useState(remote);
  const focused = useRef(false);
  // 本地输入框只在「不是自己刚打的字」时跟随同步值（命令改写、快捷方式、其它设备），光标不乱跳
  const lastSent = useRef(remote);
  useLayoutEffect(() => {
    if (remote !== lastSent.current) {
      lastSent.current = remote;
      setV(remote);
    }
  }, [remote]);
  const change = (value: string, el: HTMLTextAreaElement) => {
    lastSent.current = value;
    setV(value);
    onText(row, value, el);
  };

  const gutter = (
    <div className="gutter" style={{ display: 'flex' }}>
      <button className="icon-btn" style={{ minWidth: 22, height: 24, padding: 0 }} aria-label="在下方添加块" onClick={() => onPlus(b)}><Icons.plus size={15} /></button>
      <button className="icon-btn drag-handle" style={{ minWidth: 18, height: 24, padding: 0 }} aria-label="拖动或打开块菜单" draggable
        onDragStart={(e) => { e.dataTransfer.effectAllowed = 'move'; e.dataTransfer.setData('text/plain', b.id); onDragStart(b.id); }}
        onDragEnd={onDragEnd}
        onClick={(e) => { const r = e.currentTarget.getBoundingClientRect(); onHandle(b, r.left, r.bottom + 4); }}>⋮⋮</button>
    </div>
  );
  const dnd = {
    onDragOver: (e: DragEvent) => { e.preventDefault(); onDragOver(b.id); },
    onDrop: (e: DragEvent) => { e.preventDefault(); onDrop(b.id); },
  };
  const wrapStyle = { marginLeft: row.depth * 24 };

  if (row.isPage) {
    const emoji = emojiIcon(b.payload.icon);
    return (
      <div id={`row-${b.id}`} className={`doc-block ${dropBefore ? 'doc-drop-before' : ''}`} style={wrapStyle} {...dnd}>
        {gutter}
        <button className="subpage" onClick={() => onOpenPage(b.id)}>{emoji ?? <Icons.page size={17} />} {b.title || '无标题'}</button>
      </div>
    );
  }
  if (t === 'divider') {
    return (
      <div id={`row-${b.id}`} className={`doc-block doc-divider ${dropBefore ? 'doc-drop-before' : ''}`} style={wrapStyle} {...dnd}>{gutter}<hr /></div>
    );
  }
  if (t === 'image') {
    return (
      <div id={`row-${b.id}`} className={`doc-block doc-image ${dropBefore ? 'doc-drop-before' : ''}`} style={wrapStyle} {...dnd}>
        {gutter}
        <ImageBlock block={b} sync={sync} files={files} />
      </div>
    );
  }

  const cls = `doc-block doc-${t} ${t === 'todo' && b.payload.checked === true ? 'checked' : ''} ${dropBefore ? 'doc-drop-before' : ''}`;
  const marker =
    t === 'bullet' ? <span className="marker">{['•', '◦', '▪'][row.depth % 3]}</span>
    : t === 'numbered' ? <span className="marker">{row.number}.</span>
    : t === 'todo' ? <span className="marker"><input type="checkbox" aria-label="完成" checked={b.payload.checked === true} onChange={(e) => sync.update(b.id, { payload: { ...b.payload, checked: e.target.checked } })} /></span>
    : t === 'toggle' ? <span className="marker"><button className={`toggle-btn ${b.payload.collapsed === true ? '' : 'open'}`} aria-label={b.payload.collapsed === true ? '展开' : '收起'} aria-expanded={b.payload.collapsed !== true} onClick={() => sync.update(b.id, { payload: { ...b.payload, collapsed: b.payload.collapsed !== true } })}>▸</button></span>
    : t === 'callout' ? <span className="marker" style={{ fontSize: 18 }}>{typeof b.payload.icon === 'string' && emojiIcon(b.payload.icon) ? b.payload.icon : '💡'}</span>
    : null;

  return (
    <div id={`row-${b.id}`} className={cls} style={wrapStyle} {...dnd}>
      {gutter}
      {t === 'code' ? (
        <div style={{ width: '100%' }}>
          <select className="lang" aria-label="代码语言" value={String(b.payload.lang ?? 'plaintext')} onChange={(e) => sync.update(b.id, { payload: { ...b.payload, lang: e.target.value } })} style={{ border: 0, background: 'transparent' }}>
            {CODE_LANGUAGES.map((l) => <option key={l} value={l}>{l}</option>)}
          </select>
          <AutoTextarea id={`doc-${b.id}`} className="doc-text" spellCheck={false} value={v} placeholder={PLACEHOLDER.code}
            onFocus={() => { focused.current = true; }} onBlur={() => { focused.current = false; }}
            onChange={(e) => change(e.target.value, e.target)} onKeyDown={(e) => onKey(row, e)} />
        </div>
      ) : (
        <>
          {marker}
          <AutoTextarea id={`doc-${b.id}`} className="doc-text" value={v} placeholder={focused.current || t !== 'paragraph' ? PLACEHOLDER[t] : ''} aria-label={labelForType(t)}
            onFocus={(e) => { focused.current = true; e.currentTarget.placeholder = PLACEHOLDER[t] ?? ''; }}
            onBlur={(e) => { focused.current = false; if (t === 'paragraph') e.currentTarget.placeholder = ''; }}
            onChange={(e) => change(e.target.value, e.target)}
            onKeyDown={(e) => onKey(row, e)}
            onPaste={(e) => {
              // 粘贴多行：按行拆成多个块（与 App 一致）
              const text = e.clipboardData.getData('text/plain');
              if (!text.includes('\n')) return;
              e.preventDefault();
              const el = e.currentTarget;
              const lines = text.replace(/\r\n/g, '\n').split('\n');
              const before = el.value.slice(0, el.selectionStart);
              const after = el.value.slice(el.selectionEnd);
              sync.update(b.id, { payload: { ...b.payload, text: before + lines[0] } });
              let ref = sync.byId(b.id)!;
              const parent = ref.parent_id!;
              for (let i = 1; i < lines.length; i++) {
                const sibs = byParent(sync.all()).get(parent) ?? [];
                const last = i === lines.length - 1;
                ref = sync.create({ kind: 'text', title: '', parentId: parent, viewedMode: 'global', payload: { type: continuesOnEnter(t) ? t : 'paragraph', text: lines[i]! + (last ? after : ''), order: orderAfter(sibs, ref) } });
              }
            }}
          />
        </>
      )}
    </div>
  );
}

const imageCache = new Map<string, string>();

function ImageBlock({ block, sync, files }: { block: Block; sync: SyncEngine; files?: FileIO }) {
  const url = typeof block.payload.url === 'string' ? block.payload.url : '';
  const fileId = typeof block.payload.file_id === 'string' ? block.payload.file_id : '';
  const [src, setSrc] = useState<string | null>(url || (fileId ? imageCache.get(fileId) ?? null : null));
  const [err, setErr] = useState('');
  useEffect(() => {
    if (url) { setSrc(url); return; }
    if (!fileId || !files || imageCache.has(fileId)) { if (fileId) setSrc(imageCache.get(fileId) ?? null); return; }
    let alive = true;
    files.load(fileId, Number(block.payload.size ?? 0)).then((data) => {
      const u = URL.createObjectURL(new Blob([data as unknown as BlobPart]));
      imageCache.set(fileId, u);
      if (alive) setSrc(u);
    }, (e) => { if (alive) setErr(e instanceof Error ? e.message : '图片加载失败'); });
    return () => { alive = false; };
  }, [url, fileId, files, block.payload.size]);
  if (src) return <img src={src} alt={String(block.payload.name ?? '图片')} loading="lazy" decoding="async" />;
  return (
    <div className="doc-callout" style={{ width: '100%', display: 'flex', gap: 8, alignItems: 'center' }}>
      <span className="hint" style={{ flex: 1 }}>{err || (fileId ? '图片加载中…' : '图片')}</span>
      {files && (
        <button className="pill" onClick={() => {
          const input = document.createElement('input');
          input.type = 'file';
          input.accept = 'image/*';
          input.onchange = async () => {
            const f = input.files?.[0];
            if (!f) return;
            try {
              const up = await files.upload(f);
              imageCache.set(up.file_id, URL.createObjectURL(f));
              sync.update(block.id, { payload: { ...block.payload, file_id: up.file_id, name: f.name, size: up.size, ...(up.sha256 ? { sha256: up.sha256 } : {}) } });
            } catch (e) {
              setErr(e instanceof Error ? e.message : '上传失败');
            }
          };
          input.click();
        }}>上传</button>
      )}
      <button className="pill" onClick={() => { void askText('图片链接', { ok: '插入' }).then((v) => { if (v?.trim()) sync.update(block.id, { payload: { ...block.payload, url: v.trim() } }); }); }}>链接</button>
    </div>
  );
}
