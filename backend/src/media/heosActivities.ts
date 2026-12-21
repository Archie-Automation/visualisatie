/** Activity ids observed on a HEOS/Denon player. */

export function heosActiveActivityIds(opts: {
  currentUri?: string;
  quick?: number | null;
}): string[] {
  const ids: string[] = [];
  if (opts.quick != null && opts.quick >= 1 && opts.quick <= 6) {
    ids.push(`quick:${opts.quick}`);
  }
  const uri = opts.currentUri?.trim() ?? "";
  if (uri.startsWith("inputs/")) ids.push(`input:${uri}`);
  return ids;
}

/**
 * Activities that just became active.
 * `prev === undefined` is the first sample: seed only, fire nothing.
 */
export function newlyActiveActivities(
  prev: ReadonlySet<string> | undefined,
  next: Iterable<string>
): string[] {
  if (!prev) return [];
  const out: string[] = [];
  for (const id of next) {
    if (!prev.has(id)) out.push(id);
  }
  return out;
}
