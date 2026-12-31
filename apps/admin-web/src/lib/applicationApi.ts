import { auth } from './firebase';
export async function applicationApi<T>(path: string, body?: unknown): Promise<T> {
  const raw = import.meta.env.VITE_VIFARM_API_URL as string | undefined;
  const url = raw ? new URL(raw) : null;
  const emulator = import.meta.env.VITE_USE_FIREBASE_EMULATORS === 'true';
  const allowLocal = emulator || (import.meta.env.DEV && import.meta.env.VITE_ALLOW_LOCAL_API === 'true');
  if (!url || url.username || url.password || url.search || url.hash ||
      (url.protocol !== 'https:' && !(allowLocal && url.protocol === 'http:' && ['localhost', '127.0.0.1'].includes(url.hostname)))) throw new Error('Chưa cấu hình dịch vụ ViFarm.');
  const user = auth.currentUser;
  if (!user) throw new Error('Vui lòng đăng nhập Firebase.');
  for (let attempt = 0; attempt < 2; attempt++) {
    let tokenTimer: ReturnType<typeof setTimeout> | undefined;
    let token: string;
    try {
      token = await Promise.race([
        user.getIdToken(attempt === 1),
        new Promise<never>((_, reject) => {
          tokenTimer = setTimeout(() => reject(new Error('Không lấy được xác thực đúng hạn. Vui lòng thử lại.')), 8000);
        }),
      ]);
    } finally { if (tokenTimer !== undefined) clearTimeout(tokenTimer); }
    if (auth.currentUser?.uid !== user.uid) throw new Error('Phiên đăng nhập đã thay đổi.');
    const response = await fetch(`${raw!.replace(/\/+$/, '')}${path}`, { method: body === undefined ? 'GET' : 'POST', headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', 'X-Request-ID': crypto.randomUUID() }, body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(path.startsWith('/v1/ai/') ? 35000 : 15000) });
    if (auth.currentUser?.uid !== user.uid) throw new Error('Phiên đăng nhập đã thay đổi.');
    if (response.status === 401 && attempt === 0) continue;
    if (!response.ok) throw new Error(response.status === 503 ? 'Dịch vụ chưa sẵn sàng. Chưa có kết quả xác thực.' : response.status === 429 ? 'Quá nhiều yêu cầu. Vui lòng thử lại sau.' : 'Không thể thực hiện yêu cầu với quyền hiện tại.');
    const data = await response.json() as T;
    if (auth.currentUser !== user) throw new Error('Phiên đăng nhập đã thay đổi.');
    return data;
  }
  throw new Error('Vui lòng đăng nhập lại.');
}
