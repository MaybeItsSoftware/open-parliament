// Sorts Commons divisions into subjects using only the words in the official
// title. The rules are shown to readers on the "How voting records work" page,
// so keep every phrase something you would be happy to defend in public.
//
// The longest matching phrase wins ("two child limit" beats "child"); between
// equal lengths, the topic listed first wins. A title that matches nothing goes
// to OTHER and is still shown. Each division has exactly one topic, so the
// topic counts add up to the total.

export const OTHER = { id: "other", name: "Not sorted into a topic" };

export const TOPICS = [
  { id: "tax", name: "Tax and public spending", phrases: [
    "finance bill", "finance (no. 2) bill", "finance (no.2) bill", "budget resolution", "budget responsibility", "tax", "taxes", "taxation",
    "duty", "customs (tariff", "national insurance", "national insurance contributions (employer pensions contributions)", "non-domestic rating",
    "non domestic rating", "crown estate", "public authorities (fraud", "bank resolution", "carbon border adjustment",
    "chancellor of the exchequer", "vat", "visitor levy", "council tax increases" ] },
  { id: "work", name: "Employment and trade unions", phrases: [
    "employment", "employment rights", "employment tribunal", "employment tribunals", "trade union", "trade unions", "recognition and derecognition",
    "employers", "unemployment", "seasonal work" ] },
  { id: "welfare", name: "Benefits and pensions", phrases: [
    "universal credit", "personal independence payment", "two child limit", "child poverty", "winter fuel", "carer's allowance",
    "pension", "pensions", "pension schemes", "state pension age", "welfare" ] },
  { id: "health", name: "Health and social care", phrases: [
    "health bill", "mental health", "tobacco", "terminally ill adults", "medical", "medical devices", "medical training", "healthcare",
    "hospitals", "maternity", "puberty blockers", "social care", "adult social care" ] },
  { id: "education", name: "Education and children", phrases: [
    "schools", "school", "children's wellbeing", "children's school and wellbeing", "higher education", "apprenticeships", "student loans",
    "curriculum", "children from online harms" ] },
  { id: "housing", name: "Housing, planning and local government", phrases: [
    "renters' rights", "private rented sector", "social housing", "housing", "planning", "planning and infrastructure", "town and country planning",
    "devolution", "local government", "combined authorities", "high streets" ] },
  { id: "immigration", name: "Immigration and asylum", phrases: [
    "immigration", "asylum", "asylum seekers", "asylum accommodation", "border security", "illegal migrants" ] },
  { id: "justice", name: "Crime, policing and justice", phrases: [
    "crime", "policing", "sentencing", "victims", "courts", "criminal justice", "custodial periods", "public order", "jury trials",
    "early release of prisoners" ] },
  { id: "security", name: "Defence and national security", phrases: [
    "armed forces", "defence", "national security", "terrorism", "proscribed organisations", "diego garcia", "british indian ocean territory",
    "china spying" ] },
  { id: "environment", name: "Energy, climate and environment", phrases: [
    "energy", "great british energy", "electricity", "oil and gas", "rosebank", "carbon budget", "climate change", "climate change act",
    "greenhouse gas emissions", "clean heat", "contracts for difference", "onshore wind", "water (special measures)", "sewage",
    "deposit scheme", "biodiversity", "clean air" ] },
  { id: "farming", name: "Farming, food and rural affairs", phrases: [
    "farming", "farmers", "uk farming and inheritance tax", "agriculture", "plant health", "official controls", "rural communities", "animals", "pet animals" ] },
  { id: "transport", name: "Transport", phrases: [
    "railway", "railways", "bus services", "aviation", "civil aviation", "sustainable aviation fuel", "airport", "highways", "motor vehicles",
    "driving licences" ] },
  { id: "business", name: "Business, technology and media", phrases: [
    "product regulation", "steel industry", "industry and exports", "data (use and access)", "data use and access", "cyber security",
    "online safety", "enterprise act", "newspaper", "business and the economy", "family businesses", "hospitality sector", "retail goods",
    "radio equipment", "machinery", "bbc" ] },
  { id: "sport", name: "Sport and culture", phrases: [
    "football", "football governance", "sporting events", "royal albert hall" ] },
  { id: "europe", name: "Europe", phrases: [
    "european partnership", "uk-eu", "uk-eu customs union", "uk-eu cooperation and income tax policy", "european convention on human rights" ] },
  { id: "ni", name: "Northern Ireland", phrases: [
    "northern ireland troubles", "northern ireland poll", "windsor framework" ] },
  { id: "parliament", name: "Parliament, elections and procedure", phrases: [
    "house of lords", "hereditary peers", "representation of the people", "proportional representation", "public office (accountability)",
    "restoration and renewal", "palace of westminster", "privilege", "sit in private", "closure motion", "adjourn debate",
    "king's speech" ] },
];

export const plain = (s) =>
  String(s ?? "").replace(/[‘’]/g, "'").replace(/\s+/g, " ").trim().toLowerCase();

const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const RULES = TOPICS.flatMap((topic, order) =>
  topic.phrases.map((phrase) => ({
    topic,
    order,
    phrase,
    re: new RegExp(`(?<![a-z0-9])${escapeRe(phrase)}(?![a-z0-9])`),
  })),
).sort((a, b) => b.phrase.length - a.phrase.length || a.order - b.order);

/** The topic for a division title, and the phrase that put it there. */
export function classify(title) {
  const t = plain(title);
  const hit = RULES.find((r) => r.re.test(t));
  return hit ? { topic: hit.topic, phrase: hit.phrase } : { topic: OTHER, phrase: null };
}

export const topicById = (id) => (id === OTHER.id ? OTHER : TOPICS.find((t) => t.id === id));
