// The Votes tab on an MP page, and the page explaining how it is put together.
import { count, esc, failed, fmtDate, getAll, getJson, gloss, MEMBERS, qs, setTitle, VOTES } from "./lib.js";
import { classify, OTHER, topicById, TOPICS } from "./topics.js";
import { buildRecord, byBill, byTopic, packDivision, PARLIAMENT_START, readMemberVote, tally, unlisted } from "./votes.js";

const PAGE = 25; // The API never returns more per request, whatever `take` says.
const STEP = 50;

const divisionUrl = (id) => `https://votes.parliament.uk/votes/commons/division/${encodeURIComponent(id)}`;

async function loadDivisions() {
  const snapshot = await getJson("data/divisions.json");
  try {
    const newer = await getJson(`${VOTES}/divisions.json/groupedbyparty?${qs({ "queryParameters.startDate": snapshot.upTo })}`);
    return { divisions: [...snapshot.divisions, ...newer.map(packDivision)], upTo: null };
  } catch {
    return { divisions: snapshot.divisions, upTo: snapshot.upTo };
  }
}

const records = new Map();

/** Every division while they were an MP this Parliament, joined to their vote. */
function loadRecord(id, onProgress) {
  if (!records.has(id)) {
    records.set(
      id,
      fetchRecord(id, onProgress).catch((e) => {
        records.delete(id);
        throw e;
      }),
    );
  }
  return records.get(id);
}

async function fetchRecord(id, onProgress) {
  const query = {
    "queryParameters.memberId": id,
    "queryParameters.startDate": PARLIAMENT_START,
    "queryParameters.includeWhenMemberWasTeller": true,
  };
  const [{ divisions, upTo }, bio, total] = await Promise.all([
    loadDivisions(),
    getJson(`${MEMBERS}/Members/${id}/Biography`),
    getJson(`${VOTES}/divisions.json/searchTotalResults?${qs(query)}`),
  ]);
  const urls = Array.from(
    { length: Math.ceil(total / PAGE) },
    (_, i) => `${VOTES}/divisions.json/membervoting?${qs({ ...query, "queryParameters.skip": i * PAGE, "queryParameters.take": PAGE })}`,
  );
  const votes = (await getAll(urls, onProgress)).flat().map(readMemberVote);
  // A short answer must never be shown as "no vote recorded".
  if (new Set(votes.map((v) => v.division.id)).size < total) throw new Error("incomplete voting record");
  const commons = (list) => (list ?? []).filter((x) => x.house === 1);
  const rows = buildRecord({
    divisions,
    votes,
    memberships: commons(bio.value.houseMemberships),
    affiliations: commons(bio.value.partyAffiliations),
  });
  return { rows, upTo };
}

// ---------- pieces ----------
function voteRow(r, { full = false, flag = true } = {}) {
  const pos = r.position ?? "No vote recorded";
  const cls = r.position === "Aye" ? "aye" : r.position === "No" ? "no" : "none";
  const party = r.party && r.party !== "Independent" ? r.parties[r.party] : null;
  const tie = r.aye === r.noes;
  const missing = r.position ? 0 : unlisted(r);
  return `<li class="vote-row">
    <span class="pos ${cls}">${esc(pos)}</span>
    <div>
      <p class="what">${gloss(full ? r.title : r.stage)}</p>
      ${r.ayeMeant ? `<p>An Aye was a vote to ${esc(r.ayeMeant)}.</p>` : ""}
      <p class="muted small">${fmtDate(r.date)}. ${tie ? "Tied" : r.aye > r.noes ? "Passed" : "Rejected"}, ${esc(r.aye)} Ayes to ${esc(r.noes)} Noes.
        ${party ? `${esc(r.party)}: ${esc(party[0])} Aye, ${esc(party[1])} No.` : ""}
        <a href="${divisionUrl(r.id)}" target="_blank" rel="noopener">See who voted</a></p>
      ${missing >= 5 ? `<p class="small">Parliament's list of names for this division is ${missing} votes short, so this MP may have voted.</p>` : ""}
      ${flag && r.compared === "different" ? `<p class="small differed">Voted differently from most of their party</p>` : ""}
    </div>
  </li>`;
}

const list = (rows, opts) => `<ul class="plain">${rows.map((r) => voteRow(r, opts)).join("")}</ul>`;

function billSection(b) {
  const others = b.rest.length
    ? b.main.length
      ? `<details><summary>${count(b.rest.length, "other vote")} on this bill</summary>${list(b.rest)}</details>`
      : list(b.rest)
    : "";
  return `<section class="bill"><h3>${esc(b.name)}</h3>${b.main.length ? list(b.main) : ""}${others}</section>`;
}

const GAP_NOTE = `<p class="muted small">No vote recorded can mean the MP was away, ill, on other parliamentary business, or chose not to vote.
  Parliament doesn't publish the reason. The Speaker and Deputy Speakers don't vote. <a href="#/voting-records">How voting records work</a></p>`;

function subnav(id, current, t) {
  const items = [["", "By topic"], ["recent", "Newest first"], ["differed", `Differed from party (${t.different})`]];
  return `<nav class="subnav" aria-label="Ways to view votes">${items
    .map(([k, label]) => `<a href="#/mp/${id}/votes${k ? `/${k}` : ""}" ${k === current ? 'aria-current="page"' : ""}>${esc(label)}</a>`)
    .join("")}</nav>`;
}

const summary = (t, party) => {
  if (!t.aye && !t.no && !t.teller) {
    if (party === "Speaker") return `<p>The Speaker stays neutral and votes only to break a tie.</p>`;
    if (party === "Sinn Féin") return `<p>Sinn Féin MPs don't take their seats in the Commons, so they don't vote.</p>`;
  }
  const compared = t.same + t.different;
  return `<p>Voted in <strong>${t.total - t.none} of ${count(t.total, "division")}</strong> held while they were an MP since the July 2024 election.
    ${compared ? `Voted the same way as most of their party in ${t.same} of the ${compared} where the two can be compared.` : ""}
    ${t.teller ? `The total includes ${t.teller} where they counted the votes as a teller instead of voting.` : ""}</p>`;
};

// ---------- views ----------
export async function renderVotes(box, id, sub = "", party = "") {
  box.innerHTML = `<p class="muted" role="status">Loading every vote since July 2024…</p>`;
  const status = box.firstElementChild;
  let rows;
  let upTo;
  try {
    ({ rows, upTo } = await loadRecord(id, (done, of) => (status.textContent = `Loading every vote since July 2024: ${done} of ${of}`)));
  } catch {
    if (status.isConnected) box.innerHTML = failed("the full voting record");
    return;
  }
  if (!status.isConnected) return; // The reader has moved to another tab.
  if (!rows.length) {
    box.innerHTML = `<p class="muted">No Commons divisions have been held while they were an MP since July 2024.</p>`;
    return;
  }
  const t = tally(rows);
  const stale = upTo
    ? `<p class="error">Party totals after ${fmtDate(upTo)} couldn't be loaded, so newer divisions only appear if this MP voted in them.</p>`
    : "";

  if (sub === "recent") {
    let shown = STEP;
    const draw = () => {
      box.innerHTML = `${subnav(id, sub, t)}${stale}${list(rows.slice(0, shown), { full: true })}
        ${shown < rows.length ? `<button type="button" class="quiet" data-more>Show ${Math.min(STEP, rows.length - shown)} more</button>` : ""}`;
      box.querySelector("[data-more]")?.addEventListener("click", () => {
        shown += STEP;
        draw();
        box.querySelectorAll(".vote-row a")[shown - STEP]?.focus({ preventScroll: true });
      });
    };
    draw();
    return;
  }

  if (sub === "differed") {
    const diff = rows.filter((r) => r.compared === "different");
    box.innerHTML = `${subnav(id, sub, t)}${stale}
      <p>These are votes where most others in the MP's party at the time went the other way. Parties often allow a free vote, and Parliament doesn't record which votes were free, so this list alone doesn't show defiance of the party.</p>
      ${diff.length ? list(diff, { full: true, flag: false }) : `<p class="muted">None since July 2024.</p>`}`;
    return;
  }

  const topic = sub ? topicById(sub) : null;
  if (topic) {
    const mine = rows.filter((r) => r.topic.id === topic.id);
    const { bills, others } = byBill(mine);
    const tt = tally(mine);
    box.innerHTML = `<p><a href="#/mp/${id}/votes">All topics</a></p>
      <h2>${esc(topic.name)}</h2>${stale}
      <p>Voted in <strong>${tt.total - tt.none} of ${count(tt.total, "division")}</strong>.
        ${tt.same + tt.different ? `Same way as most of their party in ${tt.same} of ${tt.same + tt.different}.` : ""}</p>
      ${bills.map(billSection).join("")}
      ${others.length ? `<section class="bill"><h3>${bills.length ? "Motions and regulations" : "Votes"}</h3>${list(others, { full: true })}</section>` : ""}
      ${mine.length ? "" : `<p class="muted">No divisions on this topic while they were an MP.</p>`}
      ${GAP_NOTE}`;
    return;
  }

  box.innerHTML = `${subnav(id, "", t)}${stale}${summary(t, party)}
    <table class="topics">
      <thead><tr><th scope="col">Topic</th><th scope="col">Voted in</th><th scope="col">Differed from party</th></tr></thead>
      <tbody>${byTopic(rows)
        .map(({ topic: tp, rows: r }) => {
          const x = tally(r);
          return `<tr><th scope="row"><a href="#/mp/${id}/votes/${tp.id}">${esc(tp.name)}</a></th>
            <td>${x.total - x.none} of ${x.total}</td><td>${x.same + x.different ? x.different : `<span class="muted">n/a</span>`}</td></tr>`;
        })
        .join("")}</tbody>
    </table>
    ${GAP_NOTE}`;
}

export async function viewVotingRecords(app) {
  setTitle("How voting records work");
  app.innerHTML = `<h1>How voting records work</h1>
    <p>Every count on an MP's Votes tab comes from Commons divisions published by the UK Parliament since the July 2024 election. Each vote links to its official page, where you can see how everyone voted.</p>
    <h2>What we don't do</h2>
    <p>We don't score MPs or say they are for or against a cause. An MP can vote No to a popular aim because of how it was worded, and an amendment's number says nothing about what was in it. We show the vote, and what an Aye did in procedural terms. Where the official title doesn't make that clear, we leave it out.</p>
    <h2>Comparing with their party</h2>
    <p>We look at how the rest of the MP's party voted in the same division, leaving out the MP's own vote, and note whether most went the same way. We use the party they belonged to on that day. There is no comparison for independents, for tellers, when the party split evenly, when nobody else in the party voted, or on a day they changed party. Parliament doesn't record which votes were free votes.</p>
    <p>Party numbers are counted from the published lists of names. These usually differ by no more than a few from the official totals, which the tellers count on the day. Where a list is five or more votes short, we say so next to "No vote recorded".</p>
    <h2>How votes are sorted into topics</h2>
    <p>By words in the division's official title, and nothing else. If several match, the longest wins. Each division is counted under one topic.</p>
    <div id="rules"><p class="muted">Loading…</p></div>`;
  const box = document.getElementById("rules");
  let rows;
  try {
    rows = (await loadDivisions()).divisions;
  } catch {
    box.innerHTML = failed("the list of divisions");
    return;
  }
  const seen = new Map(rows.map((d) => [d.id, { ...d, ...classify(d.title) }]));
  const all = [...seen.values()].reverse();
  box.innerHTML = [...TOPICS, OTHER]
    .map((topic) => {
      const mine = all.filter((d) => d.topic.id === topic.id);
      if (!mine.length) return "";
      return `<details class="rule"><summary>${esc(topic.name)} (${mine.length})</summary>
        ${topic.phrases ? `<p class="muted small">Matches: ${esc(topic.phrases.join(", "))}</p>` : ""}
        <ul class="titles">${mine.map((d) => `<li><a href="${divisionUrl(d.id)}" target="_blank" rel="noopener">${esc(d.title)}</a> <span class="muted small">${fmtDate(d.date)}</span></li>`).join("")}</ul>
      </details>`;
    })
    .join("");
}
