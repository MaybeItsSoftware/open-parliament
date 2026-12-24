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
