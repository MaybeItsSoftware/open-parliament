// Refreshes data/divisions.json: every Commons division since the July 2024
// election with its totals and how many of each party voted each way.
//
//   node webapp/scripts/update-divisions.mjs
//
// The API builds this list on demand and takes about 30 seconds, too slow for a
// page load. The site ships this copy and asks the API only for newer divisions,
// so an old copy still gives right answers, just more slowly.
import { writeFile } from "node:fs/promises";
import { packDivision, PARLIAMENT_START } from "../votes.js";

const url = `https://commonsvotes-api.parliament.uk/data/divisions.json/groupedbyparty?queryParameters.startDate=${PARLIAMENT_START}`;
const r = await fetch(url, { signal: AbortSignal.timeout(180_000), headers: { accept: "application/json" } });
if (!r.ok) throw new Error(`HTTP ${r.status}`);
const rows = (await r.json()).map(packDivision).sort((a, b) => a.date.localeCompare(b.date) || a.id - b.id);
if (rows.length < 600) throw new Error(`Only ${rows.length} divisions came back; keeping the old file.`);

// One division per line keeps the diffs readable.
const out = `{"source":${JSON.stringify(url)},"upTo":"${rows.at(-1).date.slice(0, 10)}","divisions":[\n${rows.map((d) => JSON.stringify(d)).join(",\n")}\n]}\n`;
await writeFile(new URL("../data/divisions.json", import.meta.url), out);
console.log(`${rows.length} divisions, up to ${rows.at(-1).date.slice(0, 10)}`);
