/** The storage layer returns limit + 1 rows: the extra one only says "there is more". `next` is the id to continue from. */
export function paginate<T extends { id: number }>(rows: T[], limit: number): { rows: T[]; next: number | null } {
  if (rows.length > limit) {
    const page = rows.slice(0, limit)
    return { rows: page, next: page[page.length - 1].id }
  }
  return { rows, next: null }
}
