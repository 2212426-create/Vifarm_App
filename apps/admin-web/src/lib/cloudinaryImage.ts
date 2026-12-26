/** Public CDN rendering only; source metadata and signed URLs stay untouched. */
export function cloudinaryImageDelivery(source?: string | null, displayWidth = 80): string {
  const raw = source?.trim() || '';
  let url: URL;
  try { url = new URL(raw); } catch { return raw; }
  if (url.protocol !== 'https:' || url.hostname !== 'res.cloudinary.com' || url.search || url.hash) return raw;
  const marker = '/image/upload/';
  const at = url.pathname.indexOf(marker);
  if (at < 0) return raw;
  const tail = url.pathname.slice(at + marker.length), first = tail.split('/')[0];
  if (first.includes(',') || first.startsWith('s--') || /^(t_|q_|f_|w_|h_|c_)/.test(first)) return raw;
  const requested = Number.isFinite(displayWidth) ? displayWidth * 2 : 960;
  const size = requested <= 160 ? 160 : requested <= 480 ? 480 : 960;
  url.pathname = `${url.pathname.slice(0, at + marker.length)}c_limit,w_${size}/q_auto/f_auto/${tail}`;
  return url.toString();
}
