import type { ReactNode } from 'react';
import { Icons } from '../ui/icons';

/** 页面层顶栏：返回 + 标题 + 右侧操作（与 App 的 PageHead 一致）。 */
export function PageHead({ title, onBack, children }: { title: ReactNode; onBack: () => void; children?: ReactNode }) {
  return (
    <header className="page-head">
      <button className="icon-btn" onClick={onBack} aria-label="返回"><Icons.back /></button>
      <h2>{title}</h2>
      {children}
    </header>
  );
}
