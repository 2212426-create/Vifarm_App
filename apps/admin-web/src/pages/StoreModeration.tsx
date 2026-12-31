import { useState, useEffect, useRef } from 'react';
import { collection, query, onSnapshot } from 'firebase/firestore';
import { db } from '../lib/firebase';
import { applicationApi } from '../lib/applicationApi';
import { useAuth } from '../components/auth-provider';
import { Store, CheckCircle, XCircle, AlertCircle, Eye, Search } from 'lucide-react';

interface StoreRegistrationItem {
  id: string;
  ownerId: string;
  storeName: string;
  ownerName: string;
  storeType: string;
  businessSubtype?: string;
  contactName: string;
  phone: string;
  region: string;
  address: string;
  status: string;
  operatingStatus: string;
  rejectionReason?: string;
  verificationDocs: string[];
  taxCode?: string;
  representative?: string;
  updatedAt: number;
  version: number;
}

interface PrivateRegistration {
  documentIds: string[];
  taxCode: string;
  representative: string;
  audit: { actorUid: string; action: string; reason: string; internalNote: string; createdAtMs: number; version: number }[];
}

export function StoreModeration() {
  const { user } = useAuth();
  const canReview = !!user && ['admin', 'moderator'].includes(user.role);
  const [stores, setStores] = useState<StoreRegistrationItem[]>([]);
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<'all' | 'pending' | 'needs_changes' | 'approved' | 'rejected'>('pending');
  const [selectedDocs, setSelectedDocs] = useState<(PrivateRegistration & {storeId: string}) | null>(null);
  const [preview, setPreview] = useState<{mimeType: string; contentBase64: string} | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [listError, setListError] = useState('');
  const [refresh, setRefresh] = useState(0);
  const [page, setPage] = useState(1);
  const busyRef = useRef(false);
  const active = useRef(true);
  const actor = useRef(user);
  actor.current = user;
  const documentGeneration = useRef(0);
  useEffect(() => { active.current = true; return () => { active.current = false; documentGeneration.current++; }; }, []);
  const showDocuments = async (storeId: string) => {
    const generation = ++documentGeneration.current;
    setError(''); setPreview(null); setSelectedDocs(null);
    try { const data = await applicationApi<PrivateRegistration>(`/v1/stores/${encodeURIComponent(storeId)}/registration`); if (documentGeneration.current === generation) setSelectedDocs({storeId,...data}); }
    catch { if (active.current && documentGeneration.current === generation) setError('Không tải được hồ sơ riêng tư. Hãy kiểm tra phiên đăng nhập và thử lại.'); }
  };
  const showDocument = async (documentId: string) => {
    if (!selectedDocs) return;
    const generation = ++documentGeneration.current;
    setPreview(null);
    try { const data = await applicationApi<{mimeType:string;contentBase64:string}>(`/v1/stores/${encodeURIComponent(selectedDocs.storeId)}/documents/${encodeURIComponent(documentId)}`); if (documentGeneration.current === generation) setPreview(data); }
    catch { if (active.current && documentGeneration.current === generation) setError('Không đọc được tài liệu. Vui lòng thử lại.'); }
  };

  useEffect(() => {
    let current = true;
    documentGeneration.current++; setSelectedDocs(null); setPreview(null);
    setLoading(true); setListError(''); setStores([]);
    if (!canReview) { setLoading(false); return; }
    const q = query(collection(db, 'stores'));
    const unsubscribe = onSnapshot(q, (snapshot) => {
      if (!current) return;
      const items: StoreRegistrationItem[] = snapshot.docs.map((docSnap) => {
        const data = docSnap.data();
        return {
          id: docSnap.id,
          ownerId: data.ownerId || '',
          storeName: data.storeName || '',
          ownerName: data.ownerName || '',
          storeType: data.storeType || 'individual',
          businessSubtype: data.businessSubtype,
          contactName: data.contactName || '',
          phone: data.phone || '',
          region: data.region || '',
          address: data.address || '',
          status: data.status || 'pending',
          operatingStatus: data.operatingStatus || 'active',
          rejectionReason: data.rejectionReason,
          verificationDocs: data.verificationDocs || [],
          taxCode: data.taxCode,
          representative: data.representative,
          updatedAt: data.updatedAt?.toMillis?.() ?? data.updatedAt ?? 0,
          version: data.version || 1,
        };
      });
      setStores(items);
      setLoading(false); setListError('');
    }, () => { if (current) { setLoading(false); setListError('Không tải được danh sách gian hàng.'); } });

    return () => { current = false; documentGeneration.current++; unsubscribe(); };
  }, [user?.uid, user?.role, refresh, canReview]);

  const runAction = async (store: StoreRegistrationItem, send: () => Promise<unknown>) => {
    if (!canReview || store.ownerId === user?.uid || busyRef.current || loading || listError) return;
    const uid = user!.uid;
    busyRef.current = true; setBusy(true); setError('');
    try { await send(); }
    catch { if (active.current && actor.current?.uid === uid) setError('Chưa xác nhận được kết quả thao tác. Kiểm tra trạng thái hiện tại và audit trước khi thử lại.'); }
    finally { busyRef.current = false; if (active.current) setBusy(false); }
  };

  const review = async (store: StoreRegistrationItem, action: string, reason = '') => {
    if (store.status !== 'pending' || reason.length > 2000) return;
    await runAction(store, () => applicationApi(`/v1/admin/stores/${encodeURIComponent(store.id)}/review`, {
      requestId: `review_${store.version}_${action}`, expectedVersion:store.version, action, reason,
    }));
  };
  const handleApprove = (store: StoreRegistrationItem) => review(store, 'approved');
  const handleRequestChanges = (store: StoreRegistrationItem) => {
    const reason=prompt('Nhập nội dung cần bổ sung:'); if(reason?.trim()) void review(store,'needs_changes',reason.trim());
  };
  const handleReject = (store: StoreRegistrationItem) => {
    const reason=prompt('Nhập lý do từ chối:'); if(reason?.trim()) void review(store,'rejected',reason.trim());
  };

  const handleToggleOperatingStatus = async (store: StoreRegistrationItem) => {
    if (store.status !== 'approved') return;
    const nextStatus = store.operatingStatus === 'active' ? 'suspended' : 'active';
    await runAction(store, () => applicationApi(`/v1/admin/stores/${encodeURIComponent(store.id)}/operating-status`, {
      requestId: `operating_${crypto.randomUUID()}`,
      expectedVersion: store.version,
      expectedOperatingStatus: store.operatingStatus,
      expectedUpdatedAt: store.updatedAt,
      operatingStatus: nextStatus,
    }));
  };

  const filteredStores = stores.filter((s) => {
    const matchesSearch = s.storeName.toLowerCase().includes(search.toLowerCase()) || s.contactName.toLowerCase().includes(search.toLowerCase()) || s.phone.includes(search);
    const matchesFilter = filter === 'all' || s.status === filter;
    return matchesSearch && matchesFilter;
  });
  const totalPages = Math.max(1, Math.ceil(filteredStores.length / 20));
  useEffect(() => setPage(1), [search, filter]);
  useEffect(() => setPage(p => Math.min(p, totalPages)), [totalPages]);
  const visibleStores = filteredStores.slice((page - 1) * 20, page * 20);

  return (
    <div className="space-y-6">
      {error && <p role="alert" className="p-4 text-red-500">{error}</p>}
      {listError && <p role="alert" className="p-4 text-error">{listError} <button className="underline" onClick={() => setRefresh(n => n + 1)}>Thử lại</button></p>}
      <div className="flex items-center justify-between">
        <div>
          <h2 className="text-2xl font-bold text-on-surface flex items-center gap-2">
            <Store className="w-7 h-7 text-primary" />
            Kiểm Duyệt Đăng Ký Gian Hàng Nông Nghiệp
          </h2>
          <p className="text-sm text-on-surface-variant">Thẩm định hồ sơ nhà vườn, đại lý vật tư, doanh nghiệp nông nghiệp</p>
        </div>
      </div>

      {/* Filter & Search Bar */}
      <div className="flex flex-wrap gap-4 items-center bg-surface-low p-4 rounded-xl">
        <div className="relative flex-1">
          <Search className="w-4 h-4 absolute left-3 top-3 text-on-surface-variant" />
          <input
            type="text"
            placeholder="Tìm theo tên gian hàng, SĐT, người liên hệ..."
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            className="w-full pl-9 pr-4 py-2 bg-surface border border-outline-variant/30 rounded-lg text-sm"
          />
        </div>

        <select
          value={filter}
          onChange={(e) => setFilter(e.target.value as any)}
          className="px-3 py-2 bg-surface border border-outline-variant/30 rounded-lg text-sm"
        >
          <option value="pending">Chờ xét duyệt</option>
          <option value="needs_changes">Cần bổ sung</option>
          <option value="approved">Đã duyệt</option>
          <option value="rejected">Bị từ chối</option>
          <option value="all">Tất cả hồ sơ</option>
        </select>
      </div>

      {/* Store Registrations Table */}
      <div className="bg-surface-low rounded-xl overflow-x-auto border border-outline-variant/20">
        <table className="w-full min-w-[1000px] text-left border-collapse">
          <thead>
            <tr className="border-b border-outline-variant/20 text-xs font-semibold text-on-surface-variant uppercase bg-surface">
              <th className="p-4">Gian hàng</th>
              <th className="p-4">Loại hình</th>
              <th className="p-4">Người liên hệ / SĐT</th>
              <th className="p-4">Khu vực / Địa chỉ</th>
              <th className="p-4">Giấy tờ xác minh</th>
              <th className="p-4">Trạng thái hồ sơ</th>
              <th className="p-4 text-right">Thao tác</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-outline-variant/10 text-sm">
            {loading ? <tr><td colSpan={7} className="p-6 text-center">Đang tải gian hàng…</td></tr> : listError ? <tr><td colSpan={7} className="p-6 text-center">Danh sách chưa tải thành công.</td></tr> : visibleStores.length === 0 ? <tr><td colSpan={7} className="p-6 text-center">Không có gian hàng phù hợp.</td></tr> : visibleStores.map((store) => (
              <tr key={store.id} className="hover:bg-surface-high/50">
                <td className="p-4 font-semibold text-on-surface">{store.storeName}</td>
                <td className="p-4">
                  <span className="px-2 py-0.5 text-xs rounded bg-surface-high text-on-surface">
                    {store.storeType === 'individual' ? 'Cá nhân / Nhà vườn' : `Đơn vị (${store.businessSubtype || 'Doanh nghiệp'})`}
                  </span>
                </td>
                <td className="p-4">
                  <div>{store.contactName}</div>
                  <div className="text-xs text-on-surface-variant">{store.phone}</div>
                </td>
                <td className="p-4">
                  <div>{store.region}</div>
                  <div className="text-xs text-on-surface-variant">{store.address}</div>
                </td>
                <td className="p-4">
                  <button onClick={() => void showDocuments(store.id)} className="text-primary text-sm underline">Xem hồ sơ riêng tư</button>
                </td>
                <td className="p-4">
                  <div className="flex flex-col gap-1">
                    <span
                      className={`px-2 py-0.5 text-xs rounded-full font-semibold w-max ${
                        store.status === 'approved'
                          ? 'bg-green-500/20 text-green-400'
                          : store.status === 'rejected'
                          ? 'bg-red-500/20 text-red-400'
                          : store.status === 'needs_changes'
                          ? 'bg-orange-500/20 text-orange-400'
                          : 'bg-yellow-500/20 text-yellow-400'
                      }`}
                    >
                      {store.status === 'approved'
                        ? 'Đã duyệt'
                        : store.status === 'rejected'
                        ? 'Bị từ chối'
                        : store.status === 'needs_changes'
                        ? 'Cần bổ sung'
                        : 'Chờ duyệt'}
                    </span>
                    {store.rejectionReason && (
                      <span className="text-xs text-red-400 italic">Lý do: {store.rejectionReason}</span>
                    )}
                  </div>
                </td>
                <td className="p-4 text-right space-x-2">
                  <button
                    disabled={!canReview || store.ownerId === user?.uid || busy || !!listError || store.status !== 'pending'} onClick={() => handleApprove(store)}
                    className="p-1.5 hover:bg-green-500/20 text-green-400 rounded-lg"
                    title="Phê duyệt gian hàng"
                  >
                    <CheckCircle className="w-5 h-5" />
                  </button>
                  <button
                    disabled={!canReview || store.ownerId === user?.uid || busy || !!listError || store.status !== 'pending'} onClick={() => handleRequestChanges(store)}
                    className="p-1.5 hover:bg-orange-500/20 text-orange-400 rounded-lg"
                    title="Yêu cầu bổ sung thông tin"
                  >
                    <AlertCircle className="w-5 h-5" />
                  </button>
                  <button
                    disabled={!canReview || store.ownerId === user?.uid || busy || !!listError || store.status !== 'pending'} onClick={() => handleReject(store)}
                    className="p-1.5 hover:bg-red-500/20 text-red-400 rounded-lg"
                    title="Từ chối hồ sơ"
                  >
                    <XCircle className="w-5 h-5" />
                  </button>
                  {store.status === 'approved' && (
                    <button
                      disabled={!canReview || store.ownerId === user?.uid || busy || !!listError}
                      onClick={() => handleToggleOperatingStatus(store)}
                      className={`px-2 py-1 text-xs rounded ${store.operatingStatus === 'active' ? 'bg-red-500/20 text-red-400' : 'bg-green-500/20 text-green-400'}`}
                    >
                      {store.operatingStatus === 'active' ? 'Tạm ngưng' : 'Mở lại'}
                    </button>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <nav aria-label="Trang gian hàng" className="flex flex-wrap justify-between gap-3">
        <span>{loading || listError ? 'Chưa có danh sách đầy đủ' : `${filteredStores.length} gian hàng — Trang ${page}/${totalPages}`}</span>
        <div className="flex gap-3"><button disabled={loading || !!listError || page <= 1} onClick={() => setPage(p => p - 1)}>Trước</button><button disabled={loading || !!listError || page >= totalPages} onClick={() => setPage(p => p + 1)}>Tiếp</button></div>
      </nav>

      {/* Verification Docs Preview Modal */}
      {selectedDocs && (
        <div className="fixed inset-0 z-50 bg-black/70 flex items-center justify-center p-4">
          <div className="bg-surface p-6 rounded-2xl max-w-2xl w-full max-h-[80vh] overflow-y-auto">
            <div className="flex justify-between items-center mb-4">
              <h3 className="font-bold text-lg text-on-surface">Tài Liệu Xác Minh Gian Hàng (Bảo mật)</h3>
              <button onClick={() => { documentGeneration.current++; setSelectedDocs(null); setPreview(null); }} className="text-on-surface-variant hover:text-on-surface font-bold">✕</button>
            </div>
            <div className="space-y-3">
              <p>Mã số thuế: {selectedDocs.taxCode || 'Không có'}</p>
              <p>Người đại diện: {selectedDocs.representative || 'Không có'}</p>
              {selectedDocs.audit?.map((entry, i) => <div key={i} className="p-2 border rounded">
                <strong>v{entry.version} • {entry.action}</strong>
                <p>{entry.reason}</p><p>{entry.internalNote}</p>
                <small>{entry.actorUid} • {Number.isFinite(entry.createdAtMs) ? new Date(entry.createdAtMs).toLocaleString('vi-VN') : 'Không có thời gian'}</small>
              </div>)}
              {selectedDocs.documentIds.length === 0 && <p>Hồ sơ không có giấy tờ được chọn.</p>}
              {selectedDocs.documentIds.map((id,i) => <button key={id} className="m-2 underline" onClick={() => void showDocument(id)}>Tài liệu {i+1}</button>)}
              {preview && (preview.mimeType.startsWith('image/') ? <img src={`data:${preview.mimeType};base64,${preview.contentBase64}`} alt="Giấy tờ riêng tư" className="max-h-96 object-contain" />
                : <a download="verification.pdf" href={`data:application/pdf;base64,${preview.contentBase64}`}>Tải tài liệu PDF</a>)}
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
