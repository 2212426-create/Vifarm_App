/** An empty candidate list is meaningful only after analysis completes. */
export function isModerationAnalysisReady(status?: string, mediaState?: string, error?: unknown): boolean {
  return status === 'completed' && mediaState === 'validated' && !error;
}
