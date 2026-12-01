import { useState, type ReactNode } from 'react';
import { changePassword, regenerateRecoveryCode, restoreBackup, type PinStore } from '../api/http';
import { downloadBackup } from '../api/blob';
import { Icons } from '../ui/icons';
import { Popup } from '../ui/presence';
import { askConfirm } from '../ui/dialog';
import { PRESET_LABELS, QUALITY_LABELS } from '../ui/glass';
import type { SyncEngine } from '../sync/engine';
import type { TransferQueue } from '../store/transfers';
import type { BgPreset, GlassQuality, Session, UiSettings } from '../store/session';
import { PageHead } from './PageHead';

export const WEB_VERSION = '0.8.5';

function stamp(d = new Date()) {
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}`;
}

export function saveBytes(data: Uint8Array | string, name: string, type = 'application/octet-stream') {
  const url = URL.createObjectURL(new Blob([data as unknown as BlobPart], { type }));
  const a = document.createElement('a');
  a.href = url;
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

function Row({ icon, title, subtitle, onClick, trailing, danger, testId }: { icon?: ReactNode; title: string; subtitle?: string; onClick?: () => void; trailing?: ReactNode; danger?: boolean; testId?: string }) {
  const body = (
    <>
      {icon && <span style={{ color: danger ? 'var(--danger)' : 'var(--text2)', display: 'inline-flex' }}>{icon}</span>}
      <span className="label" style={{ flex: 1, textAlign: 'left' }}>
        <span style={{ color: danger ? 'var(--danger)' : undefined }}>{title}</span>
        {subtitle && <small>{subtitle}</small>}
      </span>
      {trailing}
    </>
  );
  return onClick ? (
    <button className="row-setting" data-testid={testId} style={{ width: '100%', border: 0, background: 'transparent', justifyContent: 'flex-start' }} onClick={onClick}>{body}</button>
  ) : (
    <div className="row-setting" data-testid={testId} style={{ justifyContent: 'flex-start' }}>{body}</div>
  );
}

function Switch({ on, onChange, label }: { on: boolean; onChange: (v: boolean) => void; label: string }) {
  return <button className="switch" role="switch" aria-checked={on} aria-label={label} onClick={(e) => { e.stopPropagation(); onChange(!on); }} />;
}

function Group({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className="settings-group">
      <h3>{title}</h3>
      <div className="settings-card">{children}</div>
    </div>
  );
}

/** 设置：分组、名称、说明与 App 设置页一致（浏览器做不到的项见 docs/web-client.md）。 */
export function SettingsPage({
  session, sync, settings, updateSettings, pins, transfers, onClose, onSignOut, onToast, onRecovery, onOpenTrash,
}: {
  session: Session;
  sync: SyncEngine;
  settings: UiSettings;
  updateSettings: (p: Partial<UiSettings>) => void;
  pins: PinStore;
  transfers: TransferQueue;
  onClose: () => void;
  onSignOut: () => void;
  onToast: (s: string) => void;
  onRecovery: (code: string) => void;
  onOpenTrash: () => void;
}) {
  const [dlg, setDlg] = useState<null | 'password' | 'recovery' | 'about'>(null);
  const [oldPw, setOldPw] = useState('');
  const [newPw, setNewPw] = useState('');
  const [busy, setBusy] = useState('');
  const pin = pins.get(session.server);

  async function backup() {
    setBusy('backup');
    try {
      if (sync.pendingCount > 0) {
        sync.reconnectNow();
        onToast(`先上传 ${sync.pendingCount} 条未同步的修改…`);
        await new Promise((r) => setTimeout(r, 1200));
      }
      onToast('正在打包备份…');
      const zip = await downloadBackup(session.server, session.token, pins);
      saveBytes(zip, `syncnotes-backup-${session.username}-${stamp()}.zip`, 'application/zip');
      onToast('备份已下载');
    } catch (e) {
      onToast(e instanceof Error ? e.message : '备份失败');
    } finally {
      setBusy('');
    }
  }

  function restore() {
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = '.zip,application/zip';
    input.onchange = async () => {
      const f = input.files?.[0];
      if (!f) return;
      const ok = await askConfirm(`用「${f.name}」替换当前账号的全部内容？服务器会先自动备份当前数据。`, { danger: true, ok: '恢复' });
      if (!ok) return;
      setBusy('restore');
      try {
        const buf = new Uint8Array(await f.arrayBuffer());
        const up = await transfers.upload(session.server, session.token, f.name, buf, pins);
        const r = await restoreBackup(session.server, session.token, up.file_id, pins);
        onToast(`已恢复 ${r.blocks} 条内容、${r.files} 个文件，正在重新同步`);
      } catch (e) {
        onToast(e instanceof Error ? e.message : '恢复失败');
      } finally {
        setBusy('');
      }
    };
    input.click();
  }

  function exportLocal() {
    const data = { app: 'SyncNotes', version: WEB_VERSION, exported_at: new Date().toISOString(), server: session.server, user: session.username, ...sync.exportLocal() };
    saveBytes(JSON.stringify(data, null, 2), `syncnotes-local-${session.username}-${stamp()}.json`, 'application/json');
    onToast('已导出本机缓存');
  }

  return (
    <section className="page" aria-label="设置">
      <PageHead title="设置" onBack={onClose} />
      <div className="page-body">
        <Group title="账号">
          <Row icon={<Icons.person size={18} />} title={session.username} subtitle={session.server} />
          <Row icon={<Icons.lock size={18} />} title="传输加密" subtitle={pin ? `syncnotes-seal-v1 · 服务器指纹 ${pin.slice(0, 8)}…${pin.slice(-4)}` : 'syncnotes-seal-v1'} />
          <Row icon={<Icons.key size={18} />} title="生成 / 重置恢复码" subtitle="忘记密码时用于自助重置，生成后旧恢复码失效" onClick={() => { setOldPw(''); setDlg('recovery'); }} />
          <Row icon={<Icons.lock size={18} />} title="修改密码" onClick={() => { setOldPw(''); setNewPw(''); setDlg('password'); }} />
        </Group>

        <Group title="备份与同步">
          <Row icon={<Icons.sync size={18} />} title="立即同步" subtitle="把本机尚未同步的修改增量上传到服务器。已经同步过的内容不会重传。" onClick={() => { sync.reconnectNow(); onToast(sync.pendingCount ? `正在上传 ${sync.pendingCount} 条修改` : '已是最新'); }} testId="settingsSyncNow" />
          <Row icon={<Icons.download size={18} />} title={busy === 'backup' ? '备份中…' : '备份'} subtitle="把服务器上的内容和本机尚未同步的修改打包成 zip。你能看到的都会进备份。" onClick={busy ? undefined : () => void backup()} testId="settingsBackupNow" />
          <Row icon={<Icons.restore size={18} />} title={busy === 'restore' ? '恢复中…' : '恢复'} subtitle="把备份 zip 上传到当前登录的账号，替换为备份时的状态。用于迁移账号或服务器。恢复前会先备份当前数据。" onClick={busy ? undefined : restore} testId="settingsRestoreBackup" />
          <Row icon={<Icons.file size={18} />} title="导出我的数据" subtitle="只打包本机缓存（不需要连服务器）。服务器丢失时也能救出数据。" onClick={exportLocal} testId="settingsExportData" />
        </Group>

        <Group title="外观">
          <Row title="主题" trailing={
            <div className="segmented">
              {(['system', 'light', 'dark'] as const).map((m) => (
                <button key={m} className={settings.theme === m ? 'on' : ''} onClick={() => updateSettings({ theme: m })}>{m === 'system' ? '跟随系统' : m === 'light' ? '浅色' : '深色'}</button>
              ))}
            </div>
          } />
          <Row title="半透明材质" subtitle={settings.material ? '侧边栏与浮动栏透出背后的背景（系统材质风格）。' : '纯色界面'} trailing={<Switch label="半透明材质" on={settings.material} onChange={(v) => updateSettings({ material: v })} />} />
          {settings.material && (
            <>
              <Row title="流体动态背景" subtitle={settings.fluid ? '背景色彩缓慢流动。' : '静态环境光场（更省电）'} trailing={<Switch label="流体动态背景" on={settings.fluid} onChange={(v) => updateSettings({ fluid: v })} />} />
              <Row title={`材质浓度 ${Math.round(settings.glassOpacity * 100)}%`} subtitle="越高越实，越低越通透" trailing={<input type="range" aria-label="材质浓度" min={0.22} max={0.88} step={0.01} value={settings.glassOpacity} onChange={(e) => updateSettings({ glassOpacity: Number(e.target.value) })} />} />
              <Row title="材质质量" trailing={
                <div className="segmented">
                  {(['standard', 'premium', 'minimal'] as GlassQuality[]).map((q) => (
                    <button key={q} className={settings.quality === q ? 'on' : ''} onClick={() => updateSettings({ quality: q })}>{QUALITY_LABELS[q]}</button>
                  ))}
                </div>
              } />
            </>
          )}
          <Row title="背景色调" trailing={
            <div className="segmented">
              {(Object.keys(PRESET_LABELS) as BgPreset[]).map((p) => (
                <button key={p} className={settings.preset === p ? 'on' : ''} onClick={() => updateSettings({ preset: p })}>{PRESET_LABELS[p]}</button>
              ))}
            </div>
          } />
        </Group>

        <Group title="通知与已读">
          <Row title="新内容通知" subtitle="网页在后台时用浏览器通知提醒（需允许通知权限）" trailing={<Switch label="新内容通知" on={settings.notify} onChange={(v) => {
            if (v && 'Notification' in window && Notification.permission !== 'granted') {
              void Notification.requestPermission().then((p) => { updateSettings({ notify: p === 'granted' }); if (p !== 'granted') onToast('浏览器未允许通知'); });
            } else updateSettings({ notify: v });
          }} />} />
          <Row title="新建块默认使用全局已读" subtitle={settings.defaultViewedMode === 'global' ? '在一台设备上查看后，所有设备都标为已读' : '每台设备独立记录已读状态'} trailing={<Switch label="新建块默认使用全局已读" on={settings.defaultViewedMode === 'global'} onChange={(v) => updateSettings({ defaultViewedMode: v ? 'global' : 'per_device' })} />} />
        </Group>

        <Group title="其他">
          <Row icon={<Icons.trash size={18} />} title="回收站" subtitle="已删除的内容，可恢复或彻底删除" onClick={onOpenTrash} />
          <Row icon={<Icons.sync size={18} />} title="清除本地缓存并重新同步" onClick={() => { sync.clearLocal(); onToast('已清除本地缓存，正在重新同步'); }} />
          <Row icon={<Icons.transfer size={18} />} title="重传本地缓存" subtitle="把本机已有的笔记再发给服务器。服务器上更新的内容不会被盖掉。" onClick={() => { const n = sync.reuploadLocal(); onToast(n === 0 ? '没有可重传的内容' : `正在把 ${n} 条本地缓存发给服务器`); }} testId="reuploadLocalRow" />
          <Row icon={<Icons.logout size={18} />} title="退出登录" danger onClick={() => {
            const pending = sync.pendingCount;
            void askConfirm(pending > 0 ? `还有 ${pending} 条修改尚未同步到服务器，退出后将丢失。确定退出吗？` : '退出登录？退出后需要重新输入密码登录。', { danger: true, ok: '退出' }).then((ok) => { if (ok) onSignOut(); });
          }} testId="logoutRow" />
          <Row icon={<Icons.globe size={18} />} title="关于 SyncNotes" onClick={() => setDlg('about')} />
        </Group>
      </div>

      <Popup open={dlg !== null} onClose={() => setDlg(null)} kind="sheet" label={dlg === 'password' ? '修改密码' : dlg === 'recovery' ? '生成 / 重置恢复码' : '关于 SyncNotes'}>
        <div className="dialog-wrap">
          {dlg === 'password' && (
            <form className="dialog popup-card" role="dialog" aria-modal="true" aria-label="修改密码" onSubmit={async (e) => {
              e.preventDefault();
              try {
                await changePassword(session.server, session.token, oldPw, newPw, pins);
                onToast('密码已修改，其他设备需要重新登录');
                setDlg(null);
              } catch (err) {
                onToast(err instanceof Error ? err.message : '修改失败');
              }
            }}>
              <div className="sheet-handle" />
              <h3>修改密码</h3>
              <div className="stack">
                <input className="field" type="password" placeholder="当前密码" value={oldPw} onChange={(e) => setOldPw(e.target.value)} />
                <input className="field" type="password" placeholder="新密码（至少 4 位）" value={newPw} onChange={(e) => setNewPw(e.target.value)} />
              </div>
              <div className="dialog-actions">
                <button type="button" className="ghost" onClick={() => setDlg(null)}>取消</button>
                <button type="submit" className="primary" disabled={!oldPw || newPw.length < 4}>保存</button>
              </div>
            </form>
          )}
          {dlg === 'recovery' && (
            <form className="dialog popup-card" role="dialog" aria-modal="true" aria-label="生成恢复码" onSubmit={async (e) => {
              e.preventDefault();
              try {
                const c = await regenerateRecoveryCode(session.server, session.token, oldPw, pins);
                setDlg(null);
                onRecovery(c);
              } catch (err) {
                onToast(err instanceof Error ? err.message : '生成失败');
              }
            }}>
              <div className="sheet-handle" />
              <h3>生成 / 重置恢复码</h3>
              <p className="hint">输入当前密码。生成后旧恢复码立即失效。</p>
              <input className="field" type="password" placeholder="当前密码" value={oldPw} onChange={(e) => setOldPw(e.target.value)} />
              <div className="dialog-actions">
                <button type="button" className="ghost" onClick={() => setDlg(null)}>取消</button>
                <button type="submit" className="primary" disabled={!oldPw}>生成</button>
              </div>
            </form>
          )}
          {dlg === 'about' && (
            <div className="dialog popup-card" role="dialog" aria-modal="true" aria-label="关于 SyncNotes">
              <div className="sheet-handle" />
              <h3>SyncNotes {WEB_VERSION}</h3>
              <p className="hint">多设备实时同步的笔记、消息、任务与日历。网页版与 App 使用同一套设计规范（docs/design-system.md）与动效规范（docs/motion.md）。</p>
              <div className="dialog-actions"><button className="primary" onClick={() => setDlg(null)}>好</button></div>
            </div>
          )}
        </div>
      </Popup>
    </section>
  );
}
