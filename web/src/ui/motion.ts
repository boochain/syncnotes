/**
 * 网页版动效（v0.8.3），与 App `app/lib/ui/motion.dart` 同一套规则：
 * - 浮层从触发它的地方长出来：全屏页面做容器变换（M3 container transform），菜单从锚点缩放，
 *   对话框从触发按钮方向放大，底部面板从底边滑入，抽屉从侧边滑入；
 * - 退出就是进入的倒放（同一组关键帧 reverse）；
 * - 只动 transform / opacity（圆角只在容器层做绘制级插值，不触发布局）。
 * 时长 / 曲线读 tokens.css（v0.8.4：页面 250/200，对话框 250/200，菜单 200/150）。逐帧验收：URL 加 `?animSlow=4` 或 localStorage `SYNCNOTES_ANIM_SLOW=4`。
 */

export const DUR = {
  short2: 100,
  short3: 150,
  short4: 200,
  medium1: 250,
  medium2: 300,
  medium4: 400,
  pageEnter: 250,
  pageExit: 200,
  dialogEnter: 250,
  dialogExit: 200,
  menuEnter: 200,
  menuExit: 150,
} as const;
export const EASE = {
  emphasized: 'cubic-bezier(0.2, 0, 0, 1)',
  decelerate: 'cubic-bezier(0.05, 0.7, 0.1, 1)',
  accelerate: 'cubic-bezier(0.3, 0, 0.8, 0.15)',
  standard: 'cubic-bezier(0.2, 0, 0, 1)',
} as const;

export function animSlow(): number {
  try {
    const q = new URLSearchParams(window.location.search).get('animSlow');
    const v = Number(q ?? localStorage.getItem('SYNCNOTES_ANIM_SLOW') ?? '1');
    return Number.isFinite(v) && v >= 1 && v <= 20 ? v : 1;
  } catch {
    return 1;
  }
}

export function reducedMotion(): boolean {
  return typeof window !== 'undefined' && !!window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
}

export function dur(ms: number): number {
  return reducedMotion() ? 0 : ms * animSlow();
}

export interface RectLike {
  left: number;
  top: number;
  width: number;
  height: number;
}

// ---------------------------------------------------------------- tap origin

let lastRect: RectLike | null = null;
let lastAt = 0;
const MAX_AGE = 1200;

/** 可以当原点的元素：按钮、链接、卡片、列表行（data-origin 优先）。 */
const ORIGIN_SELECTOR = '[data-origin], button, a, [role="button"], .card, .sticky, .list-row, .task-row';

export function installTapOrigin(): void {
  if (typeof document === 'undefined' || (window as unknown as { __snOrigin?: boolean }).__snOrigin) return;
  (window as unknown as { __snOrigin?: boolean }).__snOrigin = true;
  document.addEventListener(
    'pointerdown',
    (e) => {
      const t = e.target instanceof Element ? e.target.closest(ORIGIN_SELECTOR) : null;
      if (t) {
        const r = t.getBoundingClientRect();
        lastRect = { left: r.left, top: r.top, width: r.width, height: r.height };
      } else {
        lastRect = { left: e.clientX - 20, top: e.clientY - 20, width: 40, height: 40 };
      }
      lastAt = performance.now();
    },
    { capture: true, passive: true },
  );
  document.addEventListener(
    'keydown',
    (e) => {
      // 键盘触发（Enter / 空格）时用当前焦点元素作原点
      if (e.key !== 'Enter' && e.key !== ' ') return;
      const el = document.activeElement;
      if (el && el !== document.body) {
        const r = el.getBoundingClientRect();
        lastRect = { left: r.left, top: r.top, width: r.width, height: r.height };
        lastAt = performance.now();
      }
    },
    { capture: true },
  );
}

/** 取走最近的原点（只用一次）；过期返回 null。 */
export function takeOrigin(): RectLike | null {
  const r = lastRect;
  lastRect = null;
  if (!r || performance.now() - lastAt > MAX_AGE) return null;
  return r;
}

export function peekOrigin(): RectLike | null {
  if (!lastRect || performance.now() - lastAt > MAX_AGE) return null;
  return lastRect;
}

// ---------------------------------------------------------------- keyframes

const cubic = (p1x: number, p1y: number, p2x: number, p2y: number) => (x: number) => {
  // 牛顿迭代求 t，再算 y（与 Flutter Cubic 相同）
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  let t = x;
  for (let i = 0; i < 8; i++) {
    const cx = 3 * p1x * t * (1 - t) ** 2 + 3 * p2x * t * t * (1 - t) + t ** 3 - x;
    const dx = 3 * p1x * (1 - t) ** 2 + 6 * (p2x - p1x) * t * (1 - t) + 3 * (1 - p2x) * t * t;
    if (Math.abs(cx) < 1e-5 || dx === 0) break;
    t -= cx / dx;
  }
  t = Math.min(1, Math.max(0, t));
  return 3 * p1y * t * (1 - t) ** 2 + 3 * p2y * t * t * (1 - t) + t ** 3;
};
export const emphasized = cubic(0.2, 0, 0, 1);

/**
 * 容器变换关键帧（烘焙了 emphasized 曲线，帧间线性）：
 * 容器从 origin 矩形长到 target，圆角 fromRadius → toRadius（按缩放修正，看起来始终是圆角而不是椭圆）。
 * 内容层做反向缩放，使内容按宽度等比缩放跟随容器（不变形），并在 15%–55% 淡入。
 * 没有 origin：整页从尾侧边缘滑入，不淡入。
 */
export function containerTransformFrames(
  origin: RectLike | null,
  target: RectLike,
  opts: { fromRadius?: number; toRadius?: number; steps?: number } = {},
): { container: Keyframe[]; content: Keyframe[]; scrim: Keyframe[] } {
  const steps = opts.steps ?? 16;
  const r0 = opts.fromRadius ?? 16;
  const r1 = opts.toRadius ?? 0;
  const container: Keyframe[] = [];
  const content: Keyframe[] = [];
  const scrim: Keyframe[] = [];
  for (let i = 0; i <= steps; i++) {
    const offset = i / steps;
    const t = emphasized(offset);
    scrim.push({ offset, opacity: t });
    if (!origin) {
      container.push({ offset, transform: `translate3d(${((1 - t) * 100).toFixed(3)}%, 0, 0)`, borderRadius: `${r1}px` });
      content.push({ offset, transform: 'none', opacity: 1 });
      continue;
    }
    const left = origin.left + (target.left - origin.left) * t;
    const top = origin.top + (target.top - origin.top) * t;
    const w = Math.max(1, origin.width + (target.width - origin.width) * t);
    const h = Math.max(1, origin.height + (target.height - origin.height) * t);
    const sx = w / target.width;
    const sy = h / target.height;
    const dx = left - target.left;
    const dy = top - target.top;
    const r = r0 + (r1 - r0) * t;
    container.push({
      offset,
      transform: `translate3d(${dx.toFixed(2)}px, ${dy.toFixed(2)}px, 0) scale(${sx.toFixed(5)}, ${sy.toFixed(5)})`,
      borderRadius: `${(r / sx).toFixed(2)}px / ${(r / sy).toFixed(2)}px`,
    });
    // 内容：抵消容器的非等比缩放，只保留按宽度的等比缩放
    const fade = Math.min(1, Math.max(0, (offset - 0.15) / 0.4));
    content.push({ offset, transform: `scale(1, ${(sx / sy).toFixed(5)})`, opacity: 1 - (1 - fade) ** 2 });
  }
  return { container, content, scrim };
}

/** 浮层放大淡入（对话框 / 快速切换器）：从原点方向 0.8→1，前 20% 淡入。 */
export function growFrames(origin: RectLike | null, el: RectLike): { frames: Keyframe[]; transformOrigin: string } {
  const from = origin ? 0.8 : 0.9;
  let tox = '50%';
  let toy = '50%';
  if (origin) {
    const cx = origin.left + origin.width / 2 - el.left;
    const cy = origin.top + origin.height / 2 - el.top;
    tox = `${Math.round(cx)}px`;
    toy = `${Math.round(cy)}px`;
  }
  return {
    transformOrigin: `${tox} ${toy}`,
    frames: [
      { offset: 0, transform: `scale(${from})`, opacity: 0 },
      { offset: 0.2, opacity: 1 }, // 只在最初约 60ms 内变实心，之后整张卡片不透出下层文字
      { offset: 1, transform: 'scale(1)', opacity: 1 },
    ],
  };
}

/** 跑一组动画，返回 Animation（没有动画时返回 null）。reverse=true 时倒放同一组关键帧。 */
export function run(el: Element | null, frames: Keyframe[], ms: number, opts: { easing?: string; reverse?: boolean } = {}): Animation | null {
  if (!el || typeof (el as HTMLElement).animate !== 'function') return null;
  const d = dur(ms);
  if (d <= 0) return null;
  const a = (el as HTMLElement).animate(frames, {
    duration: d,
    easing: opts.easing ?? 'linear',
    fill: 'both',
    direction: opts.reverse ? 'reverse' : 'normal',
  });
  markActive(1);
  a.finished.then(
    () => {
      markActive(-1);
      // 进入结束后移除动画，元素回到自身样式（最后一帧就是自身样式）
      if (!opts.reverse) a.cancel();
    },
    () => markActive(-1),
  );
  return a;
}

/** 正在进行的进入动画被打断时，从当前进度原路倒放；否则新建一组倒放。 */
export function reverseOrRun(
  running: Animation | null | undefined,
  el: Element | null,
  frames: Keyframe[],
  ms: number,
  easing?: string,
): Promise<void> {
  if (running && running.playState === 'running') {
    running.reverse();
    return running.finished.then(() => undefined, () => undefined);
  }
  const a = run(el, frames, ms, { easing, reverse: true });
  return a ? a.finished.then(() => undefined, () => undefined) : Promise.resolve();
}

let active = 0;
/** 动画进行中给 <html> 打标记：背景流体在这期间暂停重绘，把 GPU 留给动画。 */
function markActive(d: number) {
  active = Math.max(0, active + d);
  document.documentElement.classList.toggle('motion-active', active > 0);
}
