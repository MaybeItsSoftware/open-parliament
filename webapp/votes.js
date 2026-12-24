// Turns division lists into an MP's voting record. Pure functions, no network.
// Nothing here scores or labels a vote as for or against a cause: it counts,
// and explains in procedural terms what an Aye did.
import { classify, plain } from "./topics.js";

/** Polling day of the 2024 general election. */
export const PARLIAMENT_START = "2024-07-04";

const day = (iso) => String(iso ?? "").slice(0, 10);

/** groupedbyparty API row → the compact shape used in data/divisions.json. */
export function packDivision(d) {
  const parties = {};
  for (const [side, i] of [["Ayes", 0], ["Noes", 1]]) {
    for (const p of d[side] ?? []) (parties[p.PartyName] ??= [0, 0])[i] = p.VoteCount;
  }
  return { id: d.DivisionId, no: d.Number, date: d.Date, title: d.Title.replace(/\s+/g, " ").trim(), aye: d.AyeCount, noes: d.NoCount, parties };
}

/** membervoting API row → { division, position }. Party totals are not in this feed. */
export function readMemberVote(v) {
  const d = v.PublishedDivision;
  let position = v.MemberVotedAye ? "Aye" : v.MemberVotedNo ? "No" : null;
  if (v.MemberWasTeller) {
    const has = (list) => (list ?? []).some((t) => t.MemberId === v.MemberId);
    position = has(d.AyeTellers) ? "Teller for the Ayes" : has(d.NoTellers) ? "Teller for the Noes" : "Teller";
  }
  return { division: packDivision({ ...d, Ayes: [], Noes: [] }), position };
}

// First match wins, so the order matters: a reasoned amendment "to Second
// Reading" is not a Second Reading vote. A null meaning is deliberate: the title
// alone doesn't say which way round the question was put.
const KINDS = [
  [/sit in private/, "procedure", "hold the debate in private"],
  [/closure motion/, "procedure", "end the debate and move to a vote"],
  [/adjourn debate/, "procedure", "stop the debate for now"],
  [/carry-over/, "procedure", "let the bill continue into the next session"],
  [/allocation of time|programme motion/, "procedure", "set a timetable for the bill"],
  [/revival/, "procedure", "bring the bill back after it had lapsed"],
  [/reasoned amendment/, "reasoned", "refuse the bill a Second Reading, for the reasons in the amendment"],
  [/^[^:]*: (government )?amendments? \([a-z]\) to lords amendments?/, "lords", "change the wording of the Lords' amendment"],
  [/(disagree|disagreement) .*(in lieu|and propose|and to propose)/, "lords", "reject the Lords' change and offer different wording"],
  [/disagree (with |to )?(the )?(lords|la ?\d)|disagree with the lords in their/, "lords", "reject the Lords' change to the bill"],
  [/motion to agree (to|with) (all remaining )?lords/, "lords", "accept the Lords' change to the bill"],
  [/^[^:]*: (government )?amendments? .* in lieu of (lords|la ?\d)/, "lords", "replace the Lords' change with different wording"],
  [/in lieu|insist|lords (amendment|reason)|\bla ?\d/, "lords", null],
  [/second reading/, "second", "let the bill go on to detailed scrutiny"],
  [/third reading/, "third", "pass the bill in the Commons"],
  [/original words stand part/, "motion", "keep the opposition party's wording of the motion"],
  [/stand part/, "amendment", "keep this part of the bill"],
  [/ten minute rule|10 minute rule/, "tenminute", "let the MP introduce this bill"],
  [/king's speech.*amendment/, "motion", "add this amendment to the King's Speech motion"],
  [/king's speech/, "motion", "approve the King's Speech motion"],
  [/opposition day.*(government|prime minister's) amendment|government amendment to opposition day/, "motion", "replace the opposition party's motion with the Government's wording"],
  [/opposition day/, "motion", "agree to the motion put forward by an opposition party"],
  [/budget resolution/, "motion", "approve this Budget measure"],
  [/motion to annul/, "rules", "cancel these regulations"],
  [/^(the )?draft .*(regulations|order|code of practice)/, "rules", "approve these rules"],
  [/^(local government finance report|referendums relating to council tax)/, "rules", "approve this report"],
  [/\(motion\): amendment/, "motion", "add this amendment to the motion"],
  [/(new clause|new schedule|amendment) \d/, "amendment", "make this change to the bill"],
];

const LABELS = { second: "Second Reading", third: "Third Reading" };

/** Bills whose titles vary between divisions: key as derived → [key, name] to use. */
const PIP = ["universal credit and personal independence payment", "Universal Credit and Personal Independence Payment Bill"];
const PENSIONS = ["pension schemes", "Pension Schemes Bill"];
const RAIL = ["passenger railway services public ownership", "Passenger Railway Services (Public Ownership) Bill"];
const BILL_ALIASES = {
  "universal credit and personal independent payment": PIP,
  "pensions scheme": PENSIONS,
  "pensions schemes": PENSIONS,
  "children's school and wellbeing": ["children's wellbeing and schools", "Children's Wellbeing and Schools Bill"],
  "passenger railway services": RAIL,
};

/** Splits an official title into bill, stage and what voting Aye meant. */
export function readTitle(title) {
  const t = plain(title);
  const [, kind, aye] = KINDS.find(([re]) => re.test(t)) ?? [null, "other", null];

  let bill = null;
  let key = null;
  let stage = title;
  const clean = title.replace(/[‘’]/g, "'").replace(/\s+/g, " ").trim();
  const inner = clean.match(/\(([^()]*(?:\([^()]*\)[^()]*)*\bBill)\)$/); // "Motion to Disagree … (Data Use and Access Bill)"
  const m = inner ?? clean.match(/^(?:Reasoned amendment on )?(.*?\bBills?)\b(?: \(Public Ownership\) Bill)?/i);
  const bare = /^(Sentencing Guidelines|Sustainable Aviation Fuel|Cyber Security and Resilience \(Network and Information Systems\))(?= (?:Third|Remaining)|:)/.exec(clean);
  if (m && kind !== "tenminute" && !/^opposition day/i.test(clean)) {
    bill = m[1].replace(/Bills$/, "Bill");
    stage = inner ? clean.slice(0, inner.index) : clean.slice(m.index + m[0].length);
    if (/^Reasoned amendment on /i.test(clean)) stage = "Reasoned Amendment to Second Reading";
  } else if (bare) {
    bill = `${bare[1]}${bare[1] === "Sentencing Guidelines" ? " (Pre-Sentence Reports)" : ""} Bill`;
    stage = clean.slice(bare[0].length);
  }
  if (bill) {
    key = plain(bill).replace(/\bbills?$/, "").replace(/\bno\. ?/g, "no").replace(/[^a-z0-9' ]+/g, " ").replace(/\s+/g, " ").trim();
    [key, bill] = BILL_ALIASES[key] ?? [key, bill];
    stage = stage.replace(/^\s*\[(?:Lords|HL)\]/i, "").replace(/^[\s:–-]+/, "").trim() || LABELS[kind] || "Vote";
    stage = stage[0].toUpperCase() + stage.slice(1);
  }
  return { kind, ayeMeant: aye, bill, billKey: key, stage };
}

/** Members API party name → the name the Commons Votes API uses. */
export const votesParty = (name) => (name === "Labour (Co-op)" ? "Labour" : name);

/**
 * Party on a given day, or null when unknown or when they changed party that
 * very day (the API gives dates, not times, so we can't tell which side of the
 * change a vote fell on).
 */
export function partyOn(affiliations, date) {
  const d = day(date);
  const list = affiliations
    .map((a) => ({ name: votesParty(a.name), from: day(a.startDate), to: a.endDate ? day(a.endDate) : "9999" }))
    .sort((a, b) => a.from.localeCompare(b.from));
  const live = list.filter((a) => a.from <= d && d <= a.to);
  const names = new Set(live.map((a) => a.name));
  return names.size === 1 ? live[0].name : null;
}

export const wasMember = (memberships, date) => {
  const d = day(date);
  return memberships.some((m) => day(m.startDate) <= d && (!m.endDate || d <= day(m.endDate)));
};

/**
 * How the member's vote sat with the rest of their party: "same", "different",
 * or null when there is nothing to compare (independents, a party's only voter,
 * an even split, tellers, no vote). The member's own vote is left out.
 */
export function comparedWithParty(position, party, parties) {
  if (position !== "Aye" && position !== "No") return null;
  if (!party || party === "Independent" || party === "Speaker" || !parties?.[party]) return null;
  let [aye, no] = parties[party];
  if (position === "Aye") aye -= 1;
  else no -= 1;
  if (aye < 0 || no < 0 || aye === no) return null;
  return (aye > no) === (position === "Aye") ? "same" : "different";
}

/**
 * Joins every division held while they were an MP to how they voted.
 * @param divisions packed divisions with party totals (may be missing the newest)
 * @param votes     readMemberVote() results: the member's full record
 */
export function buildRecord({ divisions, votes, memberships, affiliations }) {
  const mine = new Map(votes.map((v) => [v.division.id, v]));
  const all = new Map(divisions.map((d) => [d.id, d]));
  for (const v of votes) if (!all.has(v.division.id)) all.set(v.division.id, v.division);

  const rows = [...all.values()]
    .filter((d) => day(d.date) >= PARLIAMENT_START && (mine.has(d.id) || wasMember(memberships, d.date)))
    .sort((a, b) => a.date.localeCompare(b.date) || a.id - b.id)
    .map((d) => {
      const position = mine.get(d.id)?.position ?? null;
      const party = partyOn(affiliations, d.date);
      return { ...d, ...readTitle(d.title), ...classify(d.title), position, party, compared: comparedWithParty(position, party, d.parties) };
    });

  // Annual bills reuse names. Once a bill has had its Third Reading, a new
  // Second Reading under the same name is a different bill.
  const seen = new Map();
  for (const r of rows) {
    if (!r.billKey) continue;
    const s = seen.get(r.billKey) ?? { n: 1, passed: false };
    if (s.passed && (r.kind === "second" || r.kind === "reasoned")) Object.assign(s, { n: s.n + 1, passed: false });
    if (r.kind === "third") s.passed = true;
    seen.set(r.billKey, s);
    r.billKey = `${r.billKey}#${s.n}`;
  }
  return rows.reverse(); // newest first
}

/**
 * How many counted votes are missing from Parliament's published list of names.
 * Usually none or a couple; when it is large, "no vote recorded" may be wrong.
 */
export function unlisted(d) {
  const named = Object.values(d.parties).reduce((n, [aye, no]) => n + aye + no, 0);
  return named ? Math.max(0, d.aye + d.noes - named) : 0;
}

export function tally(rows) {
  const count = (f) => rows.filter(f).length;
  return {
    total: rows.length,
    aye: count((r) => r.position === "Aye"),
    no: count((r) => r.position === "No"),
    teller: count((r) => r.position?.startsWith("Teller")),
    none: count((r) => !r.position),
    same: count((r) => r.compared === "same"),
    different: count((r) => r.compared === "different"),
  };
}

/** Rows → [{ topic, rows }], busiest topic first, unsorted ones last. */
export function byTopic(rows) {
  const groups = new Map();
  for (const r of rows) (groups.get(r.topic.id) ?? groups.set(r.topic.id, { topic: r.topic, rows: [] }).get(r.topic.id)).rows.push(r);
  return [...groups.values()].sort((a, b) => (a.topic.id === "other") - (b.topic.id === "other") || b.rows.length - a.rows.length);
}

/** Rows → [{ bill, main, rest }] plus the votes that weren't on a bill. */
export function byBill(rows) {
  const bills = new Map();
  const others = [];
  for (const r of rows) {
    if (!r.billKey) {
      others.push(r);
      continue;
    }
    const b = bills.get(r.billKey) ?? { name: r.bill, main: [], rest: [] };
    bills.set(r.billKey, b);
    // Newest first, so this ends on the title used at the bill's first vote.
    b.name = r.bill;
    (["second", "third", "reasoned"].includes(r.kind) ? b.main : b.rest).push(r);
  }
  return { bills: [...bills.values()], others };
}
