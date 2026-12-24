# Open Parliament on the web

A light web companion to the app. No framework and no build step: plain HTML, CSS and ES modules, and one small serverless function.

- **Find your MP** by postcode (postcodes.io → Members API) or by name. Shareable: `#/?pc=WC1E6BT`.
- **MP page** with tabs: recent Commons votes, Hansard speeches, written questions (with answers), declared interests (grouped by Register category) and Early Day Motions.
- **Hansard search** filtered by keyword, member, date range and House. Shareable: `#/search?q=housing&member=Diane%20Abbott&from=2025-01-01`.
- **Glossary**: parliamentary terms explained, and tap-to-explain wherever they appear in titles and speeches.

## Run it locally

```bash
node webapp/dev-server.mjs     # http://localhost:5178
node --test webapp/test        # relay tests
```

## How data is fetched

Members, Commons Votes, Written Questions and postcodes.io send CORS headers, so the browser calls them directly. Hansard, Register of Interests, Early Day Motions, Bills and Lords Votes don't, so those go through `api/p.js`, a GET-only relay restricted to exactly those hosts (https only, no credentials or ports, 2 MB cap, cached for 15 minutes at the edge).

## Deploy

Not git-connected on purpose: pushing to `main` here cuts an app release and store deploy.

**Cloudflare Workers** (free): `cd webapp && npx wrangler@4.176.2 deploy`. `wrangler.jsonc` serves the static files, `worker.js` runs the relay and `_headers` sets the Content-Security-Policy. Attach the domain in the dashboard (Worker, Settings, Domains & Routes).

**Vercel** (current, project `open-parliament-web`, MaybeItsSoftware team): `cd webapp && vercel deploy --prod`. `vercel.json` sets the region and the same policy. Remove it once Cloudflare serves the site.

## Not yet

Lords votes, bills, petitions, constituency stats, follow + alerts. See the app for debates by sitting day, bills, councils and the live view.
