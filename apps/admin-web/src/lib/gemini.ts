import { applicationApi } from './applicationApi';
export interface AIModerationResult {
  isViolation: boolean;
  confidence: number;
  category: string;
  reason: string;
  details: string;
}
// Text-only safety assistance; fingerprint/copyright decisions stay separate.
export async function moderateVideoContent(description: string, username: string): Promise<AIModerationResult> {
  return applicationApi<AIModerationResult>('/v1/ai/video-analysis', { mode: 'moderation_text', description });
}
export async function batchModerateVideos(videos: Array<{videoId: string; description: string; username: string}>): Promise<Map<string, AIModerationResult>> {
  const results = new Map<string, AIModerationResult>();
  for (const video of videos) results.set(video.videoId, await moderateVideoContent(video.description, video.username));
  return results;
}
