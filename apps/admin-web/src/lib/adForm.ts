/** Local wall time for datetime-local, including seconds. Never store this text. */
export function adLocalDate(at: number): string {
  if (!Number.isSafeInteger(at) || at < 0 || at > 8640000000000000) return '';
  const date = new Date(at);
  const local = new Date(at - date.getTimezoneOffset() * 60000);
  return Number.isFinite(local.getTime()) ? local.toISOString().slice(0, 19) : '';
}

/** Preserve the exact stored timestamp when an existing field was not edited. */
export function adTimestamp(value: string, previous?: number): number {
  return previous !== undefined && value === adLocalDate(previous)
    ? previous
    : new Date(value).getTime();
}
