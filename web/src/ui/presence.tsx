import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { createPortal } from 'react-dom';
import { DUR, EASE, containerTransformFrames, growFrames, peekOrigin, reverseOrRun, run, takeOrigin, type RectLike } from './motion';

/**
 * v0.8.4 浮层（与 App 同一套规则，见 docs/motion.md）：
 * - 铺满屏幕 / 内容区的页面（[PageLayer]）：不透明，从被点的卡片或按钮做容器变换长出来；
 * - 只盖住一部分的浮层（[Popup]：菜单、对话框、底部面板、抽屉）：后面的内容保持可见，只有淡压暗，
 *   浮层本身是实心卡片；
 * - 退出 = 进入倒放；打开过程中关闭会从当前进度原路退回。
 */

/** 打开时保持挂载，关闭时等 [onExit] 的动画结束再卸载。 */
function useExitPresence(open: boolean, onExit: () => Promise<void>) {
  const [mounted, setMounted] = useState(open);
  const exiting = useRef(false);
  useEffect(() => {
    if (open) {
      exiting.current = false;
      setMounted(true);
      return;
    }
    if (!mounted || exiting.current) return;
    exiting.current = true;
    let alive = true;
    void onExit().then(() => {
      if (alive && exiting.current) setMounted(false);
    });
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);
  return open || mounted;
}

// ------------------------------------------------------------------ page layer

/**
 * 全屏（手机）/ 铺满内容区（桌面）的页面层。不透明；进入时从原点做容器变换，内容按宽度等比缩放并淡入；
 * 下层只加淡压暗，结束后被完全挡住。
 */
export function PageLayer({
  open,
  children,
  radius = 0,
  behind,
  onCovered,
}: {
  open: boolean;
  children: ReactNode;
  radius?: number;
  /** 被盖住的内容（收件箱）：与容器同一时钟淡出，盖住后隐藏；关闭时倒放淡回。 */
  behind?: () => HTMLElement | null;
  onCovered?: (covered: boolean) => void;
}) {
  const card = useRef<HTMLDivElement>(null);
  const content = useRef<HTMLDivElement>(null);
  const origin = useRef<RectLike | null>(null);
  const anims = useRef<Animation[]>([]);
  const last = useRef<ReactNode>(children);
  if (open) last.current = children;
  const behindFrames: Keyframe[] = [{ opacity: 1 }, { opacity: 0 }];

  const frames = () => {
    const el = card.current!;
    const r = el.getBoundingClientRect();
    return containerTransformFrames(origin.current, { left: r.left, top: r.top, width: r.width, height: r.height }, { fromRadius: 16, toRadius: radius });
  };

  const mounted = useExitPresence(open, async () => {
    if (!card.current) return;
    onCovered?.(false);
    const f = frames();
    const [ac, at, ab] = anims.current;
    const be = behind?.() ?? null;
    await Promise.all([
      reverseOrRun(ac, card.current, f.container, DUR.pageExit),
      reverseOrRun(at, content.current, f.content, DUR.pageExit),
      reverseOrRun(ab, be, behindFrames, DUR.pageExit, EASE.emphasized),
    ]);
    be?.getAnimations().forEach((a) => a.cancel());
  });

  useLayoutEffect(() => {
    if (!open || !card.current) return;
    origin.current = takeOrigin();
    const f = frames();
    const be = behind?.() ?? null;
    const list = [
      run(card.current, f.container, DUR.pageEnter),
      run(content.current, f.content, DUR.pageEnter),
      run(be, behindFrames, DUR.pageEnter, { easing: EASE.emphasized }),
    ];
    anims.current = list.filter((a): a is Animation => !!a);
    const done = list[0]?.finished ?? Promise.resolve();
    void done.then(() => { if (card.current) onCovered?.(true); }, () => undefined);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);

  if (!mounted) return null;
  return (
    <div className="page-layer" data-state={open ? 'in' : 'out'}>
      <div ref={card} className="page-layer-card" style={{ borderRadius: radius }}>
        <div ref={content} className="page-layer-content">
          {open ? children : last.current}
        </div>
      </div>
    </div>
  );
}

// ------------------------------------------------------------------ popups

export type PopupKind = 'menu' | 'dialog' | 'sheet' | 'drawer';

const stack: Array<{ close?: () => void }> = [];

function isPhone() {
  return typeof window !== 'undefined' && window.innerWidth < 600;
}

function framesFor(kind: PopupKind, cardEl: HTMLElement, origin: RectLike | null, anchor?: { x: number; y: number }) {
  const r = cardEl.getBoundingClientRect();
  if (kind === 'menu') {
    const ax = anchor ? anchor.x - r.left : 0;
    const ay = anchor ? anchor.y - r.top : 0;
    return {
      transformOrigin: `${Math.round(Math.min(Math.max(ax, 0), r.width))}px ${Math.round(Math.min(Math.max(ay, 0), r.height))}px`,
      frames: [
        { offset: 0, transform: 'scale(0.85)', opacity: 0 },
        { offset: 0.25, opacity: 1 }, // 约 50ms 后就是实心卡片
        { offset: 1, transform: 'scale(1)', opacity: 1 },
      ] as Keyframe[],
      enter: DUR.menuEnter,
      exit: DUR.menuExit,
    };
  }
  if (kind === 'sheet' && isPhone()) {
    return {
      transformOrigin: '50% 100%',
      frames: [
        { offset: 0, transform: `translate3d(0, calc(100% + 24px), 0)` },
        { offset: 1, transform: 'translate3d(0, 0, 0)' },
      ] as Keyframe[],
      enter: DUR.dialogEnter,
      exit: DUR.dialogExit,
    };
  }
  if (kind === 'drawer') {
    return {
      transformOrigin: '0 50%',
      frames: [
        { offset: 0, transform: `translate3d(calc(-100% - 24px), 0, 0)` },
        { offset: 1, transform: 'translate3d(0, 0, 0)' },
      ] as Keyframe[],
      enter: DUR.dialogEnter,
      exit: DUR.dialogExit,
    };
  }
  const g = growFrames(origin, { left: r.left, top: r.top, width: r.width, height: r.height });
  return { transformOrigin: g.transformOrigin, frames: g.frames, enter: DUR.dialogEnter, exit: DUR.dialogExit };
}

/**
 * 部分覆盖的浮层。后面的内容保持可见：菜单不压暗，其它只加淡压暗（--scrim），不模糊。
 * children 里必须有一个 `.popup-card`（实心卡片），动画作用在它上面。
 */
export function Popup({
  open,
  onClose,
  children,
  label,
  kind = 'dialog',
  anchor,
}: {
  open: boolean;
  onClose?: () => void;
  children: ReactNode;
  label?: string;
  kind?: PopupKind;
  anchor?: { x: number; y: number };
}) {
  const root = useRef<HTMLDivElement>(null);
  const scrim = useRef<HTMLDivElement>(null);
  const origin = useRef<RectLike | null>(null);
  const anims = useRef<Animation[]>([]);
  const restoreFocus = useRef<Element | null>(null);
  const last = useRef<ReactNode>(children);
  if (open) last.current = children;
  const entry = useRef<{ close?: () => void }>({});
  entry.current.close = onClose;

  const cardEl = () => root.current?.querySelector<HTMLElement>('.popup-card') ?? null;
  const scrimFrames: Keyframe[] = [{ opacity: 0 }, { opacity: 1 }];

  const mounted = useExitPresence(open, async () => {
    const el = cardEl();
    if (!el) return;
    const f = framesFor(kind, el, origin.current, anchor);
    const [ac, as] = anims.current;
    await Promise.all([
      reverseOrRun(ac, el, f.frames, f.exit, EASE.decelerate), // 同一曲线倒放 = 真正的倒放（时间上是加速离场）
      reverseOrRun(as, scrim.current, scrimFrames, f.exit),
    ]);
    // 只在焦点还留在浮层里（或丢到 body）时还原，避免关闭动画结束时抢走用户已经移到别处的焦点
    const ae = document.activeElement;
    const lost = !ae || ae === document.body || !!root.current?.contains(ae);
    if (lost && restoreFocus.current instanceof HTMLElement && restoreFocus.current.isConnected) restoreFocus.current.focus({ preventScroll: true });
  });

  useLayoutEffect(() => {
    if (!open) return;
    const el = cardEl();
    if (!el) return;
    origin.current = peekOrigin();
    restoreFocus.current = document.activeElement;
    const f = framesFor(kind, el, origin.current, anchor);
    el.style.transformOrigin = f.transformOrigin;
    anims.current = [
      run(el, f.frames, f.enter, { easing: EASE.decelerate }),
      run(scrim.current, scrimFrames, f.enter),
    ].filter((a): a is Animation => !!a);
    const focusable = el.querySelector<HTMLElement>('input, textarea, select, [autofocus]');
    if (focusable) setTimeout(() => focusable.focus({ preventScroll: true }), 0);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open]);

  useEffect(() => {
    if (!open) return;
    const e = entry.current;
    stack.push(e);
    const onKey = (ev: KeyboardEvent) => {
      if (ev.key === 'Escape' && stack[stack.length - 1] === e) {
        ev.stopPropagation();
        e.close?.();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('keydown', onKey);
      const i = stack.indexOf(e);
      if (i >= 0) stack.splice(i, 1);
    };
  }, [open]);

  if (!mounted) return null;
  return createPortal(
    <div ref={root} className={`popup-root kind-${kind === 'sheet' && !isPhone() ? 'dialog' : kind}`} data-state={open ? 'in' : 'out'} aria-label={label}>
      <div ref={scrim} className="popup-scrim" onClick={(e) => { e.stopPropagation(); onClose?.(); }} />
      {open ? children : last.current}
    </div>,
    document.body,
  );
}

/** 内容区切换：保留即将离开的一页做共享轴退场，和新页交叉，避免旧页瞬间卸下造成闪屏。 */
export function ViewSwitch({ id, children }: { id: string; children: ReactNode }) {
  const prev = useRef<{ id: string; children: ReactNode }>({ id, children });
  const [leaving, setLeaving] = useState<{ id: string; children: ReactNode } | null>(null);

  useLayoutEffect(() => {
    if (prev.current.id === id) {
      prev.current = { id, children };
      return;
    }
    const outgoing = prev.current;
    prev.current = { id, children };
    setLeaving(outgoing);
    document.documentElement.classList.add('motion-active');
    const ms = DUR.pageEnter;
    const t = window.setTimeout(() => {
      setLeaving(null);
      document.documentElement.classList.remove('motion-active');
    }, ms);
    return () => window.clearTimeout(t);
  }, [id, children]);

  return (
    <div className="view-switch">
      {leaving && (
        <div key={leaving.id} className="page-slot view-switch-out" aria-hidden>
          {leaving.children}
        </div>
      )}
      <div key={id} className={`page-slot ${leaving ? 'view-switch-in' : ''}`}>
        {children}
      </div>
    </div>
  );
}
