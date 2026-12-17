import { GLOSSARY, withGlossary } from "./glossary.js";

const MEMBERS = "https://members-api.parliament.uk/api";
const VOTES = "https://commonsvotes-api.parliament.uk/data";
const QUESTIONS = "https://questions-statements-api.parliament.uk/api";
const HANSARD = "https://hansard-api.parliament.uk";
const INTERESTS = "https://interests-api.parliament.uk/api/v1";
const EDMS = "https://oralquestionsandmotions-api.parliament.uk";
// These hosts send no CORS headers, so the browser goes through our relay.
const RELAYED = ["hansard-api.", "interests-api.", "oralquestionsandmotions-api.", "bills-api.", "lordsvotes-api."];

const app = document.getElementById("app");
const cache = new Map();

// ---------- helpers ----------
const esc = (s) =>
  String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
const gloss = (s) => withGlossary(String(s ?? ""), esc);
const fmtDate = (iso) =>
  iso ? new Date(iso).toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" }) : "";
const qs = (o) =>
  new URLSearchParams(Object.entries(o).filter(([, v]) => v !== undefined && v !== null && v !== "")).toString();
const stripTags = (s) => {
  const d = document.createElement("div");
  d.innerHTML = String(s ?? "");
  return d.textContent ?? "";
};

async function getJson(url) {
  if (cache.has(url)) return cache.get(url);
  const relayed = RELAYED.some((h) => url.includes(`//${h}`));
  const p = fetch(relayed ? `/api/p?url=${encodeURIComponent(url)}` : url, { headers: { accept: "application/json" } })
    .then((r) => {
      if (!r.ok) throw new Error(`HTTP ${r.status}`);
      return r.json();
    })
    .catch((e) => {
      cache.delete(url);
      throw e;
    });
  cache.set(url, p);
  return p;
}

function setTitle(t) {
  document.title = t ? `${t} · Open Parliament` : "Open Parliament";
}

const loading = `<p class="muted loading">Loading…</p>`;
const failed = (what) => `<p class="error">Couldn't load ${esc(what)}. Try again in a moment.</p>`;

function partyChip(party) {
  if (!party) return "";
  const bg = party.backgroundColour ? `#${party.backgroundColour}` : "var(--muted)";
  const fg = party.foregroundColour ? `#${party.foregroundColour}` : "#fff";
  return `<span class="chip" style="background:${esc(bg)};color:${esc(fg)}">${esc(party.name)}</span>`;
}

function memberCard(m) {
  const house = m.latestHouseMembership;
  return `<a class="card member" href="#/mp/${m.id}">
    <img src="${esc(m.thumbnailUrl)}" alt="" loading="lazy" width="56" height="56">
    <span><strong>${esc(m.nameDisplayAs)}</strong>
    <span class="muted">${esc(house?.house === 2 ? "House of Lords" : house?.membershipFrom ?? "")}</span>
    ${partyChip(m.latestParty)}</span></a>`;
}

// ---------- views ----------
function viewHome(params = new URLSearchParams()) {
  setTitle("");
  app.innerHTML = `
    <section class="hero">
      <h1>Who speaks for you in Parliament?</h1>
      <p class="muted">Enter your postcode to find your MP, what they say and how they vote.</p>
      <form id="pc" class="row" autocomplete="on">
        <label class="sr" for="pcin">Postcode</label>
        <input id="pcin" name="postal-code" autocomplete="postal-code" placeholder="e.g. WC1E 6BT" required>
        <button>Find my MP</button>
      </form>
      <div id="pcout" aria-live="polite"></div>
    </section>
    <section>
      <h2>Or search by name</h2>
      <form id="name" class="row">
        <label class="sr" for="namein">MP or peer name</label>
        <input id="namein" placeholder="e.g. Abbott" required>
        <button>Search</button>
      </form>
      <div id="nameout" class="list" aria-live="polite"></div>
    </section>
    <section class="links">
      <a class="card" href="#/search"><strong>Search Hansard</strong><span class="muted">Every word spoken, by member, topic, date and House.</span></a>
      <a class="card" href="#/glossary"><strong>What does that mean?</strong><span class="muted">Divisions, readings, Early Day Motions and other jargon, explained.</span></a>
    </section>`;

  document.getElementById("pc").onsubmit = (e) => {
    e.preventDefault();
    const pc = document.getElementById("pcin").value.trim().toUpperCase();
    // Shareable: #/?pc=WC1E6BT. Same hash re-runs the lookup without a hashchange.
    const next = `#/?${qs({ pc })}`;
    if (location.hash === next) lookupPostcode(pc);
    else location.hash = next;
  };
  if (params.get("pc")) {
    document.getElementById("pcin").value = params.get("pc");
    lookupPostcode(params.get("pc"));
  }

  async function lookupPostcode(pc) {
    const out = document.getElementById("pcout");
    out.innerHTML = loading;
    try {
      const r = await getJson(`https://api.postcodes.io/postcodes/${encodeURIComponent(pc)}`);
      const seat = r.result?.parliamentary_constituency_2024 ?? r.result?.parliamentary_constituency;
      if (!seat) throw new Error("no seat");
      const c = await getJson(`${MEMBERS}/Location/Constituency/Search?${qs({ searchText: seat, take: 5 })}`);
      const hit = c.items?.find((i) => i.value.name.toLowerCase() === seat.toLowerCase()) ?? c.items?.[0];
      const m = hit?.value?.currentRepresentation?.member?.value;
      out.innerHTML = m
        ? `<p class="muted">${esc(r.result.postcode)} is in <strong>${esc(seat)}</strong>.</p>${memberCard(m)}`
        : `<p>${esc(seat)} has no MP at the moment (the seat may be vacant).</p>`;
    } catch {
      out.innerHTML = `<p class="error">That postcode wasn't recognised. Check it and try again.</p>`;
    }
  }

  document.getElementById("name").onsubmit = async (e) => {
    e.preventDefault();
    const out = document.getElementById("nameout");
    out.innerHTML = loading;
    try {
      const r = await getJson(
        `${MEMBERS}/Members/Search?${qs({ Name: document.getElementById("namein").value.trim(), IsCurrentMember: true, take: 12 })}`,
      );
      out.innerHTML = r.items?.length ? r.items.map((i) => memberCard(i.value)).join("") : `<p class="muted">No current members match.</p>`;
    } catch {
      out.innerHTML = failed("members");
    }
  };
}

const TABS = {
  votes: "Votes",
  speeches: "Speeches",
  questions: "Written questions",
  interests: "Interests",
  edms: "Early Day Motions",
};

async function viewMember(id, tab = "votes") {
  app.innerHTML = loading;
  let m;
  try {
    m = (await getJson(`${MEMBERS}/Members/${id}`)).value;
  } catch {
    app.innerHTML = failed("this member");
    return;
  }
  setTitle(m.nameDisplayAs);
  const lords = m.latestHouseMembership?.house === 2;
  const tabs = Object.entries(TABS).filter(([k]) => !(lords && (k === "votes" || k === "edms")));
  if (!tabs.some(([k]) => k === tab)) tab = tabs[0][0];
  app.innerHTML = `
    <header class="profile">
      <img src="${esc(m.thumbnailUrl)}" alt="" width="96" height="96">
      <div>
        <h1>${esc(m.nameDisplayAs)}</h1>
        <p class="muted">${esc(lords ? "Member of the House of Lords" : `MP for ${m.latestHouseMembership?.membershipFrom ?? ""}`)}</p>
        ${partyChip(m.latestParty)}
      </div>
    </header>
    <nav class="tabs" role="tablist">
      ${tabs.map(([k, label]) => `<a role="tab" aria-selected="${k === tab}" href="#/mp/${id}/${k}">${esc(label)}</a>`).join("")}
    </nav>
    <div id="tab" class="list">${loading}</div>
    ${lords ? `<p class="muted small">Lords votes and Early Day Motions aren't shown yet.</p>` : ""}`;
  const box = document.getElementById("tab");
  try {
    box.innerHTML = await TAB_RENDER[tab](id, m);
  } catch {
    box.innerHTML = failed(TABS[tab].toLowerCase());
  }
}

const TAB_RENDER = {
  async votes(id) {
    const r = await getJson(`${VOTES}/divisions.json/membervoting?${qs({ "queryParameters.memberId": id, "queryParameters.take": 25 })}`);
    if (!r.length) return `<p class="muted">No recorded votes.</p>`;
    return r
      .map((v) => {
        const d = v.PublishedDivision;
        const how = v.MemberWasTeller ? "Teller" : v.MemberVotedAye ? "Aye" : "No";
        const passed = d.AyeCount > d.NoCount;
        return `<article class="item">
          <div class="vote ${how.toLowerCase()}">${how}</div>
          <div><h3>${gloss(d.Title)}</h3>
          <p class="muted small">${fmtDate(d.Date)} · Division ${esc(d.Number)} · Ayes ${esc(d.AyeCount)}, Noes ${esc(d.NoCount)} · ${passed ? "Passed" : "Rejected"}
          · <a href="https://votes.parliament.uk/votes/commons/division/${esc(d.DivisionId)}" target="_blank" rel="noopener">Full division</a></p></div>
        </article>`;
      })
      .join("");
  },

  async speeches(id, m) {
    return renderSpeeches({ memberId: id, house: m.latestHouseMembership?.house === 2 ? "Lords" : "Commons" }, false);
  },

  async questions(id) {
    const r = await getJson(`${QUESTIONS}/writtenquestions/questions?${qs({ askingMemberId: id, take: 20, expandMember: false })}`);
    if (!r.results?.length) return `<p class="muted">No written questions.</p>`;
    return r.results
      .map(({ value: q }) => {
        const answer = q.answerText ? stripTags(q.answerText) : "";
        return `<article class="item block">
          <h3>${esc(q.heading ?? "Written question")}</h3>
          <p class="muted small">To ${esc(q.answeringBodyName)} · tabled ${fmtDate(q.dateTabled)}${q.dateAnswered ? ` · answered ${fmtDate(q.dateAnswered)}` : " · awaiting answer"}</p>
          <p>${gloss(q.questionText)}</p>
          ${answer ? `<details><summary>Answer</summary><p>${esc(answer)}</p></details>` : ""}
          <a class="small" href="https://questions-statements.parliament.uk/written-questions/detail/${esc(q.dateTabled?.slice(0, 10))}/${esc(q.uin)}" target="_blank" rel="noopener">On parliament.uk</a>
        </article>`;
      })
      .join("");
  },

  async interests(id) {
    const r = await getJson(`${INTERESTS}/Interests?${qs({ MemberId: id, Take: 50 })}`);
    if (!r.items?.length) return `<p class="muted">Nothing declared on the Register of Interests.</p>`;
    const byCat = new Map();
    for (const i of r.items) {
      const k = i.category?.name ?? "Other";
      byCat.set(k, [...(byCat.get(k) ?? []), i]);
    }
    return (
      `<p class="muted small">Declared interests are lawful disclosures under Parliament's rules. Declaring one is not evidence of wrongdoing.</p>` +
      [...byCat]
        .map(
          ([cat, items]) => `<h3 class="cat">${esc(cat)}</h3>` +
            items
              .map((i) => `<article class="item block"><p>${esc(i.summary)}</p><p class="muted small">Registered ${fmtDate(i.registrationDate)}</p></article>`)
              .join(""),
        )
        .join("") +
      (r.totalResults > r.items.length ? `<p class="muted small">Showing ${r.items.length} of ${r.totalResults}.</p>` : "")
    );
  },

  async edms(id) {
    const r = await getJson(
      `${EDMS}/EarlyDayMotions/list?${qs({ "parameters.memberId": id, "parameters.take": 20, "parameters.orderBy": "DateTabledDesc" })}`,
    );
    if (!r.Response?.length) return `<p class="muted">No Early Day Motions.</p>`;
    return (
      `<p class="muted small">${esc(r.PagingInfo?.Total ?? r.Response.length)} motions tabled or signed. <button type="button" class="term" data-term="Early Day Motion">What's an EDM?</button></p>` +
      r.Response.map(
        (e) => `<article class="item block">
          <h3>${esc(e.Title)}</h3>
          <p class="muted small">EDM ${esc(e.UINWithAmendmentSuffix ?? e.UIN)} · ${fmtDate(e.DateTabled)} · ${esc(e.SponsorsCount)} sponsor${e.SponsorsCount === 1 ? "" : "s"}${e.PrimarySponsor?.MnisId === Number(id) ? " · primary sponsor" : ""}</p>
          <details><summary>Motion text</summary><p>${esc(e.MotionText)}</p></details>
          <a class="small" href="https://edm.parliament.uk/early-day-motion/${esc(e.Id)}" target="_blank" rel="noopener">On parliament.uk</a>
        </article>`,
      ).join("")
    );
  },
};

async function renderSpeeches({ memberId, searchTerm, startDate, endDate, house }, showName = true) {
  const r = await getJson(
    `${HANSARD}/search/contributions/Spoken.json?${qs({
      "queryParameters.memberId": memberId,
      "queryParameters.searchTerm": searchTerm,
      "queryParameters.startDate": startDate,
      "queryParameters.endDate": endDate,
      "queryParameters.house": house,
      "queryParameters.orderBy": "SittingDateDesc",
      "queryParameters.take": 20,
    })}`,
  );
  if (!r.Results?.length) return `<p class="muted">No speeches found.</p>`;
  return (
    `<p class="muted small">${esc(r.TotalResultCount)} result${r.TotalResultCount === 1 ? "" : "s"}${r.TotalResultCount > 20 ? ", newest 20 shown" : ""}.</p>` +
    r.Results.map((s) => {
      const day = s.SittingDate?.slice(0, 10);
      const url = `https://hansard.parliament.uk/${encodeURIComponent(s.House)}/${day}/debates/${encodeURIComponent(s.DebateSectionExtId)}/x#contribution-${encodeURIComponent(s.ContributionExtId)}`;
      const text = stripTags(s.ContributionTextFull ?? s.ContributionText ?? "");
      return `<article class="item block">
        <h3>${gloss(s.DebateSection?.trim())}</h3>
        <p class="muted small">${showName ? `<a href="#/mp/${esc(s.MemberId)}">${esc(s.MemberName)}</a> · ` : ""}${fmtDate(s.SittingDate)} · ${esc(s.Section)}</p>
        <p class="speech">${gloss(text.length > 700 ? `${text.slice(0, 700)}…` : text)}</p>
        <a class="small" href="${esc(url)}" target="_blank" rel="noopener">Read in Hansard</a>
      </article>`;
    }).join("")
  );
}

function viewSearch(params) {
  setTitle("Search Hansard");
  const p = Object.fromEntries(params);
  app.innerHTML = `
    <h1>Search Hansard</h1>
    <form id="hs" class="filters">
      <label>Keyword<input name="q" value="${esc(p.q ?? "")}" placeholder="e.g. housing"></label>
      <label>Member<input name="member" value="${esc(p.member ?? "")}" placeholder="Name, optional" list="memberlist" autocomplete="off"></label>
      <datalist id="memberlist"></datalist>
      <label>From<input type="date" name="from" value="${esc(p.from ?? "")}"></label>
      <label>To<input type="date" name="to" value="${esc(p.to ?? "")}"></label>
      <label>House<select name="house">
        ${["", "Commons", "Lords"].map((h) => `<option value="${h}" ${p.house === h ? "selected" : ""}>${h || "Both"}</option>`).join("")}
      </select></label>
      <button>Search</button>
    </form>
    <div id="hsout" class="list" aria-live="polite"></div>`;

  const form = document.getElementById("hs");
  const memberInput = form.elements.member;
  let t;
  memberInput.oninput = () => {
    clearTimeout(t);
    const v = memberInput.value.trim();
    if (v.length < 3) return;
    t = setTimeout(async () => {
      try {
        const r = await getJson(`${MEMBERS}/Members/Search?${qs({ Name: v, take: 8 })}`);
        document.getElementById("memberlist").innerHTML = (r.items ?? [])
          .map((i) => `<option value="${esc(i.value.nameDisplayAs)}">`)
          .join("");
      } catch {}
    }, 250);
  };

  form.onsubmit = (e) => {
    e.preventDefault();
    const f = Object.fromEntries(new FormData(form));
    location.hash = `#/search?${qs(f)}`;
  };

  if (p.q || p.member) runSearch(p);
}

async function runSearch(p) {
  const out = document.getElementById("hsout");
  out.innerHTML = loading;
  try {
    let memberId;
    if (p.member) {
      const r = await getJson(`${MEMBERS}/Members/Search?${qs({ Name: p.member, take: 1 })}`);
      memberId = r.items?.[0]?.value?.id;
      if (!memberId) {
        out.innerHTML = `<p class="muted">No member called "${esc(p.member)}".</p>`;
        return;
      }
    }
    out.innerHTML = await renderSpeeches({ memberId, searchTerm: p.q, startDate: p.from, endDate: p.to, house: p.house });
  } catch {
    out.innerHTML = failed("Hansard results");
  }
}

function viewGlossary() {
  setTitle("Glossary");
  app.innerHTML = `<h1>Glossary</h1><p class="muted">Terms you'll meet in debates, in plain English. Words like these are underlined across the site; tap them for a definition.</p>
    <dl class="glossary">${Object.entries(GLOSSARY)
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([k, v]) => `<dt id="g-${esc(k.replace(/\W+/g, "-"))}">${esc(k)}</dt><dd>${esc(v)}</dd>`)
      .join("")}</dl>`;
}

// ---------- glossary popover ----------
const pop = document.getElementById("pop");
document.addEventListener("click", (e) => {
  const b = e.target.closest("button.term");
  if (!b) return;
  const term = b.dataset.term;
  pop.querySelector("h2").textContent = term;
  pop.querySelector("p").textContent = GLOSSARY[term] ?? "";
  pop.showModal();
});
pop.addEventListener("click", (e) => {
  if (e.target === pop || e.target.closest("[data-close]")) pop.close();
});

// ---------- router ----------
function route() {
  const [path, query = ""] = location.hash.replace(/^#/, "").split("?");
  const parts = path.split("/").filter(Boolean);
  window.scrollTo(0, 0);
  if (parts[0] === "mp" && /^\d+$/.test(parts[1] ?? "")) return viewMember(parts[1], parts[2]);
  if (parts[0] === "search") return viewSearch(new URLSearchParams(query));
  if (parts[0] === "glossary") return viewGlossary();
  return viewHome(new URLSearchParams(query));
}
addEventListener("hashchange", route);
route();
