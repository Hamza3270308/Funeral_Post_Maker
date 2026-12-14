'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import { Check, Copy, Edit, Pencil, Trash2, X } from 'lucide-react';
import TemplateMiniPreview, { PreviewTemplateData } from './TemplateMiniPreview';

export interface AdminTemplate extends PreviewTemplateData {
  _id: string;
  title: string;
  thumbnailUrl?: string;
  status: 'draft' | 'active';
}

interface TemplateCardProps {
  template: AdminTemplate;
  onRefresh: () => void;
}

export default function TemplateCard({ template, onRefresh }: TemplateCardProps) {
  const [isRenaming, setIsRenaming] = useState(false);
  const [draftTitle, setDraftTitle] = useState(template.title);
  const [busy, setBusy] = useState(false);

  const handleRenameSubmit = async () => {
    const trimmed = draftTitle.trim();
    if (!trimmed || trimmed === template.title) {
      setDraftTitle(template.title);
      setIsRenaming(false);
      return;
    }
    setBusy(true);
    try {
      const res = await fetch(`/api/templates/${template._id}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ title: trimmed }),
      });
      if (res.ok) {
        setIsRenaming(false);
        onRefresh();
      }
    } catch (err) {
      console.error('Rename failed:', err);
    } finally {
      setBusy(false);
    }
  };

  const handleDuplicate = async () => {
    setBusy(true);
    try {
      const clonePayload = {
        title: `${template.title} Copy`,
        status: 'draft',
        width: template.width || 1080,
        height: template.height || 1920,
        background: template.background || { type: 'color', value: '#FFFFFF' },
        textLayers: template.textLayers || [],
        imageLayers: template.imageLayers || [],
        shapeLayers: template.shapeLayers || [],
        thumbnailUrl: template.thumbnailUrl || 'admin',
      };
      const res = await fetch('/api/templates', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(clonePayload),
      });
      if (res.ok) {
        onRefresh();
      }
    } catch (err) {
      console.error('Duplicate failed:', err);
    } finally {
      setBusy(false);
    }
  };

  const handleToggleStatus = async () => {
    setBusy(true);
    const nextStatus = template.status === 'active' ? 'draft' : 'active';
    try {
      const res = await fetch(`/api/templates/${template._id}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: nextStatus }),
      });
      if (res.ok) {
        onRefresh();
      }
    } catch (err) {
      console.error('Status toggle failed:', err);
    } finally {
      setBusy(false);
    }
  };

  const handleDelete = async () => {
    const confirmDelete =
      typeof window !== 'undefined'
        ? localStorage.getItem('settings_confirm_delete') !== 'false'
        : true;
    if (confirmDelete && !confirm(`Delete "${template.title}"? This cannot be undone.`)) {
      return;
    }
    setBusy(true);
    try {
      const res = await fetch(`/api/templates/${template._id}`, { method: 'DELETE' });
      if (res.ok) {
        onRefresh();
      }
    } catch (err) {
      console.error('Delete failed:', err);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="studio-card">
      <div className="studio-card-preview">
        <TemplateMiniPreview template={template} />
        <span className={`studio-status-pill ${template.status}`}>
          {template.status}
        </span>
      </div>

      <div className="studio-card-body">
        {isRenaming ? (
          <div className="studio-rename-row">
            <input
              type="text"
              className="studio-rename-input"
              value={draftTitle}
              onChange={(e) => setDraftTitle(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter') handleRenameSubmit();
                if (e.key === 'Escape') {
                  setDraftTitle(template.title);
                  setIsRenaming(false);
                }
              }}
              autoFocus
              disabled={busy}
            />
            <button
              type="button"
              className="studio-icon-btn"
              onClick={handleRenameSubmit}
              disabled={busy}
              title="Save name"
            >
              <Check size={15} />
            </button>
            <button
              type="button"
              className="studio-icon-btn"
              onClick={() => {
                setDraftTitle(template.title);
                setIsRenaming(false);
              }}
              disabled={busy}
              title="Cancel"
            >
              <X size={15} />
            </button>
          </div>
        ) : (
          <div className="studio-title-row">
            <h3 className="studio-card-title" title={template.title}>
              {template.title}
            </h3>
            <div style={{ display: 'flex', alignItems: 'center', gap: 2 }}>
              <button
                type="button"
                className="studio-icon-btn"
                onClick={() => {
                  setDraftTitle(template.title);
                  setIsRenaming(true);
                }}
                disabled={busy}
                title="Rename template"
              >
                <Pencil size={14} />
              </button>
              <button
                type="button"
                className="studio-icon-btn"
                onClick={handleDuplicate}
                disabled={busy}
                title="Duplicate template"
              >
                <Copy size={14} />
              </button>
            </div>
          </div>
        )}

        <div className="studio-card-actions">
          <Link href={`/creator?id=${template._id}`} className="studio-btn-primary">
            <Edit size={13} />
            <span>Edit</span>
          </Link>
          <button
            type="button"
            className="studio-btn-secondary"
            onClick={handleToggleStatus}
            disabled={busy}
          >
            {template.status === 'active' ? 'Unpublish' : 'Publish'}
          </button>
          <button
            type="button"
            className="studio-icon-btn danger"
            onClick={handleDelete}
            disabled={busy}
            title="Delete template"
          >
            <Trash2 size={15} />
          </button>
        </div>
      </div>
    </div>
  );
}
