// Pure helper for the Speeches tab.

/** Hansard contributions (newest first) → one group per debate, in spoken order within it. */
export function groupByDebate(results) {
  const groups = new Map();
  for (const s of results) {
    const g = groups.get(s.DebateSectionExtId) ?? {
      title: (s.DebateSection ?? "").trim() || "Untitled debate",
      date: s.SittingDate,
      section: s.Section,
      speeches: [],
    };
    groups.set(s.DebateSectionExtId, g);
    if (!g.speeches.some((x) => x.ContributionExtId === s.ContributionExtId)) g.speeches.push(s);
  }
  for (const g of groups.values()) g.speeches.sort((a, b) => a.OrderInDebateSection - b.OrderInDebateSection);
  return [...groups.values()];
}

/**
 * A short piece of a speech: its opening, or the part around the first use of
 * the search term. Returns [before, match, after]; match is "" without a hit.
 */
export function excerpt(text, term = "", size = 420) {
  const at = term ? text.toLowerCase().indexOf(term.toLowerCase()) : -1;
  if (at < 0) return [text.length > size ? `${text.slice(0, wordEnd(text, size))}…` : text, "", ""];
  const fits = text.length <= size;
  const from = fits || at < size * 0.6 ? 0 : text.indexOf(" ", at - Math.round(size / 3)) + 1;
  const to = fits ? text.length : Math.max(at + term.length, wordEnd(text, from + size));
  return [
    (from ? "…" : "") + text.slice(from, at),
    text.slice(at, at + term.length),
    text.slice(at + term.length, to) + (to < text.length ? "…" : ""),
  ];
}

function wordEnd(text, i) {
  if (i >= text.length) return text.length;
  const space = text.lastIndexOf(" ", i);
  return space > 0 ? space : i;
}
