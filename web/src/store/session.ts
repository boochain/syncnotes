import type { PinStore } from '../api/http';

const DEVICE = 'syncnotes-web-device-id';
const SESSION = 'syncnotes-web-session';
const PINS = 'syncnotes-web-pins';
const SETTINGS = 'syncnotes-web-settings';

export interface Session {
  server: string;
  token: string;
  userId: string;
  username: string;
  mustChangePassword: boolean;
  hasRecoveryCode: boolean;
}

export type ThemeMode = 'system' | 'light' | 'dark';
/** 与 App「外观」一致：标准 / 更通透 / 纯色（省电）。 */
export type GlassQuality = 'standard' | 'premium' | 'minimal';
export type BgPreset = 'default' | 'sea' | 'dusk' | 'paper' | 'ink';
export type InboxView = 'canvas' | 'list';
/** 与 App 收件箱筛选一致：全部 / 消息 / 页面（含旧 Markdown 笔记）/ 文件（含文件夹）。 */
export type FilterKind = 'all' | 'msg' | 'page' | 'file';

export interface UiSettings {
  theme: ThemeMode;
  /** 半透明材质 */
  material: boolean;
  /** 流体动态背景 */
  fluid: boolean;
  /** 材质浓度 0.22–0.88（与 App 同范围） */
  glassOpacity: number;
  quality: GlassQuality;
  preset: BgPreset;
  inboxView: InboxView;
  defaultViewedMode: 'per_device' | 'global';
  /** 新内容通知（浏览器通知，需授权） */
  notify: boolean;
}

export const defaultSettings: UiSettings = {
  theme: 'system',
  material: true,
  fluid: true,
  glassOpacity: 0.42,
  quality: 'standard',
  preset: 'default',
  inboxView: 'canvas',
  defaultViewedMode: 'per_device',
  notify: false,
};

/** v0.8.2 及更早的设置值迁移到 v0.8.3 的名字。 */
export function migrateSettings(raw: Record<string, unknown>): UiSettings {
  const s: Record<string, unknown> = { ...defaultSettings, ...raw };
  const q = raw.quality;
  if (q === 'high' || q === 'medium') s.quality = 'standard';
  else if (q === 'low' || q === 'off') s.quality = 'minimal';
  else if (q !== 'standard' && q !== 'premium' && q !== 'minimal') s.quality = 'standard';
  const op = Number(s.glassOpacity);
  s.glassOpacity = Number.isFinite(op) ? Math.min(0.88, Math.max(0.22, op)) : defaultSettings.glassOpacity;
  if (!['default', 'sea', 'dusk', 'paper', 'ink'].includes(String(s.preset))) s.preset = 'default';
  delete s.refraction;
  return s as unknown as UiSettings;
}

export function getDeviceId(): string {
  let id = localStorage.getItem(DEVICE);
  if (!id) {
    id = crypto.randomUUID();
    localStorage.setItem(DEVICE, id);
  }
  return id;
}

export function loadSession(): Session | null {
  try {
    const raw = localStorage.getItem(SESSION);
    if (!raw) return null;
    const j = JSON.parse(raw) as Session;
    if (!j.server || !j.token || !j.username) return null;
    return j;
  } catch {
    return null;
  }
}

export function saveSession(s: Session | null): void {
  if (!s) localStorage.removeItem(SESSION);
  else localStorage.setItem(SESSION, JSON.stringify(s));
}


export function loadSettings(): UiSettings {
  try {
    const raw = localStorage.getItem(SETTINGS);
    if (!raw) return { ...defaultSettings };
    return migrateSettings(JSON.parse(raw) as Record<string, unknown>);
  } catch {
    return { ...defaultSettings };
  }
}

export function saveSettings(s: UiSettings): void {
  localStorage.setItem(SETTINGS, JSON.stringify(s));
}

export function pinStore(): PinStore {
  const read = (): Record<string, string> => {
    try {
      return JSON.parse(localStorage.getItem(PINS) ?? '{}') as Record<string, string>;
    } catch {
      return {};
    }
  };
  return {
    get: (server) => read()[server],
    set: (server, hex) => {
      const all = read();
      all[server] = hex;
      localStorage.setItem(PINS, JSON.stringify(all));
    },
    clear: (server) => {
      const all = read();
      delete all[server];
      localStorage.setItem(PINS, JSON.stringify(all));
    },
  };
}

export async function loadRuntimeConfig(): Promise<{ defaultServer: string }> {
  try {
    const res = await fetch('./config.json', { cache: 'no-store' });
    if (!res.ok) return { defaultServer: '' };
    const j = (await res.json()) as { defaultServer?: string };
    return { defaultServer: (j.defaultServer ?? '').trim() };
  } catch {
    return { defaultServer: '' };
  }
}

export function deviceName(): string {
  const ua = navigator.userAgent;
  let os = '浏览器';
  if (/Windows/i.test(ua)) os = 'Windows';
  else if (/Mac OS X/i.test(ua)) os = 'macOS';
  else if (/Android/i.test(ua)) os = 'Android';
  else if (/iPhone|iPad/i.test(ua)) os = 'iOS';
  else if (/Linux/i.test(ua)) os = 'Linux';
  return `网页版 · ${os}`;
}
