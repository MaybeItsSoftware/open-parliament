// The Interests tab: the MP's whole Register of Interests entry, with each
// payment shown under the job it came from.
import { count, esc, fmtDate, fmtMoney, getAll, getJson, INTERESTS, qs } from "./lib.js";
import { groupInterests, sum } from "./interests.js";

const PAGE = 20; // The API's maximum.

const TOTAL_LABEL = {
  1: (t) => `${fmtMoney(t.amount)} declared in ${count(t.count, "one-off payment")}`,
  2: (t) => `${fmtMoney(t.amount)} across ${count(t.count, "entry", "entries")}`,
  3: (t) => `${fmtMoney(t.amount)} across ${count(t.count, "entry", "entries")}`,
  4: (t) => `${fmtMoney(t.amount)} paid for by others across ${count(t.count, "visit")}`,
};

const hours = (p) => (p.hours ? `${p.hours.toLocaleString("en-GB")} hours${p.hoursPer ? ` ${p.hoursPer}` : ""}` : "");

function paymentRow(p) {
  const bits = [
    p.expected ? `Due ${fmtDate(p.date)}, not declared as received` : p.per ? `From ${fmtDate(p.date)}` : fmtDate(p.date),
    hours(p),
    p.inKind ? "in kind" : "",
    p.donated ? "donated on" : "",
    p.payer ? `paid by ${p.payer}` : "",
  ].filter(Boolean);
  return `<li><span class="amount">${p.value === null ? "" : fmtMoney(p.value)}${p.per ? ` ${esc(p.per)}` : ""}</span>
    <span>${esc(bits.join(", "))}${p.note ? `<br><span class="muted">${esc(p.note)}</span>` : ""}</span></li>`;
}

function entryRow(e) {
  const paid = e.payments.filter((p) => !p.per && !p.expected && p.value !== null);
  const right =
    e.value !== null
      ? fmtMoney(e.value)
      : paid.length
        ? fmtMoney(sum(paid.map((p) => p.value)))
        : e.payments.length === 1 && e.payments[0].per && e.payments[0].value !== null
          ? `${fmtMoney(e.payments[0].value)} ${e.payments[0].per}`
          : "";
  const dates = [
    e.until ? `${fmtDate(e.date)} to ${fmtDate(e.until)}` : e.date ? `Received ${fmtDate(e.date)}` : "",
    e.registered ? `Registered ${fmtDate(e.registered)}` : "",
    e.ended ? `Ended ${fmtDate(e.ended)}` : "",
  ].filter(Boolean);
  return `<li class="entry">
    <div class="entry-head"><p class="what">${esc(e.title)}</p>${right ? `<span class="amount">${esc(right)}</span>` : ""}</div>
    ${e.note ? `<p>${esc(e.note)}</p>` : ""}
    ${e.donors?.length ? `<p>Paid for by ${e.donors.map((d) => `${esc(d.name)}${d.value !== null && e.donors.length > 1 ? ` (${fmtMoney(d.value)})` : ""}`).join(", ")}</p>` : ""}
    <p class="muted small">${esc(dates.join(". "))}${e.inKind ? ". Given in kind" : ""}</p>
    ${e.payments.length ? `<details><summary>${count(e.payments.length, "payment")}</summary><ul class="payments">${e.payments.map(paymentRow).join("")}</ul></details>` : ""}
    ${e.rectified ? `<p class="small">Parliament's note: ${esc(e.rectified)}</p>` : ""}
  </li>`;
}

export async function renderInterests(id) {
  const url = (skip) => `${INTERESTS}/Interests?${qs({ MemberId: id, Take: PAGE, Skip: skip })}`;
  const first = await getJson(url(0));
  const official = `<a href="https://members.parliament.uk/member/${encodeURIComponent(id)}/registeredinterests" target="_blank" rel="noopener">See the official register</a>`;
  if (!first.items?.length) return `<p class="muted">Nothing is declared on the Register of Interests. ${official}</p>`;
  const rest = await getAll(Array.from({ length: Math.ceil(first.totalResults / PAGE) - 1 }, (_, i) => url((i + 1) * PAGE)));
  const items = [...new Map([first, ...rest].flatMap((r) => r.items).map((i) => [i.id, i])).values()];
  if (items.length < first.totalResults) throw new Error("incomplete register");
  return `<p>Declared interests are lawful disclosures under Parliament's rules. Declaring one is not evidence of wrongdoing. ${official}</p>
    ${groupInterests(items)
      .map(
        (c) => `<section class="cat"><h2>${esc(c.name)}</h2>
        ${c.total && c.total.count > 1 ? `<p class="total">${esc(TOTAL_LABEL[c.number](c.total))}</p>` : ""}
        <ul class="plain">${c.entries.map(entryRow).join("")}</ul></section>`,
      )
      .join("")}
    <p class="muted small">Totals add up one-off amounts still on the register, which can go back further than a year. Payments not yet received and regular pay aren't added in.</p>`;
}
