import { useEffect, useState } from 'react';
import { KindIcon } from '../ui/icons';
import { askConfirm } from '../ui/dialog';
import type { SyncEngine } from '../sync/engine';
import { formatSize, formatSpeed, type TransferQueue } from '../store/transfers';
import { kindLabel, matchQuery } from './inbox';
import { PageHead } from './PageHead';

export function TrashPage({ sync, onClose, onToast }: { sync: SyncEngine; onClose: () => void; onToast: (s: string) => void }) {
  const [q, setQ] = useState('');
  const items = sync.trash.filter((b) => matchQuery(b, q));
  return (
    <section className="page" aria-label="回收站">
      <PageHead title="回收站" onBack={onClose}>
        <button className="ghost" disabled={!sync.trash.length} onClick={() => { void askConfirm('清空回收站？此操作不可恢复。', { danger: true, ok: '清空' }).then((ok) => { if (ok) { sync.emptyTrash(); onToast('已清空'); } }); }}>清空</button>
      </PageHead>
      <div className="page-body">
        <p className="hint">删除的内容保留 {sync.trashRetentionDays ? `${sync.trashRetentionDays} 天` : '永久'}，期间可以恢复。</p>
        <input className="field" placeholder="搜索回收站" value={q} onChange={(e) => setQ(e.target.value)} style={{ margin: '8px 0 16px' }} />
        {items.length === 0 && <div className="empty">回收站是空的</div>}
        {items.map((b) => (
          <div key={b.id} className="list-row">
            <KindIcon kind={b.kind} />
            <div style={{ flex: 1, minWidth: 0 }}>
              <div className="title">{b.title || kindLabel(b.kind)}</div>
              <div className="hint">{kindLabel(b.kind)}{sync.trashChildCount(b.id) ? ` · ${sync.trashChildCount(b.id)} 个子项` : ''}</div>
            </div>
            <button className="pill" onClick={() => { sync.restoreAll([b.id]); onToast('已恢复'); }}>恢复</button>
            <button className="pill danger" onClick={() => { void askConfirm('彻底删除？不可恢复。', { danger: true, ok: '删除' }).then((ok) => { if (ok) sync.purge([b.id]); }); }}>删除</button>
          </div>
        ))}
      </div>
    </section>
  );
}

export function TransfersPage({ transfers, onClose }: { transfers: TransferQueue; onClose: () => void }) {
  const [, setT] = useState(0);
  useEffect(() => transfers.subscribe(() => setT((n) => n + 1)), [transfers]);
  return (
    <section className="page" aria-label="传输">
      <PageHead title="传输" onBack={onClose}>
        <button className="ghost" onClick={() => transfers.clearFinished()}>清除已完成</button>
      </PageHead>
      <div className="page-body">
        {transfers.items.length === 0 && <div className="empty">没有传输任务</div>}
        {transfers.items.map((t) => (
          <div key={t.id} className="list-row" style={{ flexWrap: 'wrap' }}>
            <div style={{ width: '100%', display: 'flex', gap: 10, alignItems: 'center' }}>
              {t.kind === 'upload' ? '↑' : '↓'}
              <div style={{ flex: 1, minWidth: 0 }}>
                <div className="title">{t.name}</div>
                <div className="hint">{t.status === 'running' ? formatSpeed(t.speed) : t.status === 'error' ? t.error : t.status === 'done' ? '完成' : t.status === 'canceled' ? '已取消' : '排队'}</div>
              </div>
              <span className="hint">{formatSize(t.done)}{t.total ? ` / ${formatSize(t.total)}` : ''}</span>
              {(t.status === 'running' || t.status === 'queued') && <button className="pill" onClick={() => transfers.cancel(t.id)}>取消</button>}
            </div>
            <div className="progress" style={{ width: '100%', marginTop: 6 }}><span style={{ transform: `scaleX(${t.total ? Math.min(1, t.done / t.total) : 0})` }} /></div>
          </div>
        ))}
      </div>
    </section>
  );
}
