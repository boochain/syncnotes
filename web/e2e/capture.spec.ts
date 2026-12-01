import { expect, test, type Page } from '@playwright/test';
import { mkdirSync } from 'node:fs';

/**
 * 设计验收用逐帧截图（不属于常规测试）：CAPTURE_DIR=/abs/out npx playwright test e2e/capture.spec.ts
 * 动画放慢 SLOW 倍，在固定的“真实时间点”截图，文件名就是对应的正常速度毫秒数，
 * 再用 docs/design-audit/make-strip.sh 拼成帧条。
 */
const out = process.env.CAPTURE_DIR;
const SLOW = 10;
const times = [0, 16, 33, 50, 83, 116, 150, 200, 250, 300, 400, 550];
const server = () => process.env.E2E_SERVER!;

async function register(page: Page) {
  await page.addInitScript((s) => localStorage.setItem('SYNCNOTES_ANIM_SLOW', String(s)), SLOW);
  await page.goto('/');
  await page.getByRole('button', { name: '注册' }).click();
  await page.getByPlaceholder(/服务器地址/).fill(server());
  await page.getByPlaceholder('用户名').fill(`cap${Date.now() % 1_000_000}`);
  await page.getByPlaceholder('密码', { exact: true }).fill('pass1234');
  await page.getByPlaceholder('再输入一次密码').fill('pass1234');
  await page.locator('button[type=submit]').click();
  await page.getByRole('button', { name: '我已保存' }).click();
  await expect(page.getByPlaceholder('快速发送消息…')).toBeVisible();
  await page.waitForTimeout(400 * SLOW);
}

async function frames(page: Page, dir: string, trigger: () => Promise<void>) {
  mkdirSync(`${out}/${dir}`, { recursive: true });
  await trigger();
  const t0 = Date.now();
  for (const at of times) {
    const wait = at * SLOW - (Date.now() - t0);
    if (wait > 0) await page.waitForTimeout(wait);
    await page.screenshot({ path: `${out}/${dir}/${String(at).padStart(3, '0')}.png` });
  }
  await page.waitForTimeout(150 * SLOW);
}

for (const [tag, vp] of [['phone', { width: 390, height: 844 }], ['desktop', { width: 1280, height: 800 }]] as const) {
  test(`capture web ${tag}`, async ({ browser }) => {
    test.skip(!out, 'CAPTURE_DIR not set');
    test.setTimeout(360_000);
    const ctx = await browser.newContext({ viewport: vp, locale: 'zh-CN', hasTouch: tag === 'phone', isMobile: tag === 'phone' });
    const page = await ctx.newPage();
    await register(page);
    const box = page.getByPlaceholder('快速发送消息…');
    for (const m of ['服务器已升级到最新版本', '晚上 8 点同步一下发布进度', '网页版与 App 功能对齐', '所有退出动画都是进入的倒放']) {
      await box.fill(m);
      await box.press('Enter');
    }
    await page.waitForTimeout(300);
    await page.screenshot({ path: `${out}/${tag}/home.png` });
    // 0. 从左侧栏打开设置：宽屏共享轴交叉淡化；窄屏从抽屉里的「设置」打开（不要点顶栏按钮，会被挡住）。
    const settingsNav = tag === 'phone'
      ? page.locator('.drawer').getByRole('button', { name: /^设置/ })
      : page.locator('.sidebar').getByRole('button', { name: /^设置/ });
    if (tag === 'phone') {
      await page.getByRole('button', { name: '菜单' }).click();
      await expect(settingsNav).toBeVisible();
      await page.waitForTimeout(300 * SLOW);
    }
    await frames(page, `${tag}/sidebar-in`, () => settingsNav.click());
    await frames(page, `${tag}/sidebar-out`, () => page.getByRole('button', { name: '返回' }).first().click());
    // 1. 先建一篇笔记，回到收件箱后再从卡片打开它：容器变换从卡片展开，返回倒放
    await page.getByRole('button', { name: '新建', exact: true }).click();
    await page.getByRole('menuitem', { name: '笔记', exact: true }).click();
    await page.getByLabel('页面标题').fill('读书笔记：设计系统');
    await page.waitForTimeout(500 * SLOW);
    await page.getByRole('button', { name: '返回' }).first().click();
    await page.waitForTimeout(500 * SLOW);
    await frames(page, `${tag}/note-in`, () => page.locator('.inbox-pane').getByText('读书笔记：设计系统').first().click());
    await frames(page, `${tag}/note-out`, () => page.getByRole('button', { name: '返回' }).first().click());
    // 1. 打开全屏页（设置）：从触发元素容器变换展开；返回倒放
    await frames(page, `${tag}/page-in`, () => page.getByRole('button', { name: /^设置/ }).first().click());
    // 2. 对话框（关于 SyncNotes）；手机上是底部面板
    await frames(page, `${tag}/dialog-in`, () => page.getByRole('button', { name: /关于/ }).first().click());
    await frames(page, `${tag}/dialog-out`, () => page.getByRole('dialog').getByRole('button', { name: '好' }).click());
    await frames(page, `${tag}/page-out`, () => page.getByRole('button', { name: '返回' }).first().click());
    // 3. 新建菜单：从加号按钮长出来
    await frames(page, `${tag}/menu-in`, () => page.getByRole('button', { name: '新建', exact: true }).click());
    await frames(page, `${tag}/menu-out`, () => page.keyboard.press('Escape'));
    // 4. 右键 / 长按菜单
    const item = page.getByText('晚上 8 点同步一下发布进度').first();
    await frames(page, `${tag}/ctx-in`, () => item.click({ button: 'right' }));
    // 5. 移动到…（手机是底部面板，桌面是对话框）
    await frames(page, `${tag}/sheet-in`, () => page.getByRole('menuitem', { name: /移动到/ }).click());
    await frames(page, `${tag}/sheet-out`, () => page.getByRole('dialog', { name: '移动到' }).getByRole('button', { name: '取消' }).click());
    await ctx.close();
  });
}
