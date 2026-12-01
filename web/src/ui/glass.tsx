import { useEffect, useRef, useState } from 'react';
import { mountFluid, type FluidHandle } from '../background/fluid';
import type { BgPreset, GlassQuality, UiSettings } from '../store/session';

/** 背景预设的色调（与 App GlassBackdrop.washFor 相同）。 */
export const PRESET_WASH: Record<BgPreset, string | null> = {
  default: null,
  sea: '#2F6FDB',
  dusk: '#7B4EC9',
  paper: '#C8A064',
  ink: '#141820',
};
export const PRESET_LABELS: Record<BgPreset, string> = { default: '默认', sea: '海蓝', dusk: '暮色', paper: '纸色', ink: '墨色' };
export const QUALITY_LABELS: Record<GlassQuality, string> = { standard: '标准', premium: '更通透', minimal: '纯色（省电）' };

/**
 * 窗口背景：流体渐变（WebGL，半分辨率、最多 30fps、动画进行中暂停）或静态渐变。
 * v0.8.3 去掉了画布上的 SVG 折射滤镜（每帧全屏滤镜是网页版卡顿的主因之一）。
 */
export function FluidBackdrop({ dark, quality, enabled, preset }: { dark: boolean; quality: GlassQuality; enabled: boolean; preset: BgPreset }) {
  const ref = useRef<HTMLCanvasElement>(null);
  const handle = useRef<FluidHandle | null>(null);
  const [glFailed, setGlFailed] = useState(false);
  const reduced = typeof window !== 'undefined' && window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
  const animate = enabled && quality !== 'minimal' && !reduced;

  useEffect(() => {
    const canvas = ref.current;
    if (!canvas || !animate) return;
    try {
      handle.current = mountFluid(canvas);
      handle.current.set({ dark, refraction: 0.5, quality: quality === 'premium' ? 'high' : 'medium', running: true });
    } catch {
      handle.current = null;
      setGlFailed(true);
    }
    return () => {
      handle.current?.destroy();
      handle.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [animate]);

  useEffect(() => {
    handle.current?.set({ dark, refraction: 0.5, quality: quality === 'premium' ? 'high' : 'medium', running: animate });
  }, [dark, quality, animate]);

  const wash = PRESET_WASH[preset];
  const showFallback = !animate || glFailed;
  return (
    <>
      <canvas ref={ref} className="fluid-canvas" style={{ display: showFallback ? 'none' : 'block' }} />
      {showFallback && <div className="fluid-fallback" aria-hidden />}
      {wash && <div className="bg-wash" aria-hidden style={{ background: wash }} />}
    </>
  );
}

/** 材质参数 → CSS 变量（与 App Glass.tintOpacityFor / materialBlurFor 同公式）。 */
export function materialVars(s: Pick<UiSettings, 'glassOpacity' | 'quality' | 'material'>): { alpha: number; blur: number } {
  const n = Math.min(1, Math.max(0, (s.glassOpacity - 0.22) / (0.88 - 0.22)));
  const lo = s.quality === 'premium' ? 0.66 : 0.72;
  const alpha = s.material ? lo + (0.94 - lo) * n : 1;
  const blur = !s.material || s.quality === 'minimal' ? 0 : s.quality === 'premium' ? 24 : 16;
  return { alpha: Math.round(alpha * 1000) / 1000, blur };
}

export function applyChrome(settings: UiSettings) {
  const root = document.documentElement;
  const { alpha, blur } = materialVars(settings);
  root.style.setProperty('--material-alpha', String(alpha));
  root.style.setProperty('--material-blur', `${blur}px`);
  root.classList.toggle('no-material', !settings.material || blur === 0);
}
