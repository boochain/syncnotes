import { expect, test, type Page } from '@playwright/test';

/**
 * v0.8.4 浮层规范的端到端检查（docs/motion.md）：
 * - 全屏页面从被点的元素做容器变换长出来，退出是倒放，结束后卸载；
 * - 部分覆盖的浮层（对话框 / 菜单 / 抽屉）后面的内容保持可见，只有淡压暗；浮层本身是不透明卡片且不贴边；
 * - 统一层级：toast > modal > scrim > dropdown > page > sticky > base。
 * 动画用 SYNCNOTES_ANIM_SLOW 放慢后逐帧采样。
 */

const server = () => process.env.E2E_SERVER!;
let seq = 0;
const uname = () => `ov${Date.now() % 1_000_000}${seq++}`;

async function register(page: Page, slow = 1) {
  await page.addInitScript((s) => localStorage.setItem('SYNCNOTES_ANIM_SLOW', String(s)), slow);
  await page.goto('/');
  await page.getByRole('button', { name: '注册' }).click();
  await page.getByPlaceholder(/服务器地址/).fill(server());
  await page.getByPlaceholder('用户名').fill(uname());
  await page.getByPlaceholder('密码', { exact: true }).fill('pass1234');
  await page.getByPlaceholder('再输入一次密码').fill('pass1234');
  await page.locator('button[type=submit]').click();
  await page.getByRole('button', { name: '我已保存' }).click();
  await expect(page.getByPlaceholder('快速发送消息…')).toBeVisible();
  await expect(page.locator('.popup-root')).toHaveCount(0);
}

const rectOf = (page: Page, sel: string) => page.locator(sel).first().evaluate((el) => el.getBoundingClientRect().toJSON() as DOMRect);
const zOf = (page: Page, sel: string) => page.locator(sel).first().evaluate((el) => Number(getComputedStyle(el).zIndex));

test('page layer grows from the tapped item and exits in reverse', async ({ page }) => {
  await register(page, 8); // 250ms × 8 = 2.0s，足够逐帧采样
  const errs: string[] = [];
  page.on('pageerror', (e) => errs.push(e.message));
  const trigger = page.getByRole('button', { name: /^设置/ }).first();
  const from = await trigger.evaluate((el) => el.getBoundingClientRect().toJSON() as DOMRect);
  await trigger.click();
  const card = page.locator('.page-layer-card');
  await expect(card).toBeVisible();
  // 早期帧：卡片还小，并且贴近触发元素
  await page.waitForTimeout(150);
  const early = await rectOf(page, '.page-layer-card');
  // 结束帧：铺满内容区（桌面留 24px 外边距）
  await page.waitForTimeout(2400);
  const end = await rectOf(page, '.page-layer-card');
  expect(early.width).toBeLessThan(end.width * 0.6);
  expect(Math.abs(early.left - from.left)).toBeLessThan(end.width * 0.25);
  expect(end.left).toBeGreaterThan(260 + 20); // 侧边栏右侧 + 24 外边距
  expect(end.top).toBeGreaterThanOrEqual(20);
  // 全屏层不透明：背景色没有透明度
  const bg = await card.evaluate((el) => getComputedStyle(el).backgroundColor);
  expect(bg).toMatch(/^rgb\(/);
  // 被盖住的收件箱在动画结束后隐藏（不再参与绘制）
  await expect.poll(() => page.locator('.inbox-pane').evaluate((el) => getComputedStyle(el).visibility)).toBe('hidden');
  // 退出：倒放，过程中卡片缩回，结束后卸载，收件箱回来
  await page.getByRole('button', { name: '返回' }).first().click();
  await expect(page.locator('.page-layer')).toHaveAttribute('data-state', 'out');
  await page.waitForTimeout(700); // 退出 200ms×8=1600ms，在中段取样，避免已经卸载
  const mid = await rectOf(page, '.page-layer-card');
  expect(mid.width).toBeLessThan(end.width);
  await expect(page.locator('.page-layer')).toHaveCount(0, { timeout: 6000 });
  await expect(page.locator('.inbox-pane')).toBeVisible();
  expect(errs).toEqual([]);
});

test('partial overlays keep the content behind visible; cards never touch edges', async ({ page }) => {
  await register(page);
  await page.getByPlaceholder('快速发送消息…').fill('背景里的消息');
  await page.getByPlaceholder('快速发送消息…').press('Enter');
  // 新建菜单：从加号按钮缩放出来，不压暗
  await page.getByRole('button', { name: '新建', exact: true }).click();
  const menu = page.locator('.popup-root.kind-menu .menu');
  await expect(menu).toBeVisible();
  for (const label of ['消息', '笔记', '文件', '文件夹', '任务']) await expect(menu.getByRole('menuitem', { name: label, exact: true })).toBeVisible();
  const scrimMenu = await page.locator('.popup-root.kind-menu .popup-scrim').evaluate((el) => getComputedStyle(el).backgroundColor);
  expect(scrimMenu).toMatch(/rgba\(0, 0, 0, 0\)|transparent/);
  await menu.getByRole('menuitem', { name: '文件夹' }).click();
  // 对话框：淡压暗，后面的收件箱仍然可见
  const dialog = page.getByRole('dialog', { name: '文件夹名称' });
  await expect(dialog).toBeVisible();
  await expect(page.getByText('背景里的消息').first()).toBeVisible();
  const scrim = await page.locator('.popup-root .popup-scrim').last().evaluate((el) => getComputedStyle(el).backgroundColor);
  const alpha = Number(/rgba\([^)]*,\s*([\d.]+)\)/.exec(scrim)?.[1] ?? '1');
  expect(alpha).toBeLessThanOrEqual(0.4);
  const backdrop = await page.locator('.popup-root .popup-scrim').last().evaluate((el) => getComputedStyle(el).backdropFilter);
  expect(backdrop === 'none' || backdrop === '').toBeTruthy();
  expect(await page.locator('.inbox-pane').evaluate((el) => getComputedStyle(el).opacity)).toBe('1');
  // 卡片：不透明表面 + 发丝描边 + 阴影，离屏幕边 ≥ 12px
  const look = await dialog.evaluate((el) => {
    const cs = getComputedStyle(el);
    return { bg: cs.backgroundColor, border: cs.borderTopWidth, shadow: cs.boxShadow, r: el.getBoundingClientRect().toJSON() };
  });
  expect(look.bg).toMatch(/^rgb\(/);
  expect(look.border).toBe('1px');
  expect(look.shadow).not.toBe('none');
  expect(look.r.left).toBeGreaterThanOrEqual(12);
  expect(look.r.top).toBeGreaterThanOrEqual(12);
  await dialog.getByRole('textbox').fill('项目');
  await dialog.getByRole('button', { name: '创建' }).click();
  await expect(page.locator('.popup-root')).toHaveCount(0);
  await expect(page.getByText('项目').first()).toBeVisible();
});

test('one z-index scale: toast > modal > dropdown > page > sticky', async ({ page }) => {
  await register(page);
  await page.getByPlaceholder('快速发送消息…').fill('层级测试');
  await page.getByPlaceholder('快速发送消息…').press('Enter');
  expect(await zOf(page, '.topbar')).toBe(100);
  expect(await zOf(page, '.composer')).toBe(100);
  // 画布自成层叠上下文：便签自己的 z 再大也不会盖过页面 / 弹层
  if (await page.locator('.canvas').count()) expect(await page.locator('.canvas').first().evaluate((el) => getComputedStyle(el).isolation)).toBe('isolate');
  // 右键菜单在收件箱上方，点中的是菜单本身
  await page.getByText('层级测试').first().click({ button: 'right' });
  const ctx = page.locator('.ctx');
  await expect(ctx).toBeVisible();
  expect(await zOf(page, '.popup-root')).toBe(500);
  const hit = await ctx.evaluate((el) => {
    const r = el.getBoundingClientRect();
    const t = document.elementFromPoint(r.left + r.width / 2, r.top + 20);
    return !!t && el.contains(t);
  });
  expect(hit).toBeTruthy();
  const r = await rectOf(page, '.ctx');
  const vw = page.viewportSize()!.width;
  expect(r.left).toBeGreaterThanOrEqual(12);
  expect(r.left + r.width).toBeLessThanOrEqual(vw - 12);
  await page.keyboard.press('Escape');
  await expect(page.locator('.popup-root')).toHaveCount(0);
  // 页面层 200，在顶栏之上、浮层之下
  await page.getByRole('button', { name: /^回收站/ }).click();
  await expect(page.locator('.page-layer')).toBeVisible();
  expect(await zOf(page, '.page-layer')).toBe(200);
  // 删除后的提示（toast 600）
  await page.getByRole('button', { name: '返回' }).first().click();
  await expect(page.locator('.page-layer')).toHaveCount(0);
  await page.getByText('层级测试').first().click({ button: 'right' });
  await page.getByRole('menuitem', { name: '删除' }).click();
  await expect(page.locator('.toast')).toBeVisible();
  expect(await zOf(page, '.toast')).toBe(600);
  await page.locator('.toast').getByRole('button', { name: '撤销' }).click();
  await expect(page.getByText('层级测试').first()).toBeVisible();
});

test('phone width: drawer slides in with margins, pages are full-screen', async ({ browser }) => {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true, locale: 'zh-CN' });
  const page = await ctx.newPage();
  await register(page);
  await expect(page.locator('.sidebar')).toHaveCount(0);
  await page.getByRole('button', { name: '菜单' }).click();
  const drawer = page.locator('.drawer');
  await expect(drawer).toBeVisible();
  await page.waitForTimeout(400);
  const r = await rectOf(page, '.drawer');
  expect(r.left).toBeGreaterThanOrEqual(12);
  expect(r.top).toBeGreaterThanOrEqual(12);
  expect(r.width).toBeLessThan(390 - 40);
  // 后面的收件箱透出来（淡压暗，不是不透明）
  expect(await page.locator('.inbox-pane').evaluate((el) => getComputedStyle(el).visibility)).toBe('visible');
  await drawer.getByRole('button', { name: /^任务/ }).click();
  await expect(page.locator('.drawer')).toHaveCount(0);
  await expect(page.getByRole('region', { name: '任务' })).toBeVisible();
  await page.waitForTimeout(500);
  const full = await rectOf(page, '.page-layer-card');
  expect(full.left).toBe(0);
  expect(full.width).toBe(390);
  await ctx.close();
});

test('tasks: create, edit weights and progress items, complete', async ({ page }) => {
  await register(page);
  await page.getByRole('button', { name: '新建', exact: true }).click();
  await page.getByRole('menuitem', { name: '任务' }).click();
  const editor = page.getByTestId('taskEditor');
  await expect(editor).toBeVisible();
  await editor.getByTestId('taskTitleField').fill('写周报');
  await editor.getByRole('radio', { name: '高' }).click();
  await editor.getByRole('button', { name: /添加进度项/ }).click();
  await editor.getByPlaceholder('进度项标题').fill('收集数据');
  await editor.getByRole('button', { name: /添加进度项/ }).click();
  await editor.getByPlaceholder('进度项标题').nth(1).fill('写正文');
  await editor.getByLabel('权重').nth(1).fill('3');
  await editor.getByRole('button', { name: '标为完成' }).first().click();
  await expect(editor.getByText('进度组成 · 25%')).toBeVisible();
  await editor.getByRole('button', { name: '完成' }).last().click();
  await expect(page.locator('.popup-root')).toHaveCount(0);
  const row = page.locator('.task-row', { hasText: '写周报' });
  await expect(row).toContainText('25%');
  await row.getByRole('button', { name: '标为完成' }).click();
  await page.getByRole('tab', { name: '已完成' }).click();
  await expect(page.locator('.task-row', { hasText: '写周报' })).toContainText('100%');
});

test('calendar: create, edit and delete an entry', async ({ page }) => {
  await register(page);
  await page.getByRole('button', { name: /^日历/ }).click();
  await page.getByTestId('calendarAdd').click();
  await page.getByRole('menuitem', { name: /倒数日/ }).click();
  const ed = page.getByTestId('calendarEditor');
  await ed.getByTestId('calendarTitle').fill('考试');
  const d = new Date(Date.now() + 10 * 86_400_000);
  const ymd = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  await ed.getByTestId('calendarStart').fill(ymd);
  await ed.getByTestId('calendarSave').click();
  await page.getByRole('tab', { name: /倒数日/ }).click();
  await expect(page.locator('.list-row', { hasText: '考试' })).toContainText('10');
  await page.locator('.list-row', { hasText: '考试' }).click();
  await page.getByTestId('calendarTitle').fill('期末考试');
  await page.getByTestId('calendarSave').click();
  await expect(page.locator('.list-row', { hasText: '期末考试' })).toBeVisible();
  await page.locator('.list-row', { hasText: '期末考试' }).click();
  await page.getByTestId('calendarDelete').click();
  await page.getByRole('dialog', { name: '移入回收站？' }).getByRole('button', { name: '移入回收站' }).click();
  await expect(page.locator('.list-row', { hasText: '期末考试' })).toHaveCount(0);
});

test('page editor: slash menu, markdown shortcuts, nested blocks use App types', async ({ page }) => {
  await register(page);
  await page.getByRole('button', { name: '新建', exact: true }).click();
  await page.getByRole('menuitem', { name: '笔记' }).click();
  await page.getByLabel('页面标题').fill('会议记录');
  await page.getByLabel('页面标题').press('Enter');
  const first = page.locator('.doc-text').first();
  await first.pressSequentially('/h1');
  await expect(page.getByRole('option', { name: /一级标题/ })).toBeVisible();
  await first.press('Enter');
  await expect(page.locator('.doc-h1')).toHaveCount(1);
  await page.keyboard.type('议程');
  await page.keyboard.press('Enter');
  await page.keyboard.type('- ');
  await page.keyboard.type('第一项');
  await expect(page.locator('.doc-bullet')).toHaveCount(1);
  await page.keyboard.press('Enter');
  await page.keyboard.type('子项');
  await page.keyboard.press('Tab');
  const indent = await page.locator('.doc-bullet').nth(1).evaluate((el) => parseFloat(getComputedStyle(el).marginLeft));
  expect(indent).toBeGreaterThanOrEqual(24);
  // 写入的类型名与 App 一致（h1，不是 heading1），子块的 parent 是上一个块
  const stored = await page.evaluate(() => {
    const k = Object.keys(localStorage).find((x) => x.startsWith('syncnotes-web-cache:'))!;
    return JSON.parse(localStorage.getItem(k)!).blocks as Array<{ id: string; parent_id: string | null; payload: Record<string, unknown> }>;
  });
  expect(stored.some((b) => b.payload.type === 'h1')).toBeTruthy();
  expect(stored.some((b) => b.payload.type === 'heading1')).toBeFalsy();
  const child = stored.find((b) => b.payload.text === '子项');
  if (!child) throw new Error('child not stored');
  const parent = stored.find((b) => b.id === child.parent_id)!;
  expect(parent.payload.text).toBe('第一项');
});

test('sidebar matches the App: nav order, theme toggles, new page, Ctrl+K quick switcher', async ({ page }) => {
  await register(page);
  const nav = page.locator('.sidebar .side-nav .side-item span:not(.count)');
  await expect(nav).toHaveText(['收件箱', '任务', '日历', '设置', '回收站', '传输']);
  await page.getByRole('button', { name: '深色模式' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await page.getByRole('button', { name: '浅色模式' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'light');
  await page.getByRole('button', { name: '新建页面' }).click();
  await page.getByLabel('页面标题').fill('季度规划');
  await page.getByRole('button', { name: '返回' }).first().click();
  await expect(page.locator('.page-layer')).toHaveCount(0, { timeout: 5000 });
  // 部分覆盖的对话框：后面的内容可见，卡片不贴边，有真实的进出场
  await page.keyboard.press('Control+k');
  const sw = page.getByRole('dialog', { name: '快速查找' });
  await expect(sw).toBeVisible();
  const r = await sw.evaluate((el) => el.getBoundingClientRect().toJSON() as DOMRect);
  expect(r.top).toBeGreaterThanOrEqual(24);
  expect(await page.locator('.inbox-pane').evaluate((el) => getComputedStyle(el).visibility)).toBe('visible');
  await page.getByRole('textbox', { name: '搜索页面和内容' }).fill('季度');
  await expect(sw.getByRole('option')).toHaveCount(1);
  await page.keyboard.press('Enter');
  await expect(page.locator('.popup-root')).toHaveCount(0, { timeout: 5000 });
  await expect(page.getByLabel('页面标题')).toHaveValue('季度规划');
});
