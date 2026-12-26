import { useEffect, useRef, useState } from 'react';
import { applicationApi } from '../lib/applicationApi';
import { useAuth } from '../components/auth-provider';
import { campaignLocalDate, campaignValidation, emptyCampaign, type Campaign } from '../lib/campaignForm';

export function Campaigns() {
  const { user } = useAuth();
  const [rows, setRows] = useState<Campaign[]>([]);
  const [draft, setDraft] = useState<Campaign>(emptyCampaign);
  const [regionText, setRegionText] = useState(''), [hashtagText, setHashtagText] = useState('');
  const [loading, setLoading] = useState(true), [loadError, setLoadError] = useState('');
  const [error, setError] = useState(''), [notice, setNotice] = useState(''), [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState(false), [uncertain, setUncertain] = useState(false);
  const [nextCursor, setNextCursor] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const lock = useRef(false), generation = useRef(0);
  const reading = useRef(false);
  const actor = useRef(user); actor.current = user;
  const select = (row?: Campaign) => {
    if (lock.current || loading || loadError) return;
    setDraft(row ? { ...row, revision: row.revision ?? 0 } : emptyCampaign());
    setRegionText(row?.regions.join(', ') ?? ''); setHashtagText(row?.hashtags.join(', ') ?? '');
    setEditing(!!row); setError(''); setNotice(''); setUncertain(false);
  };
  const load = async (append = false) => {
    if (append && !nextCursor) return;
    const current = ++generation.current;
    const uid = actor.current?.uid;
    reading.current = true;
    setLoading(true); setLoadError('');
    try {
      const result = await applicationApi<{ campaigns: Campaign[]; nextCursor?: string | null }>(`/v1/admin/campaigns${append ? `?cursor=${encodeURIComponent(nextCursor!)}` : ''}`);
      if (current === generation.current && uid === actor.current?.uid) {
        setRows(previous => append ? [...new Map([...previous, ...result.campaigns].map(row => [row.id,row])).values()] : result.campaigns);
        setNextCursor(result.nextCursor ?? null);
      }
    } catch {
      if (current === generation.current) setLoadError('Không tải được danh sách chiến dịch.');
    } finally { if (current === generation.current) { reading.current = false; setLoading(false); } }
  };
  const refreshOnReturn = useRef(() => {});
  refreshOnReturn.current = () => {
    // Refresh only the list: an unsaved draft retains its revision so the API
    // still rejects concurrent edits. Never invalidate an in-flight save.
    if (!lock.current && !reading.current && document.visibilityState === 'visible') void load();
  };
  useEffect(() => {
    const refresh = () => refreshOnReturn.current();
    window.addEventListener('focus', refresh);
    document.addEventListener('visibilitychange', refresh);
    return () => {
      window.removeEventListener('focus', refresh);
      document.removeEventListener('visibilitychange', refresh);
    };
  }, []);
  useEffect(() => { setRows([]); setDraft(emptyCampaign()); setEditing(false); setRegionText(''); setHashtagText(''); setError(''); setNotice(''); setUncertain(false); void load(); return () => { generation.current++; }; }, [user?.uid, user?.role]);
  const submit = async () => {
    if (lock.current || user?.role !== 'admin' || loading || loadError || uncertain) return;
    const submission = { ...draft, name: draft.name.trim(), regions: regionText.split(',').map(v => v.trim()).filter(Boolean), hashtags: hashtagText.split(',').map(v => v.trim()).filter(Boolean) };
    const validation = campaignValidation(submission);
    if (validation) { setError(validation); return; }
    const uid = user.uid, current = generation.current;
    lock.current = true; setBusy(true); setError(''); setNotice('');
    try {
      const { id, revision, ...body } = submission;
      await applicationApi(`/v1/admin/campaigns/${encodeURIComponent(id)}`, { ...body, expectedRevision: editing ? revision ?? 0 : null });
      if (current !== generation.current || actor.current?.uid !== uid) return;
      setNotice('Đã lưu chiến dịch.'); setDraft(emptyCampaign()); setEditing(false); setRegionText(''); setHashtagText('');
      // A refresh failure is distinct from an acknowledged save; never invite a duplicate POST.
      await load();
    } catch {
      if (current === generation.current && actor.current?.uid === uid) {
        setError('Chưa xác nhận được kết quả lưu. Tải lại danh sách và chọn lại bản hiện tại trước khi thực hiện thao tác khác.');
        setRows([]);
        setUncertain(true);
      }
    } finally { lock.current = false; if (actor.current?.uid === uid) setBusy(false); }
  };
  const normalize = (text: string) => text.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[đĐ]/g, 'd').toLocaleLowerCase('vi');
  const filteredRows = rows.filter(row => normalize(`${row.name} ${row.id}`).includes(normalize(search.trim())));
  return <section className="space-y-4">
    <h1 className="text-2xl font-bold">Chiến dịch địa phương</h1>
    <p>Thời gian theo múi giờ thiết bị; mỗi lần tải tối đa 50 cấu hình. Tải lại danh sách để cập nhật thay đổi mới.</p>
    {loadError && <p role="alert" className="text-error">{loadError}</p>}
    {error && <p role="alert" className="text-error">{error}</p>}
    {notice && <p role="status">{notice}</p>}
    <button disabled={busy || loading} onClick={() => void load()} className="underline disabled:opacity-50">{loading ? 'Đang tải…' : 'Tải lại danh sách'}</button>
    <label className="block">Tìm trong danh sách đã tải<input value={search} onChange={e => setSearch(e.target.value)} className="block p-2 bg-surface-high w-full max-w-2xl" /></label>
    {!loading && !loadError && !uncertain && rows.length === 0 && <p>Chưa có chiến dịch.</p>}
    {!loading && !loadError && rows.length > 0 && filteredRows.length === 0 && <p>Chưa tìm thấy trong các chiến dịch đã tải.{nextCursor ? ' Bạn có thể tải thêm.' : ''}</p>}
    {!loadError && <div className="flex flex-wrap gap-2">{filteredRows.map(row => <button disabled={busy || loading} className="p-3 border rounded max-w-full break-words" key={row.id} onClick={() => select(row)}>{row.name} — {row.endsAt <= Date.now() ? 'Đã kết thúc' : row.status === 'active' ? 'Hoạt động' : 'Tạm dừng'}</button>)}</div>}
    {nextCursor && <button disabled={busy || loading || uncertain} onClick={() => void load(true)} className="underline">Tải thêm chiến dịch</button>}
    {user?.role === 'admin' && <form className="max-w-2xl" onSubmit={e => { e.preventDefault(); void submit(); }}>
      <fieldset disabled={busy || loading || !!loadError} className="space-y-3 disabled:opacity-60">
        <button type="button" disabled={uncertain} onClick={() => select()}>Tạo cấu hình mới</button>
        <label className="block">Mã chiến dịch<input required readOnly={editing} pattern="[A-Za-z0-9_-]{1,128}" value={draft.id} onChange={e => setDraft({ ...draft, id: e.target.value })} className="block p-2 bg-surface-high w-full" /></label>
        <label className="block">Tên<input required maxLength={120} value={draft.name} onChange={e => setDraft({ ...draft, name: e.target.value })} className="block p-2 bg-surface-high w-full" /></label>
        {(['startsAt', 'endsAt'] as const).map(key => <label className="block" key={key}>{key === 'startsAt' ? 'Bắt đầu' : 'Kết thúc'}<input required type="datetime-local" value={campaignLocalDate(draft[key])} onChange={e => setDraft({ ...draft, [key]: new Date(e.target.value).getTime() })} className="block p-2 bg-surface-high w-full" /></label>)}
        <label className="block">Vùng (cách nhau bằng dấu phẩy)<input value={regionText} onChange={e => setRegionText(e.target.value)} className="block p-2 bg-surface-high w-full" /></label>
        <label className="block">Hashtag (cách nhau bằng dấu phẩy)<input value={hashtagText} onChange={e => setHashtagText(e.target.value)} className="block p-2 bg-surface-high w-full" /></label>
        <label className="block">Trọng số<input required type="number" min={0} max={100} step="any" value={Number.isFinite(draft.weight) ? draft.weight : ''} onChange={e => setDraft({ ...draft, weight: e.target.value === '' ? NaN : Number(e.target.value) })} className="block p-2 bg-surface-high w-full" /></label>
        <label className="block">Trạng thái<select value={draft.status} onChange={e => setDraft({ ...draft, status: e.target.value as Campaign['status'] })} className="block p-2 bg-surface-high"><option value="paused">Tạm dừng</option><option value="active">Hoạt động</option></select></label>
        <button disabled={uncertain || busy} className="block p-3 bg-primary text-on-primary disabled:opacity-50">{busy ? 'Đang lưu…' : 'Lưu cấu hình'}</button>
      </fieldset>
    </form>}
  </section>;
}
