import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { buildRecord, byBill, byTopic, comparedWithParty, packDivision, partyOn, readMemberVote, readTitle, tally, unlisted, wasMember } from "../votes.js";
import { classify, OTHER, TOPICS } from "../topics.js";

const { divisions, upTo } = JSON.parse(await readFile(new URL("../data/divisions.json", import.meta.url)));
const topicOf = (t) => classify(t).topic.id;

test("the shipped division list is complete and in order", () => {
  assert.ok(divisions.length >= 689);
  assert.equal(new Set(divisions.map((d) => d.id)).size, divisions.length);
  assert.equal(divisions.at(-1).date.slice(0, 10), upTo);
  // Parliament's headline counts (from the tellers) and its lists of names (which
  // the party totals come from) often differ by a few. They should stay close.
  const gaps = divisions.map((d) => {
    const add = (i) => Object.values(d.parties).reduce((n, p) => n + p[i], 0);
    return Math.max(Math.abs(add(0) - d.aye), Math.abs(add(1) - d.noes));
  });
  assert.ok(gaps.filter((g) => g > 5).length / divisions.length < 0.05);
});

test("every division gets one topic, and few go unsorted", () => {
  const n = byTopic(divisions.map((d) => ({ ...d, ...classify(d.title) }))).reduce((sum, g) => sum + g.rows.length, 0);
  assert.equal(n, divisions.length);
  const unsorted = divisions.filter((d) => classify(d.title).topic === OTHER);
  assert.ok(unsorted.length / divisions.length < 0.05, unsorted.map((d) => d.title).join("\n"));
});

test("the longest phrase decides the topic", () => {
  assert.equal(topicOf("Universal Credit (Removal of Two Child Limit) Bill: Second Reading"), "welfare");
  assert.equal(topicOf("National Insurance Contributions (Employer Pensions Contributions) Bill: Third Reading"), "tax");
  assert.equal(topicOf("Opposition day: UK Farming and Inheritance Tax"), "farming");
  assert.equal(topicOf("Renters’ Rights Bill: Third Reading"), "housing");
  assert.equal(topicOf("Something nobody has thought of"), "other");
});

test("phrases match whole words only", () => {
  assert.equal(topicOf("Private Members' motion on captaxation"), "other");
  assert.equal(topicOf("Vatican Relations Bill"), "other");
});

test("topic ids and phrases are unique", () => {
  const phrases = TOPICS.flatMap((t) => t.phrases);
  assert.equal(new Set(phrases).size, phrases.length);
  assert.equal(new Set(TOPICS.map((t) => t.id)).size, TOPICS.length);
  for (const p of phrases) assert.equal(p, p.toLowerCase());
});

test("a reasoned amendment is not read as a Second Reading vote", () => {
  assert.equal(readTitle("Finance Bill: Reasoned Amendment to Second Reading").kind, "reasoned");
  assert.equal(readTitle("Highways (Financing) Bill: Second Reading: Reasoned Amendment").kind, "reasoned");
  assert.equal(readTitle("Finance Bill: Second Reading").kind, "second");
});

test("explains Lords amendments the right way round", () => {
  const meant = (t) => readTitle(t).ayeMeant;
  assert.match(meant("Crime and Policing Bill: motion to disagree with Lords Amendment 2"), /^reject the Lords' change to the bill$/);
  assert.match(meant("National Security (State Threats) Bill: motion to agree to Lords Amendment 1"), /^accept/);
  assert.match(meant("Employment Rights Bill: Government motion to insist on disagreement to Lords Amendment 1B but to propose Government amendments (a) and (b) in lieu of Lords Amendment 1B"), /^reject .* different wording$/);
  assert.match(meant("Planning and Infrastructure Bill: Government amendment (a) to Lords Amendment 2"), /^change the wording/);
});

test("says nothing when the title doesn't show which way the question was put", () => {
  assert.equal(readTitle("Terrorism Act 2000 (Proscribed Organisations) (Amendment) Order 2025").ayeMeant, null);
  assert.equal(readTitle("Enterprise Act 2002 (Amendment of Section 58 Considerations) Order 2025 (SI, 2025, No. 737)").ayeMeant, null);
  assert.equal(readTitle("Privilege").ayeMeant, null);
  assert.match(readTitle("Social Fund Winter Fuel Payment Regulations 2024 (SI, 2024, No. 869): motion to annul").ayeMeant, /^cancel/);
  assert.match(readTitle("Opposition Day: Energy: original words stand part").ayeMeant, /^keep the opposition/);
});

test("groups a bill's votes despite inconsistent titles", () => {
  const key = (t) => readTitle(t).billKey;
  assert.equal(key("Renters' Rights Bill: Third Reading"), key("Renters’ Rights Bill Report Stage: Amendment 3"));
  assert.equal(key("Football Governance Bills [Lords]: Second Reading"), key("Football Governance Bill [HL]: Third Reading"));
  assert.equal(key("Passenger Railway Services Bill (Public Ownership) Bill: Second Reading"), key("Passenger Railway Services (Public Ownership) Bill: motion to disagree with Lords Amendment 1"));
  assert.equal(key("Motion to Disagree with the Lords in their Amendment 49F (Data Use and Access Bill)"), key("Data (Use and Access) Bill: motion to insist"));
  assert.equal(key("Opposition Day: Hospitals"), null);
});

const memberships = [{ startDate: "2024-07-04T00:00:00", endDate: null }];
const labour = [{ name: "Labour", startDate: "2024-07-04T00:00:00", endDate: null }];
const all = (opts) => buildRecord({ divisions, votes: [], memberships, affiliations: labour, ...opts });

test("a new bill with a reused name is kept apart from the old one", () => {
  const { bills } = byBill(all().filter((r) => r.topic.id === "tax"));
  const finance = bills.filter((b) => b.name === "Finance Bill");
  assert.equal(finance.length, 2);
  for (const b of finance) assert.equal(b.main.filter((r) => r.kind === "second").length, 1);
});

test("only counts divisions held while they were an MP, including after a gap", () => {
  const gap = [
    { startDate: "2024-07-04T00:00:00", endDate: "2025-01-01T00:00:00" },
    { startDate: "2026-08-13T00:00:00", endDate: null },
  ];
  assert.ok(wasMember(gap, "2024-12-03T10:00:00"));
  assert.ok(!wasMember(gap, "2025-06-01T10:00:00"));
  const rows = all({ memberships: gap });
  assert.ok(rows.length > 0 && rows.length < divisions.length);
  assert.ok(rows.every((r) => r.date < "2025-01-02" || r.date >= "2026-08-13"));
});

test("uses the party they belonged to on the day", () => {
  const moved = [
    { name: "Labour (Co-op)", startDate: "2024-07-04T00:00:00", endDate: "2025-07-17T00:00:00" },
    { name: "Independent", startDate: "2025-07-17T00:00:00", endDate: "2026-07-30T00:00:00" },
    { name: "Labour", startDate: "2026-07-30T00:00:00", endDate: null },
  ];
  assert.equal(partyOn(moved, "2025-01-01T12:00:00"), "Labour");
  assert.equal(partyOn(moved, "2025-12-01T12:00:00"), "Independent");
  assert.equal(partyOn(moved, "2026-11-01T12:00:00"), "Labour");
  assert.equal(partyOn(moved, "2025-07-17T19:00:00"), null, "unknown on the day of the change");
});

test("compares with the rest of the party, leaving out the member's own vote", () => {
  assert.equal(comparedWithParty("Aye", "Labour", { Labour: [300, 5] }), "same");
  assert.equal(comparedWithParty("No", "Labour", { Labour: [300, 5] }), "different");
  assert.equal(comparedWithParty("Aye", "Alliance", { Alliance: [1, 0] }), null, "nobody else voted");
  assert.equal(comparedWithParty("Aye", "Green Party", { "Green Party": [2, 1] }), null, "the others split evenly");
  assert.equal(comparedWithParty("Aye", "Independent", { Independent: [9, 1] }), null);
  assert.equal(comparedWithParty("Teller for the Ayes", "Labour", { Labour: [300, 5] }), null);
  assert.equal(comparedWithParty(null, "Labour", { Labour: [300, 5] }), null);
  assert.equal(comparedWithParty("Aye", "Labour", {}), null, "party totals missing");
});

const apiVote = (over = {}, d = {}) => ({
  MemberId: 7, MemberVotedAye: true, MemberVotedNo: false, MemberWasTeller: false,
  PublishedDivision: { DivisionId: 999999, Number: 1, Date: "2026-12-24T12:00:00", Title: "Health Bill: Third Reading", AyeCount: 10, NoCount: 5, AyeTellers: [{ MemberId: 7 }], NoTellers: [], ...d },
  ...over,
});

test("a teller is recorded as a teller, not as voting", () => {
  assert.equal(readMemberVote(apiVote({ MemberWasTeller: true })).position, "Teller for the Ayes");
  assert.equal(readMemberVote(apiVote()).position, "Aye");
});

test("shows a vote newer than the shipped list, without inventing a comparison", () => {
  const rows = all({ votes: [readMemberVote(apiVote())] });
  assert.equal(rows[0].id, 999999);
  assert.equal(rows[0].position, "Aye");
  assert.equal(rows[0].compared, null);
});

test("tallies add up", () => {
  const votes = divisions.slice(0, 40).map((d, i) => ({ division: d, position: ["Aye", "No", "Teller for the Noes", "Aye"][i % 4] }));
  const t = tally(all({ votes }));
  assert.equal(t.aye + t.no + t.teller + t.none, t.total);
  assert.equal(t.none, divisions.length - 40);
  assert.ok(t.same + t.different <= t.aye + t.no);
});

test("packs an API division", () => {
  const d = packDivision({ DivisionId: 1, Number: 2, Date: "x", Title: " A  B ", AyeCount: 3, NoCount: 1, Ayes: [{ PartyName: "Labour", VoteCount: 3 }], Noes: [{ PartyName: "Labour", VoteCount: 1 }] });
  assert.deepEqual(d, { id: 1, no: 2, date: "x", title: "A B", aye: 3, noes: 1, parties: { Labour: [3, 1] } });
});

test("spots divisions where Parliament's list of names is well short", () => {
  assert.equal(unlisted({ aye: 100, noes: 50, parties: { Labour: [70, 48] } }), 32);
  assert.equal(unlisted({ aye: 100, noes: 50, parties: { Labour: [101, 50] } }), 0);
  assert.equal(unlisted({ aye: 100, noes: 50, parties: {} }), 0, "totals not loaded yet");
});
