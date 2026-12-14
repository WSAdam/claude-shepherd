// speed-tab-view.js - what FX.speedView sends the Speed tab (window.ccSpeed), for
// tests/speed-tab.test.js (2026-12-14, US-232). Two weeks of a weekly report, the headline core
// computes from it, one changelog marker per week, and a before/after report for the split view.
// "CBS <b>" carries markup on purpose: every project name must reach the page escaped.

function stats(units, open, total, wait, merged, wph, q) {
  return {
    units, open, buildMin: total == null ? null : total - 5, totalMin: total,
    mergeWaitMin: { median: wait, p75: wait == null ? null : wait * 2 },
    merged, waitHoursPerDay: wph,
    waits: { question: { n: q || 0, seconds: (q || 0) * 600 }, approval: { n: 0, seconds: 0 },
             merge: { n: 0, seconds: 0 }, batch: { n: 0, seconds: 0 } },
  };
}

const weekly = {
  rep: {
    mode: "weeks",
    order: ["2026-12-07", "2026-12-14"],
    periods: { "2026-12-07": { from: 1, to: 2, days: 7 }, "2026-12-14": { from: 2, to: 3, days: 0.4 } },
    all: { "2026-12-07": stats(13, 1, 84, 20, null, 5.9, 40), "2026-12-14": stats(7, 1, 25, 4, { grant: 3, click: 1 }, 1.5, 17) },
    projects: [
      { project: "CBS <b>", root: "/r/CBS",
        "2026-12-07": stats(12, 0, 90, 18, null, 3.1, 30), "2026-12-14": stats(6, 1, 24, 4, { grant: 3, click: 1 }, 1.4, 9) },
      { project: "Quiet", root: "/r/Quiet",
        "2026-12-07": stats(0, 0, null, null, null, 0.2, 1), "2026-12-14": stats(0, 0, null, null, null, 0, 0) },
    ],
  },
  headline: [
    { key: "landed", label: "units landed", cur: 6, last: 12, avg: 12, better: false,
      series: [{ k: "2026-12-07", v: 12 }, { k: "2026-12-14", v: 6 }] },
    { key: "cycle", label: "tab → merged, median", unit: "min", cur: 25, last: 84, avg: 84, better: true,
      series: [{ k: "2026-12-07", v: 84 }, { k: "2026-12-14", v: 25 }] },
    { key: "grant", label: "merged on your grant", unit: "%", cur: 75,
      series: [{ k: "2026-12-07" }, { k: "2026-12-14", v: 75 }] },
    { key: "waits", label: "waiting on you, h/day", unit: "h", cur: 1.5, last: 5.9, avg: 5.9, better: true,
      series: [{ k: "2026-12-07", v: 5.9 }, { k: "2026-12-14", v: 1.5 }] },
  ],
  biggest: "Biggest wait on you this week: questions in CBS <b>, 1.5 h (9)",
  markerWeeks: {
    "2026-12-07": [{ date: "2026-12-11", title: "Faster builds: a \"parallel\" suite" }],
    "2026-12-14": [{ date: "2026-12-14", title: "Capture fix" }],
  },
  roots: { "/r/CBS": "stack-cbs" },
  running: false,
};

const split = Object.assign({}, weekly, {
  split: {
    date: "2026-12-14",
    rep: {
      mode: "split", order: ["before", "after"],
      all: { before: stats(52, 0, 84, 20, null, 5.9, 400), after: stats(7, 1, 25, 4, { grant: 3, click: 1 }, 1.5, 17) },
      projects: [{ project: "CBS <b>", root: "/r/CBS",
        before: stats(31, 0, 91, 18, null, 3.1, 294), after: stats(6, 1, 24, 4, { grant: 3, click: 1 }, 1.4, 9) }],
    },
  },
});

module.exports = { weekly, split };
