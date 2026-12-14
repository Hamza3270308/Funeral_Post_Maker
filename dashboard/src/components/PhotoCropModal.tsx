'use client';

import React, { useEffect, useRef, useState } from 'react';
import { Check, X, ZoomIn, ZoomOut } from 'lucide-react';

interface PhotoCropModalProps {
  imageUrl: string;
  aspectRatio?: number; // width / height
  onCancel: () => void;
  onApply: (croppedUrl: string) => void;
}

export default function PhotoCropModal({
  imageUrl,
  aspectRatio = 1,
  onCancel,
  onApply,
}: PhotoCropModalProps) {
  const [zoom, setZoom] = useState(1);
  const [offset, setOffset] = useState({ x: 0, y: 0 });
  const [dragging, setDragging] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const dragStartRef = useRef({ x: 0, y: 0, ox: 0, oy: 0 });
  const imgRef = useRef<HTMLImageElement>(null);

  const boxW = aspectRatio >= 1 ? 300 : Math.max(180, Math.round(300 * aspectRatio));
  const boxH = aspectRatio >= 1 ? Math.max(180, Math.round(300 / aspectRatio)) : 300;

  useEffect(() => {
    setZoom(1);
    setOffset({ x: 0, y: 0 });
    setError('');
  }, [imageUrl]);

  const handleMouseDown = (e: React.MouseEvent) => {
    e.preventDefault();
    setDragging(true);
    dragStartRef.current = { x: e.clientX, y: e.clientY, ox: offset.x, oy: offset.y };
  };

  useEffect(() => {
    if (!dragging) return;
    const onMove = (e: MouseEvent) => {
      setOffset({
        x: dragStartRef.current.ox + (e.clientX - dragStartRef.current.x),
        y: dragStartRef.current.oy + (e.clientY - dragStartRef.current.y),
      });
    };
    const onUp = () => setDragging(false);
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [dragging]);

  const handleCropSave = async () => {
    const img = imgRef.current;
    if (!img || !img.naturalWidth) {
      setError('Image is still loading.');
      return;
    }

    setSaving(true);
    setError('');
    try {
      const outW = 900;
      const outH = Math.round(900 * (boxH / boxW));
      const canvas = document.createElement('canvas');
      canvas.width = outW;
      canvas.height = outH;
      const ctx = canvas.getContext('2d');
      if (!ctx) throw new Error('Canvas unavailable');

      const baseScale = Math.max(boxW / img.naturalWidth, boxH / img.naturalHeight);
      const drawW = img.naturalWidth * baseScale * zoom * (outW / boxW);
      const drawH = img.naturalHeight * baseScale * zoom * (outH / boxH);
      const drawX = (outW - drawW) / 2 + offset.x * (outW / boxW);
      const drawY = (outH - drawH) / 2 + offset.y * (outH / boxH);

      ctx.clearRect(0, 0, outW, outH);
      ctx.drawImage(img, drawX, drawY, drawW, drawH);

      const blob = await new Promise<Blob | null>((resolve) =>
        canvas.toBlob(resolve, 'image/png')
      );
      if (!blob) throw new Error('Failed to render cropped image');

      const formData = new FormData();
      formData.append('file', blob, `cropped_${Date.now()}.png`);
      const res = await fetch('/api/upload', { method: 'POST', body: formData });
      if (!res.ok) throw new Error('Upload failed');
      const data = await res.json();
      if (!data?.url) throw new Error('Invalid upload response');

      onApply(data.url);
    } catch (err: any) {
      setError(err?.message || 'Unable to crop image (check CORS or try re-uploading).');
    } finally {
      setSaving(false);
    }
  };

  return (
    <div
      style={{
        position: 'fixed',
        inset: 0,
        background: 'rgba(15, 23, 42, 0.55)',
        zIndex: 99999,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: 20,
      }}
      onClick={onCancel}
    >
      <div
        style={{
          width: '100%',
          maxWidth: 420,
          background: '#FFFFFF',
          borderRadius: 16,
          border: '1px solid #E2E8F0',
          padding: 20,
          boxShadow: '0 20px 50px rgba(15, 23, 42, 0.25)',
        }}
        onClick={(e) => e.stopPropagation()}
      >
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: 14 }}>
          <h3 style={{ margin: 0, fontSize: 16, fontWeight: 700, color: '#111827' }}>Crop Photo</h3>
          <button type="button" className="studio-icon-btn" onClick={onCancel}>
            <X size={16} />
          </button>
        </div>

        <p style={{ fontSize: 12, color: '#64748B', margin: '0 0 14px 0' }}>
          Drag image to reposition and use the slider to zoom before cropping.
        </p>

        <div style={{ display: 'flex', justifyContent: 'center', marginBottom: 16 }}>
          <div
            onMouseDown={handleMouseDown}
            style={{
              width: boxW,
              height: boxH,
              borderRadius: 10,
              border: '2px solid #111827',
              overflow: 'hidden',
              position: 'relative',
              background: '#F1F5F9',
              cursor: dragging ? 'grabbing' : 'grab',
              userSelect: 'none',
            }}
          >
            <img
              ref={imgRef}
              src={imageUrl}
              crossOrigin="anonymous"
              alt="Crop preview"
              draggable={false}
              style={{
                position: 'absolute',
                left: '50%',
                top: '50%',
                minWidth: '100%',
                minHeight: '100%',
                objectFit: 'cover',
                transform: `translate(calc(-50% + ${offset.x}px), calc(-50% + ${offset.y}px)) scale(${zoom})`,
                pointerEvents: 'none',
              }}
            />
          </div>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: 10, marginBottom: 14 }}>
          <ZoomOut size={15} color="#64748B" />
          <input
            type="range"
            min="1"
            max="3"
            step="0.05"
            value={zoom}
            onChange={(e) => setZoom(parseFloat(e.target.value))}
            style={{ flex: 1, accentColor: '#111827', cursor: 'pointer' }}
          />
          <ZoomIn size={15} color="#64748B" />
        </div>

        {error && (
          <div className="auth-error" style={{ marginBottom: 12 }}>
            {error}
          </div>
        )}

        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
          <button type="button" className="studio-btn-secondary" onClick={onCancel} disabled={saving}>
            Cancel
          </button>
          <button type="button" className="studio-btn-primary" onClick={handleCropSave} disabled={saving}>
            <Check size={14} />
            <span>{saving ? 'Cropping...' : 'Apply Crop'}</span>
          </button>
        </div>
      </div>
    </div>
  );
}
