/** Text that can go inside a PostgREST filter: no wildcards, separators or quotes. */
export function cleanSearchText(value: string) {
  return value.replace(/[%_,()'"\\]/g, " ").replace(/\s+/g, " ").trim().slice(0, 120);
}
