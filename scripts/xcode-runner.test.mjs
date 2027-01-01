import { readdirSync, readFileSync } from 'node:fs';
import { test } from 'node:test';
import assert from 'node:assert/strict';

// App Store Connect warned (ITMS-90725, Dec 2026) that iOS builds were made
// with the iOS 26.2 SDK; from April 2027 uploads need the iOS 27 SDK. GitHub's
// macos-15/macos-26 images stop at Xcode 26.x, and Xcode 27 is only on the
// `xcode-27` runner. Every workflow job that selects Xcode must run there and
// keep the SDK guard step, so a 26.x build can't slip back in.
const WORKFLOWS = new URL('../.github/workflows/', import.meta.url);

function xcodeJobs() {
  const jobs = [];
  for (const name of readdirSync(WORKFLOWS).filter((f) => /\.ya?ml$/.test(f))) {
    const text = readFileSync(new URL(name, WORKFLOWS), 'utf8');
    // Split into jobs on two-space-indented "  <id>:" lines under "jobs:".
    const body = text.slice(text.indexOf('\njobs:') + 1);
    const parts = body.split(/\n(?=  [A-Za-z0-9_-]+:\s*$)/m).slice(1);
    for (const job of parts) {
      if (!job.includes('setup-xcode')) continue;
      jobs.push({
        id: `${name}:${job.trim().split(':')[0]}`,
        runsOn: (job.match(/^\s{4}runs-on:\s*(\S+)/m) || [])[1],
        guarded: /xcrun --sdk iphoneos --show-sdk-version/.test(job)
          && /-lt 27/.test(job),
      });
    }
  }
  return jobs;
}

const jobs = xcodeJobs();

test('finds the Xcode jobs', () => {
  assert.ok(jobs.length > 0);
});

for (const job of jobs) {
  test(`${job.id} runs on xcode-27`, () => {
    assert.equal(job.runsOn, 'xcode-27');
  });
  test(`${job.id} keeps the iOS SDK >= 27 guard`, () => {
    assert.equal(job.guarded, true);
  });
}
