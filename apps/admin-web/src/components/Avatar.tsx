import React, { useState } from 'react';
import { cloudinaryImageDelivery } from '../lib/cloudinaryImage';

function initials(name?: string | null) {
  const value = (name || 'A').trim();
  return value.split(/\s+/).slice(0, 2).map(part => part[0]).join('').toUpperCase() || 'A';
}

interface AvatarProps {
  src?: string | null;
  name?: string | null;
  className?: string;
  textClassName?: string;
}

/** Keeps the source URL but replaces failed images with readable initials. */
export function Avatar({ src, name, className = 'w-10 h-10', textClassName = 'text-primary font-bold' }: AvatarProps) {
  const [failedSrc, setFailedSrc] = useState<string | null>(null);
  return (
    <div className={`${className} rounded-full overflow-hidden flex items-center justify-center bg-surface-high border border-outline-variant/20`}>
      {src?.trim() && failedSrc !== src ? (
        <img src={cloudinaryImageDelivery(src)} alt="" aria-hidden="true" loading="lazy" decoding="async" className="w-full h-full object-cover" referrerPolicy="no-referrer" onError={() => setFailedSrc(src)} />
      ) : (
        <span aria-label={name || 'Avatar'} className={textClassName}>{initials(name)}</span>
      )}
    </div>
  );
}
