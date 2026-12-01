import { expect, test, type Page } from '@playwright/test';
import { writeFileSync } from 'node:fs';

/**
 * 帧时间测量（不属于常规测试）：PERF_OUT=/abs/perf.json npx playwright test e2e/perf.spec.ts
 * Chromium 关掉帧率上限（--disable-frame-rate-limit / --disable-gpu-vsync），
 * 用 rAF 间隔 + Chrome tracing（devtools.timeline）量浮层开关和列表滚动时每帧的真实开销，
 * 看是否稳定低于 120Hz 的 8.33ms 预算。
 */
const out = process.env.PERF_OUT;
test.use({ launchOptions: { args: ['--disable-frame-rate-limit', '--disable-gpu-vsync'] } });

async function register(page: Page) {
  await page.goto('/');
  await page.getByRole('button', { name: '注册' }).click();
  await page.getByPlaceholder(/服务器地址/).fill(process.env.E2E_SERVER!);
  await page.getByPlaceholder('用户名').fill(`perf${Date.now() % 1_000_000}`);
  await page.getByPlaceholder('密码', { exact: true }).fill('pass1234');
  await page.getByPlaceholder('再输入一次密码').fill('pass1234');
  await page.locator('button[type=submit]').click();
  await page.getByRole('button', { name: '我已保存' }).click();
  await expect(page.getByPlaceholder('快速发送消息…')).toBeVisible();
}

type Stat = { frames: number; fps: number; mainP50: number; mainP95: number; mainMax: number; pipeP95: number; pipeMax: number; over8: number };
type Ev = { name: string; ph: string; ts: number; dur?: number; tid: number; pid: number; id?: string; id2?: { local?: string }; args?: { name?: string } };

/** 把同名异步事件 b/e 配对成时长（ms）。 */
function spans(ev: Ev[], name: string, tid?: number): number[] {
  const open = new Map<string, number>();
  const res: number[] = [];
  for (const e of ev) {
    if (e.name !== name || (tid !== undefined && e.tid !== tid)) continue;
    const k = `${e.pid}:${e.id ?? e.id2?.local}`;
    if (e.ph === 'b') open.set(k, e.ts);
    else if (e.ph === 'e' && open.has(k)) { res.push((e.ts - open.get(k)!) / 1000); open.delete(k); }
  }
  return res;
}

let traceN = 0;
async function measure(page: Page, action: () => Promise<void>, ms: number): Promise<Stat> {
  const browser = page.context().browser()!;
  await browser.startTracing(page, { categories: ['devtools.timeline', 'disabled-by-default-devtools.timeline.frame', 'blink', 'cc', 'benchmark'] });
  await action();
  await page.waitForTimeout(ms);
  const buf = await browser.stopTracing();
  if (process.env.PERF_TRACE) writeFileSync(`${process.env.PERF_TRACE}-${++traceN}.json`, buf);
  const raw = JSON.parse(buf.toString()) as { traceEvents: Ev[] } | Ev[];
  const ev = (Array.isArray(raw) ? raw : raw.traceEvents).sort((x, y) => x.ts - y.ts);
  const main = ev.find((e) => e.name === 'thread_name' && e.args?.name === 'CrRendererMain')!;
  const begins = ev.filter((e) => e.name === 'BeginMainThreadFrame' && e.tid === main.tid);
  const span = begins.length > 1 ? (begins[begins.length - 1].ts - begins[0].ts) / 1e6 : 1;
  const mainF = spans(ev, 'AnimationFrame', main.tid).sort((x, y) => x - y);
  const pipe = spans(ev, 'PipelineReporter').sort((x, y) => x - y);
  const q = (s: number[], p: number) => +(s[Math.min(s.length - 1, Math.floor(p * s.length))] ?? 0).toFixed(2);
  return {
    frames: begins.length, fps: Math.round(begins.length / span),
    mainP50: q(mainF, 0.5), mainP95: q(mainF, 0.95), mainMax: q(mainF, 1),
    pipeP95: q(pipe, 0.95), pipeMax: q(pipe, 1),
    over8: mainF.filter((x) => x > 8.33).length,
  };
}

test('web frame times: overlays and list scroll', async ({ browser }) => {
  test.skip(!out, 'PERF_OUT not set');
  test.setTimeout(300_000);
  const res: Record<string, Record<string, Stat>> = {};
  for (const [tag, vp] of [['desktop', { width: 1280, height: 800 }], ['phone', { width: 390, height: 844 }]] as const) {
    const ctx = await browser.newContext({ viewport: vp, locale: 'zh-CN', hasTouch: tag === 'phone', isMobile: tag === 'phone' });
    const page = await ctx.newPage();
    await register(page);
    const box = page.getByPlaceholder('快速发送消息…');
    for (let i = 0; i < 120; i++) { await box.fill(`第 ${i + 1} 条消息：用于滚动测量的示例内容`); await box.press('Enter'); }
    await expect(page.getByText('第 120 条消息').first()).toBeVisible();
    await page.waitForTimeout(800);
    const r: Record<string, Stat> = {};
    r['设置页 打开'] = await measure(page, () => page.getByRole('button', { name: /^设置/ }).first().click(), 700);
    r['设置页 关闭'] = await measure(page, () => page.getByRole('button', { name: '返回' }).first().click(), 600);
    r['新建菜单 打开'] = await measure(page, () => page.getByRole('button', { name: '新建', exact: true }).click(), 500);
    r['新建菜单 关闭'] = await measure(page, () => page.keyboard.press('Escape'), 400);
    r['右键菜单 打开'] = await measure(page, () => page.getByText('第 3 条消息').first().click({ button: 'right' }), 500);
    r['对话框 打开'] = await measure(page, () => page.getByRole('menuitem', { name: /移动到/ }).click(), 600);
    r['对话框 关闭'] = await measure(page, () => page.getByRole('dialog', { name: '移动到' }).getByRole('button', { name: '取消' }).click(), 500);
    r['列表滚动'] = await measure(page, async () => {
      await page.locator('.inbox').first().evaluate((el) => {
        const start = performance.now();
        const step = (t: number) => { const k = (t - start) / 1500; el.scrollTop = (el.scrollHeight - el.clientHeight) * (k < 0.5 ? k * 2 : 2 - k * 2); if (k < 1) requestAnimationFrame(step); };
        requestAnimationFrame(step);
      });
    }, 1700);
    res[tag] = r;
    await ctx.close();
  }
  writeFileSync(out!, JSON.stringify(res, null, 2));
  console.log(JSON.stringify(res));
});
