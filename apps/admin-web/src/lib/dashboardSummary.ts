/** Analytics supplies a bounded recent sample, not the full reason distribution. */
export function recentReportReasons(reports: ReadonlyArray<{ id: string; reason?: unknown }>) {
  const unique = new Map(reports.map(report => [report.id, report]));
  const counts = new Map<string, number>();
  for (const report of unique.values()) {
    const reason = typeof report.reason === 'string' && report.reason.trim()
      ? report.reason.trim() : 'Chưa phân loại';
    counts.set(reason, (counts.get(reason) ?? 0) + 1);
  }
  return [...counts].sort(([a], [b]) => a.localeCompare(b, 'vi')).map(([name, count]) => ({
    name, count, color: 'var(--color-primary)',
  }));
}
