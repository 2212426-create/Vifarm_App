from pathlib import Path
r=Path(__file__).resolve().parents[1]
p=r/'apps/admin-web/src/pages/Dashboard.tsx';s=p.read_text(encoding='utf8')
s=s.replace("import { useState, useEffect } from 'react';", "import { useState, useEffect } from 'react';\nimport { applicationApi } from '../lib/applicationApi';")
s=s.replace("import { db, collection, onSnapshot, getCountFromServer, getDocs } from '../lib/firebase';",'')
a=s.index('  // Helper to construct 7 days date buckets');b=s.index('  const getReportColor',a)
s=s[:a]+'''  const [error, setError] = useState<string | null>(null);
  const [hasTelemetry, setHasTelemetry] = useState(false);
  useEffect(() => {
    let active = true;
    async function load() {
      try {
        const result = await applicationApi<{
          totals: {users: number; videos: number; reports: number; pendingReports: number};
          days: Array<{day: string; visits: number | null; uploads: number | null; registrations: number | null; newReports: number | null}>;
          recentReports: Report[];
        }>('/v1/admin/analytics');
        if (!active) return;
        setTotalUsers(result.totals.users); setTotalVideos(result.totals.videos);
        setTotalReports(result.totals.reports); setPendingReports(result.totals.pendingReports);
        setRecentReports(result.recentReports);
        setTrafficChartData(result.days.map(d => ({...d, name: d.day})));
        setReportsChartData(result.days.map(d => ({name: d.day, newReports: d.newReports})));
        setHasTelemetry(result.days.some(d => d.visits !== null));
        setReasonStats([]); setError(null);
      } catch (_) { if (active) setError('Không thể tải thống kê đã xác thực. Vui lòng kiểm tra kết nối dịch vụ.'); }
      finally { if (active) setLoading(false); }
    }
    void load();
    const timer = setInterval(() => { void load(); }, 60000);
    return () => { active = false; clearInterval(timer); };
  }, []);

'''+s[b:]
s=s.replace('<div className="space-y-6">','''<div className="space-y-6">
      {error && <p role="alert" className="text-error">{error}</p>}
      {!error && !loading && !hasTelemetry && <p>Chưa có dữ liệu phiên truy cập. Các điểm chưa được ghi nhận được để trống.</p>}
      <p className="text-xs text-on-surface-variant">Thống kê ngày theo UTC. Lượt truy cập là phiên đăng nhập được ghi nhận, chống trùng theo tài khoản trong 15 phút.</p>''',1)
for expression in ['formatNumber(totalUsers)','formatNumber(totalVideos)','formatNumber(totalReports)','pendingReports']:
 s=s.replace("loading ? '...' : "+expression,"loading || error ? '—' : "+expression)
p.write_text(s,encoding='utf8')
