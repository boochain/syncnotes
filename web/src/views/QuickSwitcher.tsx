import { useEffect, useMemo, useRef, useState } from 'react';
import type { SyncEngine } from '../sync/engine';
import { Popup } from '../ui/presence';
import { Icons } from '../ui/icons';
import { kindLabel, matchQuery, previewOf } from './inbox';

/**
 * 快速查找（与 App quick_switcher 一致，照 Notion / Spotlight）：
 * 侧边栏「搜索」或 Ctrl/⌘+K 打开；搜索所有页面标题与内容、收件箱条目；↑↓ 选择，Enter 打开。
 * 是部分覆盖的对话框：从触发点长出来，后面内容保持可见（淡压暗）。
 */
export function QuickSwitcher({ open, onClose, sync, onOpen }: { open: boolean; onClose: () => void; sync: SyncEngine; onOpen: (id: string) => void }) {
  const [q, setQ] = useState('');
  const [sel, setSel] = useState(0);
  const input = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!open) return;
    setQ('');
    setSel(0);
    const t = setTimeout(() => input.current?.focus(), 60);
    return () => clearTimeout(t);
  }, [open]);
  const results = useMemo(() => {
    if (!open) return [];
    const all = sync.visible().filter((b) => b.kind !== 'text' && matchQuery(b, q));
    // 页面排前面（与 App 一致），其余按最近更新
    return all.sort((a, b) => Number(b.kind === 'page') - Number(a.kind === 'page') || b.updated_at - a.updated_at).slice(0, 30);
  }, [open, q, sync]);
  const go = (id: string) => { onClose(); onOpen(id); };
  return (
    <Popup open={open} onClose={onClose} label="快速查找">
      <div className="dialog-wrap switcher-wrap">
        <div className="dialog switcher popup-card" role="dialog" aria-modal="true" aria-label="快速查找">
          <div className="switcher-search">
            <Icons.search size={16} />
            <input
              ref={input}
              placeholder="搜索页面和内容…"
              aria-label="搜索页面和内容"
              value={q}
              onChange={(e) => { setQ(e.target.value); setSel(0); }}
              onKeyDown={(e) => {
                if (e.key === 'ArrowDown') { e.preventDefault(); setSel((s) => Math.min(s + 1, results.length - 1)); }
                else if (e.key === 'ArrowUp') { e.preventDefault(); setSel((s) => Math.max(s - 1, 0)); }
                else if (e.key === 'Enter' && results[sel]) { e.preventDefault(); go(results[sel].id); }
              }}
            />
          </div>
          <div className="switcher-list" role="listbox" aria-label="搜索结果">
            {results.length === 0 && <div className="switcher-empty">{q.trim() ? `没有找到 "${q.trim()}"` : '还没有页面'}</div>}
            {results.map((b, i) => (
              <button key={b.id} role="option" aria-selected={i === sel} className={`switcher-row ${i === sel ? 'on' : ''}`} onMouseEnter={() => setSel(i)} onClick={() => go(b.id)}>
                <span className="switcher-icon">{typeof b.payload.icon === 'string' && b.payload.icon ? b.payload.icon : b.kind === 'page' ? <Icons.page size={16} /> : <Icons.message size={16} />}</span>
                <span className="switcher-text">
                  <span className="t">{b.title || '无标题'}</span>
                  <span className="s">{kindLabel(b.kind)} · {previewOf(b, sync).slice(0, 60)}</span>
                </span>
              </button>
            ))}
          </div>
          <div className="switcher-foot">↑↓ 选择 · Enter 打开 · Esc 关闭</div>
        </div>
      </div>
    </Popup>
  );
}
