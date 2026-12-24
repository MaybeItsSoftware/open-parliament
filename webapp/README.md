# Open Parliament on the web

A light web companion to the app. No framework and no build step: plain HTML, CSS and ES modules, and one small serverless function.

- **Find your MP** by postcode (postcodes.io → Members API) or by name. Shareable: `#/?pc=WC1E6BT`.
- **MP page** with tabs:
  - **Votes**: every Commons division since July 2024, by topic, newest first, or only those where they differed from most of their party. Shareable: `#/mp/172/votes/immigration`.
  - **Speeches**: the full list grouped by debate, searchable. Shareable: `#/mp/172/speeches?q=housing`.
  - **Interests**: the whole register entry, with each payment under the job it came from.
  - **Written questions** (with answers) and **Early Day Motions**.
- **How voting records work** (`#/voting-records`): the topic rules and every division each one catches.
- **Hansard search** filtered by keyword, member, date range and House. Shareable: `#/search?q=housing&member=Diane%20Abbott&from=2025-01-01`.
- **Glossary**: parliamentary terms explained, and tap-to-explain wherever they appear in titles and speeches.

## Run it locally

```bash
node webapp/dev-server.mjs     # http://localhost:5178
node --test webapp/test/*.mjs  # tests, no network
```

## Voting records

`votes.js` and `topics.js` hold the logic, with no network or page code. The rules that keep it neutral:

- Topics come only from words in the official division title (`topics.js`). Add phrases there; the longest match wins.
- Never score an MP or say a vote was for or against a cause. Say what an Aye did in procedure, or nothing if the title doesn't show which way the question was put.
- Compare with the rest of the MP's party on that day, and never call a difference a rebellion: Parliament doesn't record free votes.
- If any page of an MP's votes fails to load, show an error. A gap must never look like an absence.

`data/divisions.json` holds each division's totals by party, because the API takes about 30 seconds to build that list. The page asks the API for anything newer. Refresh it now and then to keep that request small:

```bash
node webapp/scripts/update-divisions.mjs
```

## How data is fetched

Members, Commons Votes, Written Questions and postcodes.io send CORS headers, so the browser calls them directly. Hansard, Register of Interests, Early Day Motions, Bills and Lords Votes don't, so those go through `api/p.js`, a GET-only relay restricted to Parliament's API hosts (https only, no credentials or ports, 2 MB cap, cached for 15 minutes at the edge). Parliament's CDN sometimes serves a cached reply without its CORS header, so a blocked direct call is retried through the relay.

## Deploy

Not git-connected on purpose: pushing to `main` here cuts an app release and store deploy.

**Cloudflare Workers** (free): `cd webapp && npx wrangler@4.176.2 deploy`. `wrangler.jsonc` serves the static files, `worker.js` runs the relay and `_headers` sets the Content-Security-Policy. Attach the domain in the dashboard (Worker, Settings, Domains & Routes).

**Vercel** (current, project `open-parliament-web`, MaybeItsSoftware team): `cd webapp && vercel deploy --prod`. `vercel.json` sets the region and the same policy. Remove it once Cloudflare serves the site.

## Not yet

Lords votes, bills, petitions, constituency stats, follow + alerts. See the app for debates by sitting day, bills, councils and the live view.
