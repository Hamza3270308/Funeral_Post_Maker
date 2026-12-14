'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import {
  LayoutDashboard,
  FileStack,
  Palette,
  Settings,
  LogOut,
  Smartphone,
} from 'lucide-react';
import { useAdminAuth } from './AdminAuthGate';

export default function DashboardSidebar() {
  const pathname = usePathname();
  const { username, logout } = useAdminAuth();

  const navItems = [
    { href: '/', label: 'Dashboard', icon: LayoutDashboard },
    { href: '/templates', label: 'Templates', icon: FileStack },
    { href: '/creator', label: 'Template Creator', icon: Palette },
    { href: '/settings', label: 'Settings', icon: Settings },
  ];

  return (
    <aside className="studio-sidebar">
      <div className="studio-sidebar-top">
        <div className="studio-brand">
          <div className="studio-brand-mark">
            <Smartphone size={18} />
          </div>
          <div>
            <div className="studio-brand-name">Post Maker</div>
            <div className="studio-brand-sub">Mobile Template Studio</div>
          </div>
        </div>

        <nav className="studio-nav">
          {navItems.map((item) => {
            const Icon = item.icon;
            const isActive =
              item.href === '/' ? pathname === '/' : pathname.startsWith(item.href);
            return (
              <Link
                key={item.href}
                href={item.href}
                className={`studio-nav-link ${isActive ? 'active' : ''}`}
              >
                <Icon size={18} />
                <span>{item.label}</span>
              </Link>
            );
          })}
        </nav>
      </div>

      <div className="studio-sidebar-footer">
        <div className="studio-admin-chip">
          <div className="studio-admin-avatar">
            {username.slice(0, 1).toUpperCase()}
          </div>
          <div className="studio-admin-meta">
            <div className="studio-admin-name">{username}</div>
            <div className="studio-admin-role">Administrator</div>
          </div>
        </div>

        <button type="button" className="studio-logout-btn" onClick={logout}>
          <LogOut size={16} />
          <span>Sign Out</span>
        </button>
      </div>
    </aside>
  );
}
