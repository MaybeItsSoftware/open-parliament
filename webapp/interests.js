// Shapes Register of Interests entries for display. Pure functions, no network.
//
// Totals are only given where adding up is honest: one-off payments, donations,
// gifts and visits each carry a single declared GBP value. Regular pay is quoted
// per month, quarter or year, so it is shown as declared and never added up.
// Addresses are on the official register but are left out here.

const field = (list, name) => {
  const f = (list ?? []).find((x) => x.name === name);
  return f ? f.value ?? f.values ?? null : null;
};
const money = (v) => (v === null || v === "" || Number.isNaN(Number(v)) ? null : Number(v));
const text = (v) => (typeof v === "string" && v.trim() ? v.trim() : null);

const PER = { Weekly: "a week", Monthly: "a month", Quarterly: "a quarter", Yearly: "a year" };

function payment(i) {
  const f = (n) => field(i.fields, n);
  const regular = text(f("RegularityOfPayment"));
  const payer = f("IsUltimatePayerDifferent") === true ? text(f("UltimatePayerName")) : null;
  return {
    id: i.id,
    value: money(f("Value")),
    per: regular ? PER[regular] ?? regular.toLowerCase() : null,
    date: f("ReceivedDate") ?? f("StartDate"),
    expected: f("PaymentReceived") === false,
    hours: money(f("HoursWorked")),
    hoursPer: text(f("PeriodForHoursWorked"))?.toLowerCase() ?? null,
    donated: f("IsPaymentDonated") === true,
    inKind: f("PaymentType") === "In kind",
    note: text(f("PaymentDescription")),
    payer: payer && payer.toLowerCase() !== "confidential" ? payer : null,
  };
}

function entry(i, children) {
  const f = (n) => field(i.fields, n);
  const base = {
    id: i.id,
    title: i.summary,
    registered: i.registrationDate,
    ended: f("EndDate"),
    note: null,
    value: null,
    payments: [],
    // Parliament's own wording when an entry was late or corrected.
    rectified: i.rectified ? text(i.rectifiedDetails)?.replace(/\s+/g, " ") ?? "This entry was rectified." : null,
  };
  switch (i.category.number) {
    case "1":
      return { ...base, note: text(f("PayerNatureOfBusiness")), payments: children.map(payment).sort((a, b) => String(b.date).localeCompare(String(a.date))) };
    case "2":
    case "3":
      return { ...base, title: text(f("DonorName")) ?? i.summary, value: money(f("Value")), inKind: f("PaymentType") === "In kind", note: text(f("PaymentDescription")), date: f("ReceivedDate"), ended: null };
    case "4": {
      const donors = (f("Donors") ?? []).map((d) => ({ name: text(field(d, "Name")) ?? "Donor not named", value: money(field(d, "Value")), note: text(field(d, "PaymentDescription")) }));
      const places = (f("VisitLocations") ?? []).map((v) => [text(field(v, "Destination")), text(field(v, "Country"))].filter(Boolean).join(", "));
      const known = donors.length > 0 && donors.every((d) => d.value !== null);
      return { ...base, title: places.join("; ") || i.summary, note: text(f("Purpose")), date: f("StartDate"), until: f("EndDate"), ended: null, donors, value: known ? donors.reduce((n, d) => n + d.value, 0) : null };
    }
    default:
      return base;
  }
}

/** Adds pounds in whole pence, so 0.1 + 0.2 is 0.3. */
export const sum = (values) => values.reduce((n, v) => n + Math.round(v * 100), 0) / 100;

/**
 * All of a member's register entries → categories in the register's own order.
 * Payments (1.1, 1.2) are published as separate entries that don't name the
 * payer; they are put back under the job they belong to.
 */
export function groupInterests(items) {
  const ids = new Set(items.map((i) => i.id));
  const kids = new Map();
  for (const i of items) if (i.parentInterestId) kids.set(i.parentInterestId, [...(kids.get(i.parentInterestId) ?? []), i]);
  const cats = new Map();
  for (const i of items) {
    if (i.parentInterestId && ids.has(i.parentInterestId)) continue;
    const c = cats.get(i.category.number) ?? { number: i.category.number, name: i.category.name, entries: [] };
    cats.set(i.category.number, c);
    c.entries.push(entry(i, kids.get(i.id) ?? []));
  }
  const out = [...cats.values()].sort((a, b) => parseFloat(a.number) - parseFloat(b.number));
  for (const c of out) {
    c.entries.sort((a, b) => String(b.registered ?? "").localeCompare(String(a.registered ?? "")));
    const values =
      c.number === "1"
        ? c.entries.flatMap((e) => e.payments.filter((p) => !p.per && !p.expected && p.value !== null).map((p) => p.value))
        : c.entries.map((e) => e.value).filter((v) => v !== null);
    c.total = values.length && ["1", "2", "3", "4"].includes(c.number) ? { amount: sum(values), count: values.length } : null;
  }
  return out;
}
