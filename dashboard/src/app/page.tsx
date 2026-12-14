'use client';

import { useState, useEffect, useCallback } from 'react';
import Link from 'next/link';
import { Plus, Search } from 'lucide-react';
import { isAdminTemplate } from '../lib/templateFilter';
import DashboardSidebar from '../components/DashboardSidebar';
import TemplateCard, { AdminTemplate } from '../components/TemplateCard';

export default function Home() {
  const [templates, setTemplates] = useState<AdminTemplate[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [filter, setFilter] = useState<'all' | 'active' | 'draft'>('all');
  const [searchQuery, setSearchQuery] = useState('');

  const loadTemplates = useCallback(() => {
    setIsLoading(true);
    fetch('/api/templates/admin', { cache: 'no-store' })
      .then((res) => {
        if (!res.ok) throw new Error('Failed to fetch');
        return res.json();
      })
      .then((data: AdminTemplate[]) => {
        setTemplates(data.filter(isAdminTemplate));
        setIsLoading(false);
      })
      .catch((err) => {
        console.error('Failed to fetch templates:', err);
        setIsLoading(false);
      });
  }, []);

  useEffect(() => {
    loadTemplates();
  }, [loadTemplates]);

  const activeCount = templates.filter((t) => t.status === 'active').length;
  const draftCount = templates.filter((t) => t.status === 'draft').length;

  const filteredTemplates = templates.filter((t) => {
    if (filter !== 'all' && t.status !== filter) return false;
    if (searchQuery.trim() && !t.title.toLowerCase().includes(searchQuery.trim().toLowerCase())) {
      return false;
    }
    return true;
  });

  return (
    <div className="studio-layout">
      <DashboardSidebar />

      <main className="studio-main">
        <header className="studio-header">
          <div>
            <h1>Mobile Templates</h1>
            <p>Create, preview, and publish 1080 × 1920 editable templates for the mobile app.</p>
          </div>
          <Link href="/creator?width=1080&height=1920" className="studio-btn-primary">
            <Plus size={16} />
            <span>Create Mobile Template</span>
          </Link>
        </header>

        <div className="studio-toolbar">
          <div className="studio-tabs">
            <button
              type="button"
              className={`studio-tab ${filter === 'all' ? 'active' : ''}`}
              onClick={() => setFilter('all')}
            >
              <span>All</span>
              <span className="studio-tab-count">{templates.length}</span>
            </button>
            <button
              type="button"
              className={`studio-tab ${filter === 'active' ? 'active' : ''}`}
              onClick={() => setFilter('active')}
            >
              <span>Active</span>
              <span className="studio-tab-count">{activeCount}</span>
            </button>
            <button
              type="button"
              className={`studio-tab ${filter === 'draft' ? 'active' : ''}`}
              onClick={() => setFilter('draft')}
            >
              <span>Draft</span>
              <span className="studio-tab-count">{draftCount}</span>
            </button>
          </div>

          <div className="studio-search-wrap">
            <Search size={15} className="studio-search-icon" />
            <input
              type="text"
              className="studio-search-input"
              placeholder="Search templates..."
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
            />
          </div>
        </div>

        {isLoading ? (
          <div className="studio-empty">Loading templates...</div>
        ) : filteredTemplates.length === 0 ? (
          <div className="studio-empty">
            <p style={{ margin: '0 0 14px 0', fontSize: 15, fontWeight: 600, color: '#334155' }}>
              No matching templates found
            </p>
            <Link href="/creator?width=1080&height=1920" className="studio-btn-primary">
              <Plus size={16} />
              <span>Create Mobile Template</span>
            </Link>
          </div>
        ) : (
          <div className="studio-grid">
            {filteredTemplates.map((template) => (
              <TemplateCard
                key={template._id}
                template={template}
                onRefresh={loadTemplates}
              />
            ))}
          </div>
        )}
      </main>
    </div>
  );
}
