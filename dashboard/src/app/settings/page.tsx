'use client';

import { useState, useEffect } from 'react';
import { Save, Database, CheckCircle, AlertCircle, Sliders, ShieldCheck } from 'lucide-react';
import DashboardSidebar from '../../components/DashboardSidebar';
import { useAdminAuth } from '../../components/AdminAuthGate';

export default function SettingsPage() {
  const { username } = useAdminAuth();

  const [defaultTitlePrefix, setDefaultTitlePrefix] = useState(() => {
    if (typeof window !== 'undefined') {
      return localStorage.getItem('settings_title_prefix') || 'Template';
    }
    return 'Template';
  });
  const [confirmDelete, setConfirmDelete] = useState(() => {
    if (typeof window !== 'undefined') {
      return localStorage.getItem('settings_confirm_delete') !== 'false';
    }
    return true;
  });
  const [isSaved, setIsSaved] = useState(false);
  const [dbStatus, setDbStatus] = useState<'checking' | 'connected' | 'error'>('checking');

  useEffect(() => {
    fetch('/api/templates/admin', { cache: 'no-store' })
      .then((res) => {
        if (res.ok) setDbStatus('connected');
        else setDbStatus('error');
      })
      .catch(() => {
        setDbStatus('error');
      });
  }, []);

  const handleSave = (e: React.FormEvent) => {
    e.preventDefault();
    if (typeof window !== 'undefined') {
      localStorage.setItem('settings_title_prefix', defaultTitlePrefix.trim() || 'Template');
      localStorage.setItem('settings_confirm_delete', String(confirmDelete));
    }
    setIsSaved(true);
    setTimeout(() => setIsSaved(false), 3000);
  };

  return (
    <div className="studio-layout">
      <DashboardSidebar />

      <main className="studio-main">
        <form onSubmit={handleSave}>
          <header className="studio-header">
            <div>
              <h1>Settings</h1>
              <p>Manage template studio defaults and inspect live server connection status.</p>
            </div>
            <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
              {isSaved && (
                <span
                  style={{
                    display: 'inline-flex',
                    alignItems: 'center',
                    gap: 6,
                    fontSize: 13,
                    fontWeight: 600,
                    color: '#059669',
                  }}
                >
                  <CheckCircle size={15} />
                  Saved
                </span>
              )}
              <button type="submit" className="studio-btn-primary">
                <Save size={15} />
                <span>Save Settings</span>
              </button>
            </div>
          </header>

          <div className="studio-settings-grid">
            {/* Template Studio Defaults */}
            <section className="studio-panel">
              <div className="studio-panel-title">
                <Sliders size={17} />
                <span>Mobile Template Defaults</span>
              </div>

              <div className="studio-form-group">
                <label>Mobile Canvas Resolution (Locked)</label>
                <input
                  type="text"
                  className="studio-input"
                  value="1080 × 1920 px (9:16 Mobile Portrait)"
                  disabled
                  style={{ background: '#F8FAFC', color: '#64748B', cursor: 'not-allowed' }}
                />
              </div>

              <div className="studio-form-group">
                <label htmlFor="title-prefix">Default New Template Prefix</label>
                <input
                  id="title-prefix"
                  type="text"
                  className="studio-input"
                  value={defaultTitlePrefix}
                  onChange={(e) => setDefaultTitlePrefix(e.target.value)}
                  placeholder="Template"
                />
              </div>

              <div className="studio-form-group">
                <label
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    gap: 12,
                    padding: '10px 12px',
                    borderRadius: 9,
                    border: '1px solid #E2E8F0',
                    background: '#F8FAFC',
                    cursor: 'pointer',
                    marginBottom: 0,
                  }}
                >
                  <span style={{ fontSize: 13, fontWeight: 600, color: '#111827' }}>
                    Confirm before deleting a template
                  </span>
                  <input
                    type="checkbox"
                    checked={confirmDelete}
                    onChange={(e) => setConfirmDelete(e.target.checked)}
                    style={{ width: 16, height: 16, accentColor: '#111827' }}
                  />
                </label>
              </div>
            </section>

            {/* Server & Admin Status */}
            <section className="studio-panel">
              <div className="studio-panel-title">
                <Database size={17} />
                <span>Server & Admin Session</span>
              </div>

              <div className="studio-form-group">
                <label>Backend & Database Status</label>
                <div className="studio-status-box">
                  <div>
                    <div style={{ fontSize: 13.5, fontWeight: 600, color: '#111827' }}>
                      MongoDB & Templates API
                    </div>
                    <div style={{ fontSize: 12, color: '#64748B', marginTop: 2 }}>
                      {dbStatus === 'checking' && 'Verifying live connection...'}
                      {dbStatus === 'connected' && 'Connected and serving active templates'}
                      {dbStatus === 'error' && 'Unable to reach templates backend'}
                    </div>
                  </div>
                  <span
                    style={{
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 5,
                      padding: '4px 10px',
                      borderRadius: 9999,
                      fontSize: 11.5,
                      fontWeight: 700,
                      background:
                        dbStatus === 'connected'
                          ? '#ECFDF5'
                          : dbStatus === 'error'
                          ? '#FEF2F2'
                          : '#FFFBEB',
                      color:
                        dbStatus === 'connected'
                          ? '#059669'
                          : dbStatus === 'error'
                          ? '#DC2626'
                          : '#D97706',
                    }}
                  >
                    {dbStatus === 'connected' ? (
                      <CheckCircle size={13} />
                    ) : (
                      <AlertCircle size={13} />
                    )}
                    {dbStatus.toUpperCase()}
                  </span>
                </div>
              </div>

              <div className="studio-form-group">
                <label>Signed-in Administrator</label>
                <div className="studio-status-box">
                  <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                    <ShieldCheck size={18} color="#111827" />
                    <div>
                      <div style={{ fontSize: 13.5, fontWeight: 600, color: '#111827' }}>
                        {username}
                      </div>
                      <div style={{ fontSize: 12, color: '#64748B' }}>
                        Protected by signed HTTP-only session cookie
                      </div>
                    </div>
                  </div>
                </div>
              </div>
            </section>
          </div>
        </form>
      </main>
    </div>
  );
}
