import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode } from 'react';
import { forgetServerPub, logout, fetchHealth, type PinStore } from './api/http';
import { FluidBackdrop, applyChrome } from './ui/glass';
import { PageLayer, Popup } from './ui/presence';
import { installTapOrigin } from './ui/motion';
import { DialogHost, askText } from './ui/dialog';
import { Icons, KindIcon } from './ui/icons';
import { LoginView } from './views/Login';
import { NoteEditor, toggleComplete } from './views/NoteEditor';
import { PageEditor } from './views/PageEditor';
import { TasksPage } from './views/TasksPage';
import { CalendarPage } from './views/CalendarPage';
import { SettingsPage } from './views/SettingsPage';
import { TrashPage, TransfersPage } from './views/SystemPages';
import { QuickSwitcher } from './views/QuickSwitcher';
import { Card, Canvas, FILTERS, arrange, compareInbox, kindLabel, matchFilter, matchQuery, previewOf } from './views/inbox';
import { SyncEngine, type SyncPersist } from './sync/engine';
import {
  getDeviceId,
  loadRuntimeConfig,
  loadSession,
  loadSettings,
  pinStore,
  saveSession,
  saveSettings,
  type FilterKind,
  type Session,
  type UiSettings,
} from './store/session';
import { TransferQueue } from './store/transfers';
import { STICKY_COLORS, isCompleted, isViewed, shortTitle, stickyColorOf, type Block } from './protocol/types';
import { hex } from './crypto/bytes';
import { sha256 } from '@noble/hashes/sha2.js';
import { isTaskBlock, taskProgress, toggledTaskPayload } from './features/tasks';
import { saveBytes } from './views/SettingsPage';

type Route =
  | { name: 'inbox' }
  | { name: 'folder'; id: string }
  | { name: 'note'; id?: string; parentId?: string | null }
  | { name: 'page'; id: string }
  | { name: 'trash' }
  | { name: 'transfers' }
  | { name: 'settings' }
  | { name: 'tasks'; focus?: string; create?: boolean }
  | { name: 'calendar'; focus?: string };

const isOverlay = (r: Route) => r.name !== 'inbox' && r.name !== 'folder';
const routeKey = (r: Route) => (r.name === 'page' || r.name === 'note' ? `${r.name}:${r.id ?? 'new'}` : r.name);

/** 宽屏断点与 App `wideBreakpoint` 相同：≥720 常驻侧边栏，否则用抽屉。 */
const WIDE = 720;

function persist(server: string, userId: string): SyncPersist {
  const key = `syncnotes-web-cache:${server}:${userId}`;
  return {
    load() {
      try {
        const raw = localStorage.getItem(key);
        return raw ? (JSON.parse(raw) as ReturnType<SyncPersist['load']>) : null;
      } catch {
        return null;
      }
    },
    save(data) {
      try {
        localStorage.setItem(key, JSON.stringify(data));
      } catch {
        /* quota */
      }
    },
  };
}

function resolveTheme(mode: UiSettings['theme']): 'light' | 'dark' {
  if (mode === 'light' || mode === 'dark') return mode;
  return window.matchMedia?.('(prefers-color-scheme: light)').matches ? 'light' : 'dark';
}

function useWidth() {
  const [w, setW] = useState(() => window.innerWidth);
  useEffect(() => {
    let raf = 0;
    const on = () => {
      cancelAnimationFrame(raf);
      raf = requestAnimationFrame(() => setW(window.innerWidth));
    };
    window.addEventListener('resize', on);
    return () => window.removeEventListener('resize', on);
  }, []);
  return w;
}

type Toast = { id: number; text: string; action?: { label: string; run: () => void } };

export function App() {
  const deviceId = useMemo(() => getDeviceId(), []);
  const pins = useMemo(() => pinStore(), []);
  const transfers = useMemo(() => new TransferQueue(), []);
  const [session, setSession] = useState<Session | null>(() => loadSession());
  const [settings, setSettings] = useState<UiSettings>(() => loadSettings());
  const [theme, setTheme] = useState<'light' | 'dark'>(() => resolveTheme(loadSettings().theme));
  const [tick, setTick] = useState(0);
  const [toast, setToast] = useState<Toast | null>(null);
  const [toastOut, setToastOut] = useState(false);
  const [recovery, setRecovery] = useState<string | null>(null);
  const [defaultServer, setDefaultServer] = useState('');
  const engine = useRef<SyncEngine | null>(null);
  const settingsRef = useRef(settings);
  settingsRef.current = settings;

  useEffect(() => installTapOrigin(), []);

  useEffect(() => {
    void (async () => {
      const cfg = await loadRuntimeConfig();
      if (cfg.defaultServer) setDefaultServer(cfg.defaultServer);
      else {
        try {
          const origin = window.location.origin;
          const h = await fetchHealth(origin);
          if (h.seal_pub) setDefaultServer(origin);
        } catch {
          /* not same-origin */
        }
      }
    })();
  }, []);

  useEffect(() => {
    applyChrome(settings);
    const t = resolveTheme(settings.theme);
    setTheme(t);
    document.documentElement.dataset.theme = t;
    const mq = window.matchMedia?.('(prefers-color-scheme: light)');
    const on = () => {
      if (settings.theme === 'system') {
        const n = resolveTheme('system');
        setTheme(n);
        document.documentElement.dataset.theme = n;
      }
    };
    mq?.addEventListener?.('change', on);
    return () => mq?.removeEventListener?.('change', on);
  }, [settings]);

  // 同步引擎每次变化最多每帧重绘一次（批量），不在一帧里反复渲染整棵树
  const bump = useCallback(() => {
    if ((bump as unknown as { raf?: number }).raf) return;
    (bump as unknown as { raf?: number }).raf = requestAnimationFrame(() => {
      (bump as unknown as { raf?: number }).raf = 0;
      setTick((n) => n + 1);
    });
  }, []);

  const showToast = useCallback((text: string, action?: Toast['action']) => {
    setToastOut(false);
    setToast({ id: Date.now(), text, action });
  }, []);

  useEffect(() => {
    if (!toast) return;
    const t1 = setTimeout(() => setToastOut(true), toast.action ? 4200 : 2600);
    const t2 = setTimeout(() => setToast(null), (toast.action ? 4200 : 2600) + 220);
    return () => { clearTimeout(t1); clearTimeout(t2); };
  }, [toast]);

  useEffect(() => {
    if (!session) {
      engine.current?.disconnect();
      engine.current = null;
      return;
    }
    const sync = new SyncEngine(deviceId, persist(session.server, session.userId), pins);
    engine.current = sync;
    const off = sync.subscribe(bump);
    sync.onRemoteNew = (b) => {
      if (b.kind === 'text') return;
      const text = `新${kindLabel(b.kind)}：${b.title || '未命名'}`;
      showToast(text);
      if (settingsRef.current.notify && document.hidden && 'Notification' in window && Notification.permission === 'granted') {
        try { new Notification('SyncNotes', { body: text, tag: b.id }); } catch { /* unsupported */ }
      }
    };
    sync.connect(session.server, session.token);
    setTick((n) => n + 1);
    return () => {
      off();
      sync.dispose();
      if (engine.current === sync) engine.current = null;
    };
  }, [session, deviceId, pins, bump, showToast]);

  function updateSettings(p: Partial<UiSettings>) {
    setSettings((cur) => {
      const next = { ...cur, ...p };
      saveSettings(next);
      return next;
    });
  }

  function signedIn(s: Session, code?: string) {
    saveSession(s);
    setSession(s);
    if (code) setRecovery(code);
  }

  async function signOut() {
    if (session) await logout(session.server, session.token, pins).catch(() => undefined);
    saveSession(null);
    setSession(null);
  }

  const sync = engine.current;
  return (
    <div className="app">
      <FluidBackdrop dark={theme === 'dark'} quality={settings.quality} enabled={settings.fluid && settings.material} preset={settings.preset} />
      <div className="layer">
        {!session || !sync ? (
          <LoginView
            initialServer={session?.server || defaultServer}
            pins={pins}
            deviceId={deviceId}
            onDone={signedIn}
            onClearPin={(s) => {
              pins.clear(s);
              forgetServerPub(s);
            }}
          />
        ) : (
          <Shell
            key={session.userId + session.server}
            session={session}
            sync={sync}
            settings={settings}
            updateSettings={updateSettings}
            transfers={transfers}
            pins={pins}
            onToast={showToast}
            onSignOut={() => void signOut()}
            onRecovery={setRecovery}
            tick={tick}
          />
        )}
      </div>
      {toast && (
        <div className="toast" role="status" data-state={toastOut ? 'out' : 'in'} key={toast.id}>
          {toast.text}
          {toast.action && (
            <button className="link" style={{ marginLeft: 12, fontWeight: 600 }} onClick={() => { toast.action!.run(); setToastOut(true); }}>{toast.action.label}</button>
          )}
        </div>
      )}
      <DialogHost />
      {/* 恢复码只显示这一次：点空白不关闭，必须点「我已保存」（与 App 一致） */}
      <Popup open={!!recovery} label="请保存恢复码">
        <div className="dialog-wrap">
          <div className="dialog popup-card" role="dialog" aria-modal="true" aria-label="请保存恢复码">
            <h3>请保存恢复码</h3>
            <p className="hint">这是唯一一次完整显示。以后忘记密码时用它重置，笔记数据不会丢失。</p>
            <div className="recovery">{recovery}</div>
            <div className="dialog-actions">
              <button className="ghost" onClick={() => { if (recovery) saveBytes(`SyncNotes 恢复码\n${recovery}\n`, 'syncnotes-recovery-code.txt', 'text/plain'); }}>保存为文件</button>
              <button className="ghost" onClick={() => { if (recovery) void navigator.clipboard?.writeText(recovery); showToast('已复制恢复码'); }}>复制</button>
              <button className="primary" onClick={() => setRecovery(null)}>我已保存</button>
            </div>
          </div>
        </div>
      </Popup>
    </div>
  );
}

type MenuState = { x: number; y: number; id: string } | null;

function Shell(props: {
  session: Session;
  sync: SyncEngine;
  settings: UiSettings;
  updateSettings: (p: Partial<UiSettings>) => void;
  transfers: TransferQueue;
  pins: PinStore;
  onToast: (s: string, action?: Toast['action']) => void;
  onSignOut: () => void;
  onRecovery: (c: string) => void;
  tick: number;
}) {
  const { sync, session, settings, transfers, onToast } = props;
  const [route, setRouteState] = useState<Route>({ name: 'inbox' });
  const [query, setQuery] = useState('');
  const [filter, setFilter] = useState<FilterKind>('all');
  const [compose, setCompose] = useState('');
  const [plusOpen, setPlusOpen] = useState(false);
  const [ctx, setCtx] = useState<MenuState>(null);
  const [moveFor, setMoveFor] = useState<string | null>(null);
  const [drawer, setDrawer] = useState(false);
  const [switcher, setSwitcher] = useState(false);
  useEffect(() => {
    // Ctrl/⌘+K：快速查找（与 App 一致）
    const onK = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && !e.shiftKey && !e.altKey && e.key.toLowerCase() === 'k') { e.preventDefault(); setSwitcher((v) => !v); }
    };
    window.addEventListener('keydown', onK);
    return () => window.removeEventListener('keydown', onK);
  }, []);
  const [covered, setCovered] = useState(false);
  const [, setXfer] = useState(0);
  const width = useWidth();
  const wide = width >= WIDE;
  const inboxPane = useRef<HTMLDivElement>(null);
  const composeInput = useRef<HTMLInputElement>(null);
  const fabRef = useRef<HTMLButtonElement>(null);
  const routeRef = useRef(route);
  routeRef.current = route;
  const depth = useRef(0);

  useEffect(() => transfers.subscribe(() => setXfer((n) => n + 1)), [transfers]);

  const baseRoute = useRef<Route>({ name: 'inbox' });
  if (!isOverlay(route)) baseRoute.current = route;
  const base = baseRoute.current;
  const folderId = base.name === 'folder' ? base.id : null;
  const folder = folderId ? sync.byId(folderId) : null;

  // ---- 导航：进入页面层 / 文件夹推一条历史；浏览器返回 = 返回上一级（与 Android 返回键一致）
  const applyBack = useCallback(() => {
    const r = routeRef.current;
    if (isOverlay(r)) setRouteState(baseRoute.current);
    else if (r.name === 'folder') {
      const p = sync.byId(r.id)?.parent_id ?? null;
      setRouteState(p ? { name: 'folder', id: p } : { name: 'inbox' });
    }
  }, [sync]);

  const navigate = useCallback((r: Route) => {
    const cur = routeRef.current;
    setDrawer(false);
    if (isOverlay(cur) && isOverlay(r)) {
      history.replaceState({ sn: depth.current }, '');
    } else if (r.name === 'inbox' && !isOverlay(cur)) {
      // 回到收件箱根：清掉文件夹层级
      while (depth.current > 0) { depth.current--; }
      history.replaceState({ sn: 0 }, '');
    } else {
      depth.current++;
      history.pushState({ sn: depth.current }, '');
    }
    setRouteState(r);
  }, []);

  const goBack = useCallback(() => {
    if (depth.current > 0) history.back();
    else applyBack();
  }, [applyBack]);

  useEffect(() => {
    const onPop = () => {
      depth.current = Math.max(0, depth.current - 1);
      if (document.querySelector('.popup-root[data-state="in"]')) {
        // 先关浮层（与 App：返回键先关最上层弹窗）
        window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
        depth.current++;
        history.pushState({ sn: depth.current }, '');
        return;
      }
      applyBack();
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape' || e.defaultPrevented) return;
      if (document.querySelector('.popup-root[data-state="in"]')) return;
      const t = e.target as HTMLElement | null;
      if (t && (t.isContentEditable || t.tagName === 'INPUT' || t.tagName === 'TEXTAREA')) return;
      if (isOverlay(routeRef.current)) goBack();
    };
    window.addEventListener('popstate', onPop);
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('popstate', onPop);
      window.removeEventListener('keydown', onKey);
    };
  }, [applyBack, goBack]);

  // ---- 收件箱数据
  const all = sync.childrenOf(folderId).filter((b) => matchFilter(b, filter) && matchQuery(b, query));
  const open = all.filter((b) => !isCompleted(b)).sort(compareInbox);
  const done = all.filter((b) => isCompleted(b)).sort(compareInbox);
  const blockMap = sync.blockMap();

  const openBlock = useCallback((id: string) => {
    const b = sync.byId(id);
    if (!b) return;
    if (b.kind === 'folder') {
      sync.setViewed(b.id, true);
      navigate({ name: 'folder', id: b.id });
      return;
    }
    sync.setViewed(b.id, true);
    if (b.kind === 'note') return navigate({ name: 'note', id: b.id });
    if (b.kind === 'page') return navigate({ name: 'page', id: b.id });
    if (b.kind === 'file') return void downloadBlock(b);
    if (isTaskBlock(b)) return navigate({ name: 'tasks', focus: b.id });
    if (b.kind === 'calendar') return navigate({ name: 'calendar', focus: b.id });
    if (b.kind === 'message') {
      void navigator.clipboard?.writeText(String(b.payload.text ?? ''));
      onToast('已复制消息');
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [sync, navigate]);

  const openCtx = useCallback((id: string, x: number, y: number) => setCtx({ id, x, y }), []);

  async function downloadBlock(b: Block) {
    const fileId = String(b.payload.file_id ?? '');
    if (!fileId) return onToast('文件尚未上传');
    const name = String(b.payload.name ?? b.title ?? 'file');
    onToast('开始下载…');
    try {
      const data = await transfers.download(session.server, session.token, name, fileId, Number(b.payload.size ?? 0), props.pins);
      const sha = String(b.payload.sha256 ?? '');
      if (sha && hex(sha256(data)) !== sha) throw new Error('文件校验失败');
      saveBytes(data, name);
      onToast('下载完成');
    } catch (e) {
      onToast(e instanceof Error ? e.message : '下载失败');
    }
  }

  async function uploadFiles(files: FileList | File[]) {
    for (const file of [...files]) {
      const buf = new Uint8Array(await file.arrayBuffer());
      transfers
        .upload(session.server, session.token, file.name, buf, props.pins)
        .then((r) => {
          sync.create({ kind: 'file', title: file.name, payload: { name: file.name, size: r.size, file_id: r.file_id, sha256: r.sha256 }, parentId: folderId, viewedMode: settings.defaultViewedMode });
          onToast(`已上传 ${file.name}`);
        })
        .catch((e) => onToast(e instanceof Error ? e.message : '上传失败'));
    }
  }

  const fileIO = useMemo(() => ({
    upload: async (f: File) => transfers.upload(session.server, session.token, f.name, new Uint8Array(await f.arrayBuffer()), props.pins),
    load: (fileId: string, size: number) => transfers.download(session.server, session.token, 'image', fileId, size, props.pins),
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }), [session.server, session.token, transfers]);

  function pickFiles() {
    const input = document.createElement('input');
    input.type = 'file';
    input.multiple = true;
    input.onchange = () => { if (input.files) void uploadFiles(input.files); };
    input.click();
  }

  function sendMessage() {
    const text = compose.trim();
    if (!text) return;
    sync.create({ kind: 'message', title: shortTitle(text), payload: { text }, parentId: folderId, viewedMode: settings.defaultViewedMode });
    setCompose('');
  }

  function deleteBlock(b: Block) {
    const ids = sync.delete(b.id);
    onToast(`已移到回收站：“${b.title || kindLabel(b.kind)}”`, { label: '撤销', run: () => sync.restoreAll(ids) });
  }

  // 新建菜单：与 App 相同的五项（消息 / 笔记 / 文件 / 文件夹 / 任务）
  const createItems: Array<{ key: string; label: string; icon: ReactNode; run: () => void }> = [
    { key: 'message', label: '消息', icon: <Icons.message size={16} />, run: () => setTimeout(() => composeInput.current?.focus(), 0) },
    { key: 'page', label: '笔记', icon: <Icons.page size={16} />, run: () => { const p = sync.create({ kind: 'page', title: '', parentId: folderId, viewedMode: settings.defaultViewedMode }); navigate({ name: 'page', id: p.id }); } },
    { key: 'file', label: '文件', icon: <Icons.file size={16} />, run: pickFiles },
    { key: 'folder', label: '文件夹', icon: <Icons.folder size={16} />, run: () => { void askText('文件夹名称', { ok: '创建' }).then((name) => { if (name) sync.create({ kind: 'folder', title: name.trim(), parentId: folderId, viewedMode: settings.defaultViewedMode, payload: { icon: 'folder' } }); }); } },
    { key: 'task', label: '任务', icon: <Icons.task size={16} />, run: () => navigate({ name: 'tasks', create: true }) },
  ];

  const plusAnchor = (): { style: CSSProperties; anchor: { x: number; y: number } } => {
    const r = fabRef.current?.getBoundingClientRect();
    if (!r) return { style: { right: 16, bottom: 80 }, anchor: { x: window.innerWidth - 16, y: window.innerHeight - 80 } };
    return {
      style: { right: Math.max(12, window.innerWidth - r.right), bottom: window.innerHeight - r.top + 8 },
      anchor: { x: r.left + r.width / 2, y: r.top },
    };
  };

  const sideContent = (
    <>
      <div className="side-head">
        <span className="avatar" aria-hidden>{session.username.slice(0, 1).toUpperCase()}</span>
        <div className="grow">
          <div className="name">{session.username}</div>
          <ConnStatus sync={sync} />
        </div>
        {/* 与 App 侧边栏一致：浅色 / 深色快捷切换（再点一次深色回到跟随系统） */}
        <div className="theme-btns">
          <button className={`icon-btn ${settings.theme === 'light' ? 'on' : ''}`} aria-label="浅色模式" title="浅色模式" onClick={() => props.updateSettings({ theme: settings.theme === 'light' ? 'dark' : 'light' })}><Icons.sun size={16} /></button>
          <button className={`icon-btn ${settings.theme === 'dark' ? 'on' : ''}`} aria-label="深色模式" title="深色模式" onClick={() => props.updateSettings({ theme: settings.theme === 'dark' ? 'system' : 'dark' })}><Icons.moon size={16} /></button>
        </div>
      </div>
      <button className="side-search" onClick={() => { setDrawer(false); setSwitcher(true); }} aria-label="搜索">
        <Icons.search size={14} /><span>搜索</span><kbd>{/Mac|iPhone|iPad/.test(navigator.platform) ? '⌘K' : 'Ctrl K'}</kbd>
      </button>
      <div className="sidebar-scroll">
        <nav className="side-nav" aria-label="导航">
          <SideItem icon={<Icons.message size={17} />} label="收件箱" active={!isOverlay(route) && !folderId} onClick={() => navigate({ name: 'inbox' })} count={sync.visible().filter((b) => !b.parent_id && b.kind !== 'text' && !isViewed(b) && !isCompleted(b)).length || undefined} />
          <SideItem icon={<Icons.task size={17} />} label="任务" active={route.name === 'tasks'} onClick={() => navigate({ name: 'tasks' })} />
          <SideItem icon={<Icons.calendar size={17} />} label="日历" active={route.name === 'calendar'} onClick={() => navigate({ name: 'calendar' })} />
          <SideItem icon={<Icons.settings size={17} />} label="设置" active={route.name === 'settings'} onClick={() => navigate({ name: 'settings' })} />
          <SideItem icon={<Icons.trash size={17} />} label="回收站" active={route.name === 'trash'} onClick={() => navigate({ name: 'trash' })} count={sync.trash.length || undefined} />
          <SideItem icon={<Icons.transfer size={17} />} label="传输" active={route.name === 'transfers'} onClick={() => navigate({ name: 'transfers' })} count={transfers.active.length || undefined} />
        </nav>
        <div className="section-h with-add">页面
          <button className="icon-btn" aria-label="新建页面" title="新建页面" onClick={() => { const p = sync.create({ kind: 'page', title: '', parentId: null, viewedMode: settings.defaultViewedMode }); navigate({ name: 'page', id: p.id }); }}><Icons.plus size={14} /></button>
        </div>
        {sync.visible().filter((b) => b.kind === 'page' && !b.parent_id).map((p) => (
          <button key={p.id} className={`page-item ${route.name === 'page' && route.id === p.id ? 'active' : ''}`} onClick={() => navigate({ name: 'page', id: p.id })}>
            {typeof p.payload.icon === 'string' && p.payload.icon ? <span style={{ width: 15, textAlign: 'center' }}>{p.payload.icon}</span> : <Icons.page size={15} />}
            <span style={{ overflow: 'hidden', textOverflow: 'ellipsis' }}>{p.title || '无标题'}</span>
          </button>
        ))}
      </div>
    </>
  );

  const overlay = isOverlay(route);
  const swap = useRef<{ key: string; open: boolean }>({ key: '', open: false });
  const key = routeKey(route);
  const isSwap = overlay && swap.current.open && swap.current.key !== key;
  useEffect(() => { swap.current = { key, open: overlay }; });

  const ctxBlock = ctx ? sync.byId(ctx.id) : undefined;
  const plus = plusOpen ? plusAnchor() : null;

  return (
    <div
      className={`shell ${wide ? '' : 'no-side'} ${covered && overlay ? 'covered' : ''}`}
      onDragOver={(e) => e.preventDefault()}
      onDrop={(e) => { e.preventDefault(); if (e.dataTransfer.files.length) void uploadFiles(e.dataTransfer.files); }}
    >
      {wide && <aside className="sidebar material">{sideContent}</aside>}
      <main className="main">
        <div className="inbox-pane" ref={inboxPane}>
          <header className="topbar material-blur">
            <div className="left">
              {!wide && <button className="icon-btn" onClick={() => setDrawer(true)} aria-label="菜单"><Icons.list /></button>}
              {folderId && <button className="icon-btn" onClick={goBack} aria-label="返回"><Icons.back /></button>}
            </div>
            <div className="brand">
              <h1>{folder ? folder.title || '文件夹' : 'SyncNotes'}</h1>{/* 与 App 主页标题一致 */}
              {!wide && <ConnStatus sync={sync} />}
            </div>
            <div className="right">
              {!wide && <button className="icon-btn" onClick={() => navigate({ name: 'settings' })} aria-label="设置"><Icons.settings /></button>}
            </div>
          </header>
          <div className="toolbar">
            {FILTERS.map((f) => (
              <button key={f.key} className={`pill ${filter === f.key ? 'active' : ''}`} aria-pressed={filter === f.key} onClick={() => setFilter(f.key)}>{f.label}</button>
            ))}
            <div className="search-wrap">
              <Icons.search size={15} />
              <input className="search" placeholder="搜索" aria-label="搜索" value={query} onChange={(e) => setQuery(e.target.value)} />
            </div>
            {wide && (
              <button className="icon-btn" aria-label={settings.inboxView === 'canvas' ? '切换到列表' : '切换到画布'} title={settings.inboxView === 'canvas' ? '切换到列表' : '切换到画布'} onClick={() => props.updateSettings({ inboxView: settings.inboxView === 'canvas' ? 'list' : 'canvas' })}>
                {settings.inboxView === 'canvas' ? <Icons.list /> : <Icons.canvas />}
              </button>
            )}
            {wide && settings.inboxView === 'canvas' && <button className="icon-btn" aria-label="整理排列" title="整理排列" onClick={() => arrange(sync, open)}><Icons.arrange /></button>}
          </div>
          <div className="inbox">
            {open.length === 0 && done.length === 0 && <div className="empty">{query ? '没有匹配的内容' : '还没有内容。在下方发一条消息，或点加号新建。'}</div>}
            {settings.inboxView === 'list' || !wide ? (
              <div className="grid">
                {open.map((b) => (
                  <Card key={b.id} block={b} preview={previewOf(b, sync)} progress={isTaskBlock(b) ? taskProgress(b, blockMap) : null} onOpen={openBlock} onCtx={openCtx} />
                ))}
              </div>
            ) : (
              <Canvas items={open} sync={sync} onOpen={openBlock} onCtx={openCtx} />
            )}
            {done.length > 0 && (
              <>
                <div className="section-h">已完成 · {done.length}</div>
                <div className="grid">
                  {done.map((b) => (
                    <Card key={b.id} block={b} preview={previewOf(b, sync)} progress={isTaskBlock(b) ? taskProgress(b, blockMap) : null} onOpen={openBlock} onCtx={openCtx} />
                  ))}
                </div>
              </>
            )}
          </div>
          <form className="composer material-blur" onSubmit={(e) => { e.preventDefault(); sendMessage(); }}>
            <input ref={composeInput} className="field" placeholder="快速发送消息…" aria-label="快速发送消息" value={compose} onChange={(e) => setCompose(e.target.value)} />
            <button ref={fabRef} className="fab" type="button" onClick={() => setPlusOpen(true)} aria-label="新建" aria-haspopup="menu"><Icons.plus /></button>
          </form>
        </div>

        <PageLayer open={overlay} radius={wide ? 16 : 0} behind={() => inboxPane.current} onCovered={setCovered}>
          <div className={`page-slot ${isSwap ? 'swap' : ''}`} key={key}>
            {route.name === 'note' && <NoteEditor sync={sync} block={route.id ? sync.byId(route.id) ?? null : null} parentId={route.parentId ?? folderId} onClose={goBack} />}
            {route.name === 'page' && sync.byId(route.id) && (
              <PageEditor sync={sync} page={sync.byId(route.id)!} onClose={goBack} onOpenPage={(id) => navigate({ name: 'page', id })} files={fileIO} />
            )}
            {route.name === 'tasks' && <TasksPage sync={sync} tick={props.tick} focus={route.focus} create={route.create} parentId={folderId} defaultViewedMode={settings.defaultViewedMode} onClose={goBack} />}
            {route.name === 'calendar' && <CalendarPage sync={sync} tick={props.tick} focus={route.focus} onClose={goBack} />}
            {route.name === 'trash' && <TrashPage sync={sync} onClose={goBack} onToast={onToast} />}
            {route.name === 'transfers' && <TransfersPage transfers={transfers} onClose={goBack} />}
            {route.name === 'settings' && (
              <SettingsPage session={session} sync={sync} settings={settings} updateSettings={props.updateSettings} pins={props.pins} transfers={transfers} onClose={goBack} onSignOut={props.onSignOut} onToast={onToast} onRecovery={props.onRecovery} onOpenTrash={() => navigate({ name: 'trash' })} />
            )}
          </div>
        </PageLayer>
      </main>

      {/* 手机 / 平板：侧边栏作为抽屉，从左边滑入，四周留边，后面的内容透出来 */}
      <Popup open={drawer && !wide} onClose={() => setDrawer(false)} kind="drawer" label="导航">
        <aside className="drawer popup-card" role="dialog" aria-modal="true" aria-label="导航">{sideContent}</aside>
      </Popup>

      <QuickSwitcher open={switcher} onClose={() => setSwitcher(false)} sync={sync} onOpen={(id) => openBlock(id)} />

      <Popup open={plusOpen} onClose={() => setPlusOpen(false)} kind="menu" label="新建" anchor={plus?.anchor}>
        <div className="menu popup-card" role="menu" style={plus?.style}>
          {createItems.map((it) => (
            <button key={it.key} role="menuitem" className="side-item" data-testid={`create-${it.key}`} onClick={() => { setPlusOpen(false); it.run(); }}>{it.icon} {it.label}</button>
          ))}
        </div>
      </Popup>

      <Popup open={!!ctx && !!ctxBlock} onClose={() => setCtx(null)} kind="menu" label="上下文菜单" anchor={ctx ? { x: ctx.x, y: ctx.y } : undefined}>
        {ctx && ctxBlock && (
          <ContextMenu
            x={ctx.x}
            y={ctx.y}
            block={ctxBlock}
            sync={sync}
            onClose={() => setCtx(null)}
            onOpen={() => openBlock(ctxBlock.id)}
            onDownload={(b) => void downloadBlock(b)}
            onDelete={deleteBlock}
            onMove={(b) => setMoveFor(b.id)}
            onToast={onToast}
          />
        )}
      </Popup>

      <MoveDialog sync={sync} id={moveFor} onClose={() => setMoveFor(null)} onToast={onToast} />
    </div>
  );
}

function SideItem({ icon, label, active, onClick, count }: { icon: ReactNode; label: string; active: boolean; onClick: () => void; count?: number }) {
  return (
    <button className={`side-item ${active ? 'active' : ''}`} aria-current={active ? 'page' : undefined} onClick={onClick}>
      {icon}
      <span>{label}</span>
      {count != null && <span className="count">{count}</span>}
    </button>
  );
}

function ConnStatus({ sync }: { sync: SyncEngine }) {
  const s = sync.connState;
  const label = s === 'online' ? '已连接' : s === 'connecting' ? '连接中' : s === 'authError' ? '需要重新登录' : '离线';
  const cls = s === 'online' ? 'on' : s === 'connecting' ? 'warn' : 'off';
  return (
    <div className="status" aria-label={`连接状态：${label}`}>
      <span className={`dot ${cls}`} />
      {label}
      {sync.pendingCount ? ` · ${sync.pendingCount} 待同步` : ''}
    </div>
  );
}

function executeLabel(b: Block): string {
  if (b.kind === 'message') return '复制';
  if (b.kind === 'file') return '下载';
  return '打开';
}

function ContextMenu({ x, y, block, sync, onClose, onOpen, onDownload, onDelete, onMove, onToast }: {
  x: number;
  y: number;
  block: Block;
  sync: SyncEngine;
  onClose: () => void;
  onOpen: () => void;
  onDownload: (b: Block) => void;
  onDelete: (b: Block) => void;
  onMove: (b: Block) => void;
  onToast: (s: string) => void;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const [pos, setPos] = useState({ left: x, top: y });
  const [colors, setColors] = useState(false);
  // 菜单永远离屏幕边至少 12px（不贴边）
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const r = el.getBoundingClientRect();
    const m = 12;
    setPos({ left: Math.max(m, Math.min(x, window.innerWidth - r.width - m)), top: Math.max(m, Math.min(y, window.innerHeight - r.height - m)) });
  }, [x, y, colors]);
  const completed = isTaskBlock(block) ? String(block.payload.status) === 'done' : isCompleted(block);
  const color = stickyColorOf(block);
  const viewed = isViewed(block);
  const act = (f: () => void) => () => { f(); onClose(); };
  return (
    <div ref={ref} className="ctx popup-card" role="menu" aria-label={block.title || kindLabel(block.kind)} style={{ left: pos.left, top: pos.top }}>
      <div className="menu-header">{block.title || kindLabel(block.kind)}</div>
      <button className="side-item" role="menuitem" onClick={act(() => {
        if (block.kind === 'message') { void navigator.clipboard?.writeText(String(block.payload.text ?? '')); onToast('已复制'); }
        else if (block.kind === 'file') onDownload(block);
        else onOpen();
      })}>{block.kind === 'file' ? <Icons.download size={16} /> : block.kind === 'message' ? <Icons.copy size={16} /> : <KindIcon kind={block.kind} />} {executeLabel(block)}</button>
      <button className="side-item" role="menuitem" onClick={act(() => {
        if (block.kind === 'message') {
          void askText('编辑消息', { ok: '保存' }).then((t) => { if (t) sync.update(block.id, { title: shortTitle(t), payload: { ...block.payload, text: t } }); });
        } else if (block.kind === 'folder' || block.kind === 'file') {
          void askText('重命名', { ok: '保存' }).then((t) => { if (t) sync.update(block.id, { title: t.trim() }); });
        } else onOpen();
      })}><Icons.note size={16} /> 编辑</button>
      <button className="side-item" role="menuitem" data-testid="menuComplete" onClick={act(() => {
        if (isTaskBlock(block)) sync.update(block.id, { payload: toggledTaskPayload(block) });
        else toggleComplete(sync, block);
      })}>{completed ? <Icons.circle size={16} /> : <Icons.checkCircle size={16} />} {completed ? '取消完成' : '标为已完成'}</button>
      <div className="menu-sep" />
      <button className="side-item" role="menuitem" onClick={() => setColors((v) => !v)}>
        <span className="cal-dot" style={{ background: color.color ?? 'var(--fill2)', width: 12, height: 12 }} /> {color.tag ? `优先级：${color.tag}…` : '优先级与颜色…'}
      </button>
      {colors && (
        <div style={{ display: 'flex', gap: 6, padding: '4px 10px 8px', flexWrap: 'wrap' }}>
          {STICKY_COLORS.map((c) => (
            <button key={c.key} aria-label={c.label} title={c.label} className="icon-btn" style={{ minWidth: 30, height: 30, padding: 0, borderRadius: 15, background: c.color ?? 'var(--fill2)', outline: color.key === c.key ? '2px solid var(--accent)' : undefined }}
              onClick={act(() => {
                const payload = { ...block.payload };
                if (c.key === 'default') delete payload.sticky_color;
                else payload.sticky_color = c.key;
                delete payload.priority;
                sync.update(block.id, { payload });
              })} />
          ))}
        </div>
      )}
      <button className="side-item" role="menuitem" onClick={act(() => sync.setViewed(block.id, !viewed))}>{viewed ? <Icons.circle size={16} /> : <Icons.check size={16} />} {viewed ? '标为未读' : '标为已读'}</button>
      <button className="side-item" role="menuitemcheckbox" aria-checked={block.viewed_mode === 'global'} onClick={act(() => sync.update(block.id, { viewedMode: block.viewed_mode === 'global' ? 'per_device' : 'global' }))}>
        <Icons.globe size={16} /> 全局已读 {block.viewed_mode === 'global' && <span style={{ marginLeft: 'auto', display: 'inline-flex' }}><Icons.check size={14} /></span>}
      </button>
      <button className="side-item" role="menuitem" onClick={act(() => onMove(block))}><Icons.folder size={16} /> 移动到…</button>
      <div className="menu-sep" />
      <button className="side-item danger" role="menuitem" data-testid="menuDelete" onClick={act(() => onDelete(block))}><Icons.trash size={16} /> 删除</button>
    </div>
  );
}

function MoveDialog({ sync, id, onClose, onToast }: { sync: SyncEngine; id: string | null; onClose: () => void; onToast: (s: string) => void }) {
  const b = id ? sync.byId(id) : undefined;
  const banned = new Set(id ? [id, ...sync.descendantIds(id)] : []);
  const folders = sync.visible().filter((f) => f.kind === 'folder' && !banned.has(f.id));
  return (
    <Popup open={!!b} onClose={onClose} kind="sheet" label="移动到">
      <div className="dialog-wrap">
        <div className="dialog popup-card" role="dialog" aria-modal="true" aria-label="移动到">
          <div className="sheet-handle" />
          <h3>移动到…</h3>
          <div className="stack" style={{ gap: 2 }}>
            <button className="side-item" disabled={!b?.parent_id} onClick={() => { if (b) { sync.update(b.id, { moveToRoot: true }); onToast('已移到收件箱'); } onClose(); }}><Icons.message size={16} /> 收件箱</button>
            {folders.map((f) => (
              <button key={f.id} className="side-item" disabled={b?.parent_id === f.id} onClick={() => { if (b) { sync.update(b.id, { parentId: f.id }); onToast(`已移到「${f.title || '文件夹'}」`); } onClose(); }}><Icons.folder size={16} /> {f.title || '文件夹'}</button>
            ))}
          </div>
          <div className="dialog-actions"><button className="ghost" onClick={onClose}>取消</button></div>
        </div>
      </div>
    </Popup>
  );
}
