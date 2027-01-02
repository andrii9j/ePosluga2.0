import React from 'react';

export interface AdminShellProps {
  title: string;
  activePath: string;
  children: React.ReactNode;
}

const NAV_ITEMS = [
  { href: '/', label: 'Дашборд і квоти' },
  { href: '/kyc', label: 'Черга KYC' },
  { href: '/reports', label: 'Скарги і спори' },
  { href: '/users', label: 'Користувачі' },
  { href: '/categories', label: 'Категорії та КАТОТТГ' },
  { href: '/flags', label: 'Feature Flags' },
  { href: '/audit', label: 'Журнал аудиту' },
];

/**
 * Accessible semantic AdminShell (zero raw #HEX — enforced by pnpm lint:tokens).
 */
export function AdminShell({ title, activePath, children }: AdminShellProps) {
  return (
    <div className="min-h-screen bg-canvas text-text-primary flex flex-col">
      <header className="bg-surface border-b border-border px-4 py-3 flex items-center justify-between">
        <div className="flex items-center gap-2.5">
          <span className="w-8 h-8 rounded-lg bg-primary-fill text-white font-bold text-xs flex items-center justify-center">
            eP
          </span>
          <span className="font-bold text-sm">admin.eposluga.ua</span>
        </div>
        <span className="text-xs font-semibold px-2.5 py-1 rounded-full bg-verified-soft text-verified">
          AAL2 MFA активна
        </span>
      </header>
      <div className="flex-1 flex">
        <nav aria-label="Навігація адмін-панелі" className="w-56 bg-surface border-r border-border p-3 flex flex-col gap-1">
          {NAV_ITEMS.map((item) => {
            const active = item.href === activePath;
            return (
              <a
                key={item.href}
                href={item.href}
                aria-current={active ? 'page' : undefined}
                className={
                  active
                    ? 'min-h-[44px] px-3 flex items-center rounded-lg text-sm font-semibold bg-primary-soft text-primary'
                    : 'min-h-[44px] px-3 flex items-center rounded-lg text-sm font-medium text-text-secondary'
                }
              >
                {item.label}
              </a>
            );
          })}
        </nav>
        <main className="flex-1 p-6 space-y-4">
          <h1 className="text-xl font-bold">{title}</h1>
          {children}
        </main>
      </div>
    </div>
  );
}
