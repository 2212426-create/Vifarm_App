export type Campaign = {
  id: string; name: string; status: 'active' | 'paused'; startsAt: number; endsAt: number;
  weight: number; regions: string[]; hashtags: string[]; revision?: number;
};
export const emptyCampaign = (): Campaign => ({ id: '', name: '', status: 'paused', startsAt: Date.now(), endsAt: Date.now() + 86400000, weight: 1, regions: [], hashtags: [] });
export function campaignLocalDate(at: number): string {
  if (!Number.isFinite(at) || !Number.isFinite(new Date(at).getTime())) return '';
  const d = new Date(at);
  return new Date(at - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
}
export function campaignValidation(c: Campaign): string | null {
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(c.id)) return 'Mã chiến dịch không hợp lệ.';
  if (!c.name.trim() || c.name.length > 120) return 'Tên phải có từ 1 đến 120 ký tự.';
  if (![c.startsAt, c.endsAt].every(at => Number.isSafeInteger(at) && Math.abs(at) <= 8640000000000000) || c.endsAt <= c.startsAt) return 'Thời điểm kết thúc phải sau thời điểm bắt đầu.';
  if (!['active', 'paused'].includes(c.status) || !Number.isFinite(c.weight) || c.weight < 0 || c.weight > 100) return 'Trạng thái hoặc trọng số không hợp lệ.';
  if (c.regions.length > 20 || c.regions.some(v => !v.trim() || v.length > 120)) return 'Tối đa 20 vùng, mỗi vùng từ 1 đến 120 ký tự.';
  if (c.hashtags.length > 30 || c.hashtags.some(v => !v.trim() || v.length > 60)) return 'Tối đa 30 hashtag, mỗi hashtag từ 1 đến 60 ký tự.';
  return null;
}
