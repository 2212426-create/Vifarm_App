import { useState, useEffect, useRef } from 'react';
import { applicationApi } from '../lib/applicationApi';
import { recentReportReasons } from '../lib/dashboardSummary';
import { Users, Video, Eye, CircleSlash, AlertTriangle, RefreshCw } from 'lucide-react';
import { AreaChart, Area, XAxis, YAxis, CartesianGrid, ResponsiveContainer, Tooltip } from 'recharts';

import { formatTimeAgo, formatNumber } from '../lib/utils';
import type { Report } from '../types';
import { clsx } from 'clsx';

interface DashboardProps {
  onNavigate: (tab: string) => void;
}

export function Dashboard({ onNavigate }: DashboardProps) {
  const [totalUsers, setTotalUsers] = useState(0);
  const [totalVideos, setTotalVideos] = useState(0);
  const [totalReports, setTotalReports] = useState(0);
  const [pendingReports, setPendingReports] = useState(0);
  const [recentReports, setRecentReports] = useState<Report[]>([]);
  const [loading, setLoading] = useState(true);

  // States for new dynamic charts
  const [trafficChartData, setTrafficChartData] = useState<any[]>([]);
  const [reportsChartData, setReportsChartData] = useState<any[]>([]);
  const [chartTab, setChartTab] = useState<'traffic' | 'reports'>('traffic');
  const [reasonStats, setReasonStats] = useState<{ name: string; count: number; color: string }[]>([]);

  const [error, setError] = useState<string | null>(null);
  const [hasTelemetry, setHasTelemetry] = useState(false);
  const chartHost = useRef<HTMLDivElement | null>(null);
  const [chartWidth, setChartWidth] = useState(0);
  useEffect(() => {
    const host = chartHost.current;
    if (!host) return;
    const observer = new ResizeObserver(([entry]) => {
      setChartWidth(Math.floor(entry.contentRect.width));
    });
    observer.observe(host);
    return () => observer.disconnect();
  }, []);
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
        setReasonStats(recentReportReasons(result.recentReports)); setError(null);
      } catch (_) { if (active) setError('Không thể tải thống kê đã xác thực. Vui lòng kiểm tra kết nối dịch vụ.'); }
      finally { if (active) setLoading(false); }
    }
    void load();
    const timer = setInterval(() => { void load(); }, 60000);
    return () => { active = false; clearInterval(timer); };
  }, []);

  const getReportColor = (reason: string) => {
    const lower = reason.toLowerCase();
    if (lower.includes('18+') || lower.includes('khỏa') || lower.includes('bạo lực')) return 'text-error border-error/50';
    if (lower.includes('spam')) return 'text-secondary border-secondary/50';
    if (lower.includes('bản quyền')) return 'text-tertiary border-tertiary/50';
    return 'text-on-surface-variant border-outline-variant/50';
  };

  // Custom premium tooltip component for recharts
  const CustomTooltip = ({ active, payload, label }: any) => {
    if (active && payload && payload.length) {
      return (
        <div className="glass-panel p-4 rounded-xl border border-outline-variant/20 shadow-xl text-sm font-label">
          <p className="font-semibold text-on-surface mb-2">{label}</p>
          {payload.map((pld: any) => {
            let labelText = pld.name;
            if (pld.name === 'visits') labelText = 'Lượt truy cập';
            if (pld.name === 'uploads') labelText = 'Video tải lên';
            if (pld.name === 'registrations') labelText = 'Đăng ký mới';
            if (pld.name === 'newReports') labelText = 'Báo cáo mới';
            if (pld.name === 'resolvedReports') labelText = 'Đã xử lý';

            return (
              <div key={pld.name} className="flex items-center gap-2 mt-1.5">
                <span className="w-2.5 h-2.5 rounded-full animate-pulse" style={{ backgroundColor: pld.color || pld.fill }}></span>
                <span className="text-on-surface-variant font-medium">{labelText}:</span>
                <span className="font-bold text-on-surface ml-auto">{pld.value}</span>
              </div>
            );
          })}
        </div>
      );
    }
    return null;
  };

  return (
    <div className="space-y-6">
      {error && <p role="alert" className="text-error">{error}</p>}
      {!error && !loading && !hasTelemetry && <p>Chưa có dữ liệu phiên truy cập. Các điểm chưa được ghi nhận được để trống.</p>}
      <p className="text-xs text-on-surface-variant">Thống kê ngày theo UTC. Lượt truy cập là phiên đăng nhập được ghi nhận, chống trùng theo tài khoản trong 15 phút.</p>
      {/* Metrics Bento Grid */}
      <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4">
        <div className="glass-panel rounded-xl p-6 flex flex-col justify-between">
          <div className="flex justify-between items-start mb-6">
            <div>
              <h3 className="font-label text-xs text-on-surface-variant uppercase tracking-wider">Tổng người dùng</h3>
              <div className="mt-2 flex items-baseline gap-3">
                <span className="font-headline text-4xl font-bold text-on-surface">{loading || error ? '—' : formatNumber(totalUsers)}</span>
              </div>
            </div>
            <div className="p-2 bg-surface-high rounded-lg text-primary">
              <Users className="w-5 h-5" />
            </div>
          </div>
          <div className="h-10 w-full bg-gradient-to-r from-primary/5 via-primary/20 to-primary/5 rounded-md mt-auto relative overflow-hidden">

          </div>
        </div>

        <div className="glass-panel rounded-xl p-6 flex flex-col justify-between">
          <div className="flex justify-between items-start mb-6">
            <div>
              <h3 className="font-label text-xs text-on-surface-variant uppercase tracking-wider">Tổng số video</h3>
              <div className="mt-2 flex items-baseline gap-3">
                <span className="font-headline text-4xl font-bold text-on-surface">{loading || error ? '—' : formatNumber(totalVideos)}</span>
              </div>
            </div>
            <div className="p-2 bg-surface-high rounded-lg text-secondary">
              <Video className="w-5 h-5" />
            </div>
          </div>
          <div className="h-10 w-full bg-gradient-to-r from-secondary/5 via-secondary/20 to-secondary/5 rounded-md mt-auto relative overflow-hidden">

          </div>
        </div>

        <div className="glass-panel rounded-xl p-6 flex flex-col justify-between">
          <div className="flex justify-between items-start mb-6">
            <div>
              <h3 className="font-label text-xs text-on-surface-variant uppercase tracking-wider">Tổng báo cáo</h3>
              <div className="mt-2 flex items-baseline gap-3">
                <span className="font-headline text-4xl font-bold text-on-surface">{loading || error ? '—' : formatNumber(totalReports)}</span>
              </div>
            </div>
            <div className="p-2 bg-surface rounded-lg text-tertiary">
              <Eye className="w-5 h-5" />
            </div>
          </div>
          <div className="h-10 w-full bg-gradient-to-r from-tertiary/5 via-tertiary/20 to-tertiary/5 rounded-md mt-auto relative overflow-hidden">

          </div>
        </div>

        <div className="bg-surface-high border border-outline-variant/30 rounded-xl p-6 flex flex-col justify-between relative overflow-hidden">
          <div className="absolute top-0 right-0 w-24 h-24 bg-error/10 rounded-bl-full blur-2xl"></div>
          <div className="flex justify-between items-start mb-6 relative z-10">
            <div>
              <h3 className="font-label text-xs text-on-surface-variant uppercase tracking-wider">Chờ xử lý</h3>
              <div className="mt-2 flex items-baseline gap-3">
                <span className="font-headline text-4xl font-bold text-error">{loading || error ? '—' : pendingReports}</span>
              </div>
            </div>
            <div className="p-2 bg-error-container/30 rounded-lg text-error">
              <CircleSlash className="w-5 h-5" />
            </div>
          </div>
          <div className="flex items-center gap-2 mt-auto relative z-10">
            {pendingReports > 0 && <span className="w-2 h-2 rounded-full bg-error animate-pulse"></span>}
            <span className="font-label text-sm text-on-surface-variant">
              {loading ? 'Đang tải...' : error ? 'Chưa có số liệu' : pendingReports > 0 ? 'Cần xem xét ngay' : 'Không có báo cáo mới'}
            </span>
          </div>
        </div>
      </div>

      {/* Main Chart & Reports Area */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Chart Section */}
        <div className="lg:col-span-8 flex flex-col gap-6">
          <div className="bg-surface-low border border-outline-variant/20 rounded-xl p-6">
            {/* Chart Header with Tabs */}
            <div className="flex flex-col sm:flex-row sm:justify-between sm:items-center gap-4 mb-8">
              <div>
                <h2 className="font-headline text-2xl font-semibold text-on-surface">Xu hướng 7 ngày</h2>
                <p className="font-label text-xs text-on-surface-variant mt-1">Dữ liệu phân tích thực tế đồng bộ từ cơ sở dữ liệu.</p>
              </div>
              <div className="flex bg-surface-high/60 p-1 rounded-lg self-start">
                <button
                  onClick={() => setChartTab('traffic')}
                  className={clsx(
                    "px-4 py-1.5 rounded-md text-xs font-semibold font-label transition-all duration-200",
                    chartTab === 'traffic'
                      ? "bg-surface text-primary shadow-sm"
                      : "text-on-surface-variant hover:text-on-surface"
                  )}
                >
                  Hoạt động hệ thống
                </button>
                <button
                  onClick={() => setChartTab('reports')}
                  className={clsx(
                    "px-4 py-1.5 rounded-md text-xs font-semibold font-label transition-all duration-200",
                    chartTab === 'reports'
                      ? "bg-surface text-error shadow-sm"
                      : "text-on-surface-variant hover:text-on-surface"
                  )}
                >
                  Thống kê Báo cáo
                </button>
              </div>
            </div>

            {/* Recharts Wrapper */}
            <div ref={chartHost} className="h-[300px] min-h-[300px] min-w-[280px] w-full">
              {loading || chartWidth < 280 ? null : chartTab === 'traffic' ? (
                <ResponsiveContainer width={chartWidth} height={300}>
                  <AreaChart data={trafficChartData} margin={{ top: 10, right: 10, left: -20, bottom: 0 }}>
                    <defs>
                      <linearGradient id="colorVisits" x1="0" y1="0" x2="0" y2="1">
                        <stop offset="5%" stopColor="var(--color-primary)" stopOpacity={0.25}/>
                        <stop offset="95%" stopColor="var(--color-primary)" stopOpacity={0}/>
                      </linearGradient>
                      <linearGradient id="colorUploads" x1="0" y1="0" x2="0" y2="1">
                        <stop offset="5%" stopColor="var(--color-secondary)" stopOpacity={0.15}/>
                        <stop offset="95%" stopColor="var(--color-secondary)" stopOpacity={0}/>
                      </linearGradient>
                    </defs>
                    <XAxis dataKey="name" axisLine={false} tickLine={false} tick={{ fill: 'var(--color-on-surface-variant)', fontSize: 11, fontFamily: 'Geist' }} dy={10} />
                    <YAxis axisLine={false} tickLine={false} tick={{ fill: 'var(--color-on-surface-variant)', fontSize: 11, fontFamily: 'Geist' }} />
                    <CartesianGrid strokeDasharray="3 3" vertical={false} stroke="var(--color-outline-variant)" strokeOpacity={0.25} />
                    <Tooltip content={<CustomTooltip />} />
                    <Area type="monotone" name="visits" dataKey="visits" stroke="var(--color-primary)" strokeWidth={3} fillOpacity={1} fill="url(#colorVisits)" />
                    <Area type="monotone" name="uploads" dataKey="uploads" stroke="var(--color-secondary)" strokeWidth={2} strokeDasharray="4 4" fillOpacity={1} fill="url(#colorUploads)" />
                  </AreaChart>
                </ResponsiveContainer>
              ) : (
                <ResponsiveContainer width={chartWidth} height={300}>
                  <AreaChart data={reportsChartData} margin={{ top: 10, right: 10, left: -20, bottom: 0 }}>
                    <defs>
                      <linearGradient id="colorNewReports" x1="0" y1="0" x2="0" y2="1">
                        <stop offset="5%" stopColor="var(--color-error)" stopOpacity={0.25}/>
                        <stop offset="95%" stopColor="var(--color-error)" stopOpacity={0}/>
                      </linearGradient>
                      <linearGradient id="colorResolvedReports" x1="0" y1="0" x2="0" y2="1">
                        <stop offset="5%" stopColor="var(--color-secondary)" stopOpacity={0.15}/>
                        <stop offset="95%" stopColor="var(--color-secondary)" stopOpacity={0}/>
                      </linearGradient>
                    </defs>
                    <XAxis dataKey="name" axisLine={false} tickLine={false} tick={{ fill: 'var(--color-on-surface-variant)', fontSize: 11, fontFamily: 'Geist' }} dy={10} />
                    <YAxis axisLine={false} tickLine={false} tick={{ fill: 'var(--color-on-surface-variant)', fontSize: 11, fontFamily: 'Geist' }} />
                    <CartesianGrid strokeDasharray="3 3" vertical={false} stroke="var(--color-outline-variant)" strokeOpacity={0.25} />
                    <Tooltip content={<CustomTooltip />} />
                    <Area type="monotone" name="newReports" dataKey="newReports" stroke="var(--color-error)" strokeWidth={3} fillOpacity={1} fill="url(#colorNewReports)" />
                  </AreaChart>
                </ResponsiveContainer>
              )}
            </div>

            {/* Chart Legend / Highlights Footer */}
            <div className="flex flex-wrap gap-x-6 gap-y-2 border-t border-outline-variant/10 mt-6 pt-4 text-xs font-label">
              {chartTab === 'traffic' ? (
                <>
                  <div className="flex items-center gap-2">
                    <span className="w-2.5 h-2.5 rounded-full bg-primary"></span>
                    <span className="text-on-surface-variant">Lượt truy cập (Ước tính)</span>
                  </div>
                  <div className="flex items-center gap-2">
                    <span className="w-2.5 h-2.5 rounded-full border border-dashed border-secondary"></span>
                    <span className="text-on-surface-variant">Video tải lên (Thực tế)</span>
                  </div>
                </>
              ) : (
                <>
                  <div className="flex items-center gap-2">
                    <span className="w-2.5 h-2.5 rounded-full bg-error"></span>
                    <span className="text-on-surface-variant">Báo cáo mới nhận</span>
                  </div>
                  <div className="flex items-center gap-2">
                    <span className="w-2.5 h-2.5 rounded-full border border-dashed border-secondary"></span>
                    <span className="text-on-surface-variant">Báo cáo đã xử lý</span>
                  </div>
                </>
              )}
            </div>
          </div>

          {/* Violation Reason Breakdown */}
          <div className="bg-surface-low border border-outline-variant/20 rounded-xl p-6">
            <h3 className="font-headline text-lg font-semibold text-on-surface mb-1">Lý do trong các báo cáo gần nhất</h3>
            <p className="font-label text-xs text-on-surface-variant mb-6">{loading ? 'Đang tải phân loại.' : error ? 'Chưa có số liệu phân loại đã xác thực.' : `Phân loại ${recentReports.length} báo cáo gần nhất; không đại diện cho toàn bộ ${totalReports} báo cáo.`}</p>
            {reasonStats.length === 0 ? (
              <p className="font-label text-sm text-on-surface-variant py-4 text-center">{loading ? 'Đang tải thống kê.' : error ? 'Không tải được thống kê.' : 'Chưa có báo cáo gần nhất đủ dữ liệu để phân loại.'}</p>
            ) : (
              <div className="space-y-4">
                {reasonStats.map(stat => {
                  const total = reasonStats.reduce((sum, row) => sum + row.count, 0) || 1;
                  const percentage = Math.round((stat.count / total) * 100);
                  return (
                    <div key={stat.name} className="space-y-1.5 group select-none">
                      <div className="flex justify-between items-center text-sm font-label">
                        <span className="text-on-surface font-medium group-hover:text-primary transition-colors">{stat.name}</span>
                        <span className="text-on-surface-variant font-mono font-semibold">{stat.count} lượt ({percentage}%)</span>
                      </div>
                      <div className="w-full bg-surface-high rounded-full h-2 relative overflow-hidden">
                        <div
                          className="h-2 rounded-full transition-all duration-700 ease-out"
                          style={{
                            width: `${percentage}%`,
                            backgroundColor: stat.color
                          }}
                        ></div>
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </div>
        </div>

        {/* Reports Section */}
        <div className="lg:col-span-4 bg-surface-low border border-outline-variant/20 rounded-xl flex flex-col overflow-hidden">
          <div className="p-6 border-b border-outline-variant/10 flex justify-between items-center bg-surface-high/50">
            <h2 className="font-headline text-xl text-on-surface flex items-center gap-2">
              <AlertTriangle className="w-5 h-5 text-error" />
              Báo cáo vi phạm
            </h2>
            <span className="bg-error/20 text-error font-label text-xs px-3 py-1 rounded-full font-bold">
              {loading || error ? '—' : pendingReports} Mới
            </span>
          </div>
          <div className="flex-1 overflow-y-auto">
            {loading ? (
              <div className="p-6 text-center text-on-surface-variant">
                <RefreshCw className="w-5 h-5 animate-spin mx-auto mb-2" />
                Đang tải...
              </div>
            ) : recentReports.length === 0 ? (
              <div className="p-6 text-center text-on-surface-variant">
                {error ? 'Không tải được báo cáo.' : 'Không có báo cáo nào.'}
              </div>
            ) : (
              recentReports.map((report) => (
                <div key={report.id} className="p-5 border-b border-outline-variant/10 hover:bg-surface transition-colors cursor-pointer group">
                  <div className="flex justify-between items-start mb-2">
                    <span className={`font-label text-xs border px-2 py-0.5 rounded uppercase tracking-wider ${getReportColor(report.reason)}`}>
                      {report.reason}
                    </span>
                    <span className="font-label text-xs text-on-surface-variant">{formatTimeAgo(report.createdAt)}</span>
                  </div>
                  <p className="font-body text-base text-on-surface group-hover:text-primary transition-colors">
                    {report.targetType === 'video' ? 'Video' : report.targetType === 'user' ? 'User' : 'Comment'}: {report.targetId}
                  </p>
                  <p className="font-label text-xs text-on-surface-variant mt-1 line-clamp-2">{report.details}</p>
                  <div className="flex items-center gap-2 mt-2">
                    <span className={`status-badge cursor-default ${
                      report.status === 'pending' ? 'badge-pending' :
                      report.status === 'resolved' ? 'badge-resolved' :
                      'badge-dismissed'
                    }`}>
                      {report.status === 'pending' ? 'Chờ xử lý' : report.status === 'resolved' ? 'Đã xử lý' : 'Đã bỏ qua'}
                    </span>
                  </div>
                </div>
              ))
            )}
          </div>
          <div className="p-4 text-center border-t border-outline-variant/10">
            <button
              onClick={() => onNavigate('reports')}
              className="font-label text-sm text-primary hover:underline font-bold"
            >
              Xem tất cả báo cáo
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
