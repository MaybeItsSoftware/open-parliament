import { test } from "node:test";
import assert from "node:assert/strict";
import { groupInterests, sum } from "../interests.js";
import { excerpt, groupByDebate } from "../speeches.js";

const F = (o) => Object.entries(o).map(([name, value]) => (Array.isArray(value) ? { name, value: null, values: value } : { name, value }));
const item = (id, number, fields, extra = {}) => ({
  id, summary: `Summary ${id}`, parentInterestId: null, registrationDate: "2026-01-01",
  category: { number, name: `Category ${number}` }, fields: F(fields), ...extra,
});

test("payments go under the job that names the payer, and only one-off money is added up", () => {
  const [c, ...others] = groupInterests([
    item(2, "1.1", { Value: "100.10", ReceivedDate: "2026-02-01", PaymentReceived: true, HoursWorked: "2" }, { parentInterestId: 1 }),
    item(3, "1.1", { Value: "200.20", ReceivedDate: "2026-03-01", PaymentReceived: true }, { parentInterestId: 1 }),
    item(4, "1.1", { Value: "999", ReceivedDate: "2027-03-01", PaymentReceived: false }, { parentInterestId: 1 }),
    item(5, "1.2", { Value: "4000", RegularityOfPayment: "Monthly", StartDate: "2026-01-01" }, { parentInterestId: 1 }),
    item(1, "1", { PayerName: "A Newspaper" }),
  ]);
  assert.equal(others.length, 0);
  assert.equal(c.entries.length, 1);
  assert.deepEqual(c.entries[0].payments.map((p) => p.id), [4, 3, 2, 5]);
  assert.deepEqual(c.total, { amount: 300.3, count: 2 }, "leaves out expected and regular pay");
  assert.equal(c.entries[0].payments.at(-1).per, "a month");
});

test("a payment whose job is missing is still shown", () => {
  const [c] = groupInterests([item(2, "1.1", { Value: "5" }, { parentInterestId: 77 })]);
  assert.equal(c.entries[0].title, "Summary 2");
});

test("visits add up every donor, or give no figure if one is missing", () => {
  const donor = (Name, Value) => F({ Name, Value });
  const visit = (id, donors) => item(id, "4", { VisitLocations: [F({ Country: "Qatar", Destination: "Doha" })], Donors: donors, StartDate: "2026-05-01", EndDate: "2026-05-03" });
  const [c] = groupInterests([visit(1, [donor("A", "10"), donor("B", "5.5")]), visit(2, [donor("A", "10"), donor("B", null)])]);
  const by = Object.fromEntries(c.entries.map((e) => [e.id, e]));
  assert.equal(by[1].value, 15.5);
  assert.equal(by[1].title, "Doha, Qatar");
  assert.equal(by[2].value, null);
  assert.deepEqual(c.total, { amount: 15.5, count: 1 });
});

test("addresses never reach the page", () => {
  const out = JSON.stringify(groupInterests([
    item(1, "2", { DonorName: "Someone", DonorPublicAddress: "1 Secret Street", Value: "10" }),
    item(2, "4", { Donors: [F({ Name: "X", Value: "1", PublicAddress: "2 Secret Street" })] }),
  ]));
  assert.ok(!out.includes("Secret Street"));
});

test("keeps the register's order, with 10 after 9, and no totals for shares or property", () => {
  const cats = groupInterests([item(1, "10", {}), item(2, "9", {}), item(3, "7", { Value: "5" }), item(4, "3", { Value: "5" })]);
  assert.deepEqual(cats.map((c) => c.number), ["3", "7", "9", "10"]);
  assert.equal(cats[1].total, null);
});

test("carries Parliament's own note on a rectified entry", () => {
  const [c] = groupInterests([item(1, "8", {}, { rectified: true, rectifiedDetails: "This is a late\n entry" })]);
  assert.equal(c.entries[0].rectified, "This is a late entry");
});

test("adds pounds without floating point dust", () => assert.equal(sum([0.1, 0.2]), 0.3));

test("speeches group by debate, in the order they were spoken, without repeats", () => {
  const s = (debate, order, id) => ({ DebateSectionExtId: debate, DebateSection: ` ${debate} `, OrderInDebateSection: order, ContributionExtId: id, SittingDate: "2026-11-11", Section: "Commons Chamber" });
  const g = groupByDebate([s("B", 9, "b9"), s("B", 2, "b2"), s("A", 1, "a1"), s("B", 2, "b2")]);
  assert.deepEqual(g.map((x) => x.title), ["B", "A"]);
  assert.deepEqual(g[0].speeches.map((x) => x.ContributionExtId), ["b2", "b9"]);
});

test("a search excerpt shows the matching words even late in a long speech", () => {
  const long = `${"filler words here ".repeat(80)}then Housing was mentioned ${"and more ".repeat(80)}`;
  const [before, match, after] = excerpt(long, "housing");
  assert.equal(match, "Housing");
  assert.ok(before.startsWith("…") && after.endsWith("…"));
  assert.ok((before + match + after).length < 480);
  assert.deepEqual(excerpt("short speech", "nothing"), ["short speech", "", ""]);
  assert.deepEqual(excerpt("on housing", "housing"), ["on ", "housing", ""]);
});
