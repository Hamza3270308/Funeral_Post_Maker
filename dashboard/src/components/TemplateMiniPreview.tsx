'use client';

import React, { useEffect, useRef, useState } from 'react';
import { Image as ImageIcon } from 'lucide-react';

export interface PreviewTemplateData {
  _id: string;
  title: string;
  width?: number;
  height?: number;
  background?: {
    type?: 'color' | 'image' | 'gradient' | string;
    value?: string;
    opacity?: number;
  };
  textLayers?: Array<{
    id?: string;
    content?: string;
    x?: number;
    y?: number;
    width?: number;
    height?: number;
    fontSize?: number;
    fontFamily?: string;
    color?: string;
    fontWeight?: string;
    fontStyle?: string;
    alignment?: 'left' | 'center' | 'right' | string;
    rotation?: number;
    opacity?: number;
    hidden?: boolean;
  }>;
  imageLayers?: Array<{
    id?: string;
    type?: string;
    url?: string;
    maskShape?: string;
    frameStyle?: string;
    x?: number;
    y?: number;
    width?: number;
    height?: number;
    rotation?: number;
    opacity?: number;
    zIndex?: number;
    borderWidth?: number;
    borderColor?: string;
    hidden?: boolean;
  }>;
  shapeLayers?: Array<{
    id?: string;
    shapeType?: string;
    x?: number;
    y?: number;
    width?: number;
    height?: number;
    fillColor?: string;
    strokeColor?: string;
    strokeWidth?: number;
    rotation?: number;
    opacity?: number;
    zIndex?: number;
    hidden?: boolean;
  }>;
}

function resolveAssetUrl(url?: string): string {
  if (!url) return '';
  if (url.startsWith('http://') || url.startsWith('https://') || url.startsWith('data:')) {
    return url;
  }
  if (url.startsWith('/')) {
    return url;
  }
  return url;
}

export default function TemplateMiniPreview({ template }: { template: PreviewTemplateData }) {
  const containerRef = useRef<HTMLDivElement>(null);
  const [scale, setScale] = useState(0.2);

  const canvasW = template.width && template.width > 0 ? template.width : 1080;
  const canvasH = template.height && template.height > 0 ? template.height : 1920;

  useEffect(() => {
    const el = containerRef.current;
    if (!el) return;

    const updateScale = () => {
      const rect = el.getBoundingClientRect();
      if (rect.width > 0) {
        setScale(rect.width / canvasW);
      }
    };

    updateScale();
    const observer = new ResizeObserver(updateScale);
    observer.observe(el);
    return () => observer.disconnect();
  }, [canvasW]);

  const bg = template.background || { type: 'color', value: '#FFFFFF' };
  const bgStyle: React.CSSProperties =
    bg.type === 'image' && bg.value
      ? {
          backgroundImage: `url(${resolveAssetUrl(bg.value)})`,
          backgroundSize: 'cover',
          backgroundPosition: 'center',
        }
      : {
          background: bg.value || '#FFFFFF',
        };

  return (
    <div ref={containerRef} className="mini-preview-viewport">
      <div
        className="mini-preview-canvas"
        style={{
          width: canvasW,
          height: canvasH,
          transform: `scale(${scale})`,
          transformOrigin: 'top left',
          ...bgStyle,
        }}
      >
        {/* Shape Layers */}
        {(template.shapeLayers || []).map((layer, idx) => {
          if (layer.hidden) return null;
          const isCircle = layer.shapeType === 'circle';
          const isLine = layer.shapeType === 'line';
          return (
            <div
              key={layer.id || `s-${idx}`}
              style={{
                position: 'absolute',
                left: (layer.x || 0) * canvasW,
                top: (layer.y || 0) * canvasH,
                width: (layer.width || 0.2) * canvasW,
                height: isLine ? Math.max(4, (layer.height || 0.01) * canvasH) : (layer.height || 0.2) * canvasH,
                backgroundColor: layer.fillColor || 'transparent',
                border:
                  (layer.strokeWidth || 0) > 0
                    ? `${layer.strokeWidth}px solid ${layer.strokeColor || '#000'}`
                    : undefined,
                borderRadius: isCircle ? '9999px' : undefined,
                opacity: layer.opacity ?? 1,
                transform: layer.rotation ? `rotate(${layer.rotation}deg)` : undefined,
                zIndex: layer.zIndex ?? 2,
              }}
            />
          );
        })}

        {/* Image / Frame / Sticker Layers */}
        {(template.imageLayers || []).map((layer, idx) => {
          if (layer.hidden) return null;
          const isCircle = layer.maskShape === 'circle';
          const borderRadius = isCircle ? '9999px' : '18px';
          const src = resolveAssetUrl(layer.url);
          const isFramePlaceholder = layer.type === 'frame' && !src;

          return (
            <div
              key={layer.id || `i-${idx}`}
              style={{
                position: 'absolute',
                left: (layer.x || 0) * canvasW,
                top: (layer.y || 0) * canvasH,
                width: (layer.width || 0.3) * canvasW,
                height: (layer.height || 0.3) * canvasH,
                borderRadius,
                overflow: 'hidden',
                opacity: layer.opacity ?? 1,
                transform: layer.rotation ? `rotate(${layer.rotation}deg)` : undefined,
                border:
                  (layer.borderWidth || 0) > 0
                    ? `${layer.borderWidth}px solid ${layer.borderColor || '#FFFFFF'}`
                    : undefined,
                zIndex: layer.zIndex ?? 5,
                backgroundColor: isFramePlaceholder ? 'rgba(148, 163, 184, 0.25)' : undefined,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              {src ? (
                <img
                  src={src}
                  alt=""
                  style={{
                    width: '100%',
                    height: '100%',
                    objectFit: layer.type === 'sticker' ? 'contain' : 'cover',
                    display: 'block',
                  }}
                />
              ) : (
                <ImageIcon size={Math.round(canvasW * 0.08)} color="#64748B" />
              )}
            </div>
          );
        })}

        {/* Text Layers */}
        {(template.textLayers || []).map((layer, idx) => {
          if (layer.hidden) return null;
          const fontSizePx = Math.max(14, (layer.fontSize || 0.04) * canvasW);
          return (
            <div
              key={layer.id || `t-${idx}`}
              style={{
                position: 'absolute',
                left: (layer.x || 0) * canvasW,
                top: (layer.y || 0) * canvasH,
                width: (layer.width || 0.8) * canvasW,
                color: layer.color || '#111827',
                fontSize: fontSizePx,
                fontFamily: layer.fontFamily || 'Inter, sans-serif',
                fontWeight: layer.fontWeight === 'bold' ? 700 : 400,
                fontStyle: layer.fontStyle === 'italic' ? 'italic' : 'normal',
                textAlign: (layer.alignment as 'left' | 'center' | 'right') || 'center',
                lineHeight: 1.25,
                whiteSpace: 'pre-wrap',
                wordBreak: 'break-word',
                opacity: layer.opacity ?? 1,
                transform: layer.rotation ? `rotate(${layer.rotation}deg)` : undefined,
                zIndex: 10 + idx,
              }}
            >
              {layer.content || ''}
            </div>
          );
        })}
      </div>
    </div>
  );
}
