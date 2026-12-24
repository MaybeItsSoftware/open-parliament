// Plain-English explanations of parliamentary terms. Shown on the Glossary
// page and as tap-to-explain terms inside titles and speeches.
export const GLOSSARY = {
  "Division": "A formal vote. MPs walk through the Aye or No lobby and are counted.",
  "Aye": "A vote in favour of the motion.",
  "Teller": "An MP who counts votes in a division instead of voting.",
  "Second Reading": "The first debate on a bill's main principles. If the House votes against it, the bill falls.",
  "Reasoned Amendment": "A proposal to refuse a bill its Second Reading, giving the reasons. If it is agreed, the bill goes no further.",
  "Third Reading": "The final debate and vote on a bill in that House, after amendments are done.",
  "Committee Stage": "Line-by-line scrutiny of a bill, where amendments are proposed and voted on.",
  "Report Stage": "The whole House considers a bill as amended in committee and can amend it further.",
  "Lords Amendment": "A change the House of Lords has made to a bill. The Commons can accept it, reject it or offer different wording.",
  "Ping-pong": "When a bill passes back and forth between the Commons and Lords until both agree the text.",
  "Royal Assent": "The monarch's formal agreement that turns a bill into an Act of Parliament.",
  "Urgent Question": "A question the Speaker allows on the day, forcing a minister to come and answer it.",
  "Ten Minute Rule": "A backbencher gets ten minutes to argue for a new bill. Few become law; they mostly raise issues.",
  "Private Members' Bill": "A bill introduced by an MP or peer who is not a government minister.",
  "Early Day Motion": "A formal motion MPs table and sign to show support for an issue. Rarely debated.",
  "Written Question": "A question to a government department, answered in writing and published.",
  "Statutory Instrument": "Secondary legislation: rules made by ministers under powers given by an Act.",
  "Adjournment Debate": "A short end-of-day debate an MP uses to raise a topic, often a local one, with a minister replying.",
  "Westminster Hall": "A second debating chamber for MPs, used for less contentious debates. It holds no binding votes.",
  "Opposition Day": "A day when opposition parties choose the topic for debate.",
  "Point of Order": "An MP asks the Speaker to rule on procedure. Often used to make a political point.",
  "Whip": "A party official who makes sure MPs vote the party line. Also the weekly voting instructions.",
  "Hansard": "The official, substantially verbatim report of what is said in Parliament.",
  "Recess": "A break when the House does not sit.",
  "Prorogation": "The formal end of a parliamentary session. Most unfinished bills fall.",
  "Backbencher": "An MP who is neither a minister nor an opposition spokesperson.",
  "Register of Interests": "The public list of MPs' and peers' outside earnings, gifts, donations, shareholdings and similar interests.",
};

const terms = Object.keys(GLOSSARY).sort((a, b) => b.length - a.length);
const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const pattern = new RegExp(`\\b(${terms.map(escapeRe).join("|")})s?\\b`, "gi");

/** Escaped HTML with the first use of each glossary term wrapped in a tap-to-explain button. */
export function withGlossary(text, escapeHtml) {
  const seen = new Set();
  let out = "";
  let last = 0;
  for (const m of text.matchAll(pattern)) {
    const key = terms.find((t) => t.toLowerCase() === m[1].toLowerCase());
    if (!key || seen.has(key)) continue;
    seen.add(key);
    out += escapeHtml(text.slice(last, m.index));
    out += `<button type="button" class="term" data-term="${escapeHtml(key)}">${escapeHtml(m[0])}</button>`;
    last = m.index + m[0].length;
  }
  return out + escapeHtml(text.slice(last));
}
