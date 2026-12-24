// The Speeches tab: contributions grouped by debate, with a keyword filter.
import { count, esc, failed, fmtDate, getJson, gloss, HANSARD, qs, stripTags } from "./lib.js";
import { excerpt, groupByDebate } from "./speeches.js";

const TAKE = 50;

const hansardUrl = (s) =>
  `https://hansard.parliament.uk/${encodeURIComponent(s.House)}/${s.SittingDate.slice(0, 10)}/debates/${encodeURIComponent(s.DebateSectionExtId)}/x#contribution-${encodeURIComponent(s.ContributionExtId)}`;
const words = (s) => stripTags(s.ContributionTextFull ?? s.ContributionText ?? "").trim();

function speech(s, q) {
  const t = words(s);
  const [before, match, after] = excerpt(t, q);
  if (before + match + after === t && !match) return `<p class="speech">${gloss(t)}</p>`;
  const short = `${esc(before)}${match ? `<mark>${esc(match)}</mark>` : ""}${esc(after)}`;
  if (before + match + after === t) return `<p class="speech">${short}</p>`;
  return `<details class="more"><summary><span class="speech">${short} <span class="link">Read all</span></span></summary><p class="speech">${gloss(t)}</p></details>`;
}

function debate(g, q) {
  const [first, ...rest] = g.speeches;
  return `<article class="debate">
    <h3>${gloss(g.title)}</h3>
    <p class="muted small">${fmtDate(g.date)}, ${esc(g.section)}. <a href="${esc(hansardUrl(first))}" target="_blank" rel="noopener">Read in Hansard</a></p>
    ${speech(first, q)}
    ${rest.length ? `<details><summary>${count(rest.length, "more contribution")} in this debate</summary>${rest.map((s) => speech(s, q)).join("")}</details>` : ""}
  </article>`;
}

export async function renderSpeechesTab(box, id, house, params) {
  const q = params.get("q") ?? "";
  box.innerHTML = `<form class="row" role="search">
      <label class="sr" for="spq">Search their speeches</label>
      <input id="spq" type="search" value="${esc(q)}" placeholder="Search their speeches">
      <button>Search</button>
    </form><div aria-live="polite"><p class="muted">Loading…</p></div>`;
  const out = box.lastElementChild;
  box.querySelector("form").onsubmit = (e) => {
    e.preventDefault();
    const next = box.querySelector("input").value.trim();
    location.hash = `#/mp/${id}/speeches${next ? `?${qs({ q: next })}` : ""}`;
  };

  const all = [];
  async function more() {
    const r = await getJson(
      `${HANSARD}/search/contributions/Spoken.json?${qs({
        "queryParameters.memberId": id,
        "queryParameters.house": house,
        "queryParameters.searchTerm": q,
        "queryParameters.orderBy": "SittingDateDesc",
        "queryParameters.skip": all.length,
        "queryParameters.take": TAKE,
      })}`,
    );
    all.push(...r.Results);
    if (!all.length) {
      out.innerHTML = `<p class="muted">${q ? `Nothing said in the chamber or Westminster Hall matches "${esc(q)}".` : "No speeches yet."}</p>`;
      return;
    }
    const left = r.TotalResultCount - all.length;
    out.innerHTML = `<p class="muted small">${count(r.TotalResultCount, "contribution")}${q ? ` matching "${esc(q)}"` : ""}, newest first.</p>
      ${groupByDebate(all).map((g) => debate(g, q)).join("")}
      ${left > 0 && r.Results.length ? `<button type="button" class="quiet" data-more>Show more</button>` : ""}`;
    out.querySelector("[data-more]")?.addEventListener("click", async (e) => {
      const b = e.currentTarget;
      b.disabled = true;
      b.textContent = "Loading…";
      try {
        await more();
      } catch {
        b.disabled = false;
        b.textContent = "Couldn't load more. Try again";
      }
    });
  }
  try {
    await more();
  } catch {
    out.innerHTML = failed("speeches");
  }
}
