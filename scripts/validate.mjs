import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { build } from "esbuild";
import { compile } from "sass";
import { avatarUrl, bestDelta, calendarCells, consistency, emptySamples, lastPage, preferredDuration, rankedConfig, rawWpm, resultNote, runChart, sampleIndex, splitDuration, trendPoints } from "../javascripts/discourse/lib/moaclab-typing-board.js";
import words from "../javascripts/discourse/lib/moaclab-typing-words.js";
import { completedRowAt, overdriveActive, rollingWindow, speedMilestone, tokenIndexAtOffset, visibleRows, wordWindow } from "../javascripts/discourse/lib/moaclab-typing-layout.js";

assert.equal(visibleRows(568, 80, 16), 6);
assert.equal(visibleRows(350, 80, 16), 3);
assert.equal(visibleRows(80, 80, 16), 1);
assert.equal(visibleRows(0, 80, 16), 1);
assert.equal(visibleRows(2000, 80, 16), 6);
assert.equal(visibleRows(492, 72, 12), 6);
assert.equal(visibleRows(491, 72, 12), 5);
assert.equal(visibleRows(240, 72, 12), 3);
const lengths = Array(30).fill(5);
assert.deepEqual(wordWindow(lengths, 0, 4, 3), { start: 0, end: 12 });
assert.deepEqual(wordWindow(lengths, 71, 4, 3), { start: 0, end: 12 });
assert.deepEqual(wordWindow(lengths, 72, 4, 3), { start: 12, end: 24 });
assert.deepEqual(wordWindow(lengths, 71, 2, 2), { start: 8, end: 12 });
assert.deepEqual(wordWindow(lengths, 179, 4, 3), { start: 24, end: 30 });
assert.equal(speedMilestone(160, 2900), 0);
assert.equal(speedMilestone(89, 3000), 60);
assert.equal(speedMilestone(210, 4000), 180);
assert.equal(tokenIndexAtOffset([2, 4, 3], 0), 0);
assert.equal(tokenIndexAtOffset([2, 4, 3], 2), 0);
assert.equal(tokenIndexAtOffset([2, 4, 3], 3), 1);
assert.deepEqual(completedRowAt([2, 4, 3, 5], 7, 2), { start: 0, end: 2, key: "2:0:2" });
assert.deepEqual(completedRowAt([2, 4, 3, 5], 17, 2), { start: 2, end: 4, key: "2:2:4" });
assert.equal(completedRowAt([2, 4, 3, 5], 8, 2), null);
// 4 columns of 5-letter words: each row spans 24 characters including spaces.
assert.deepEqual(rollingWindow(lengths, 0, 4, 5), { currentRow: 0, firstRow: 0, hiddenRows: 0, start: 0, end: 20, needed: 20 });
assert.deepEqual(rollingWindow(lengths, 23, 4, 5), { currentRow: 0, firstRow: 0, hiddenRows: 0, start: 0, end: 20, needed: 20 });
assert.deepEqual(rollingWindow(lengths, 24, 4, 5), { currentRow: 1, firstRow: 0, hiddenRows: 1, start: 0, end: 24, needed: 24 });
assert.deepEqual(rollingWindow(lengths, 48, 4, 5), { currentRow: 2, firstRow: 1, hiddenRows: 1, start: 4, end: 28, needed: 28 });
assert.equal(rollingWindow(lengths, 48, 4, 5).end - rollingWindow(lengths, 48, 4, 5).start, 24);
assert.equal(overdriveActive(87, false), false);
assert.equal(overdriveActive(88, false), true);
assert.equal(overdriveActive(75, true), true);
assert.equal(overdriveActive(69, true), false);

assert.equal(avatarUrl("/user_avatar/x/wayne/{size}/1.png", 48), "/user_avatar/x/wayne/48/1.png");
assert.deepEqual(splitDuration(15140), { hours: 4, minutes: 12 });
const cells = calendarCells([{ date: "2026-12-02", runs: 3 }, { date: "2026-12-01", runs: 12 }], "2026-12-02", 26);
assert.equal(cells.length, 182);
assert.equal(cells.find((cell) => cell.date === "2026-12-02").level, 2);
assert.equal(cells.find((cell) => cell.date === "2026-12-01").level, 4);
assert.equal(cells[0].date, "2026-06-08");
assert.equal(cells.at(-1).level, -1);
const trend = trendPoints([98, 128]);
assert.equal(trend.last.value, 128);
assert.equal(trend.ticks[0].value, 140);
assert.equal(trend.ticks[3].value, 90);
assert.equal(trendPoints([]), null);
assert.equal(rankedConfig({ group: "random", language: "zh", hard: false }), true);
assert.equal(rankedConfig({ group: "basic", language: "zh", hard: false }), false);
const zh = { group: "random", language: "zh", hard: false };
assert.equal(resultNote({ enabled: false }).kind, "none");
assert.equal(resultNote({ enabled: true, loggedIn: false }).kind, "guest");
assert.equal(resultNote({ enabled: true, loggedIn: true, config: zh }).kind, "saving");
assert.equal(resultNote({ enabled: true, loggedIn: true, config: zh, failed: true }).kind, "failed");
assert.equal(resultNote({ enabled: true, loggedIn: true, config: zh, response: { ranked: true, rank: 3 } }).kind, "ranked");
assert.equal(resultNote({ enabled: true, loggedIn: false, guestRuns: true, config: zh }).kind, "saving");
assert.equal(resultNote({ enabled: true, loggedIn: false, guestRuns: true, config: zh, response: { ranked: true, rank: 2 } }).kind, "ranked");
assert.equal(preferredDuration([{ duration: 15 }, { duration: 30 }]), 15);
assert.equal(preferredDuration([], 30), 30);
assert.equal(resultNote({ enabled: true, loggedIn: true, config: { ...zh, hard: true }, response: { ranked: false } }).kind, "unranked_mode");
assert.equal(resultNote({ enabled: true, loggedIn: true, config: zh, response: { ranked: false, flagged: true } }).kind, "flagged");
assert.equal(resultNote({ enabled: true, loggedIn: true, config: zh, response: { ranked: false } }).kind, "unranked_accuracy");
assert.equal(bestDelta({ best_updated: true, previous_best: 119, run: { wpm: 128 } }), 9);
assert.equal(bestDelta({ best_updated: true, previous_best: null, run: { wpm: 128 } }), null);
assert.equal(lastPage(101, 50), 3);
assert.equal(lastPage(0, 50), 1);
// Matches the plugin spec: even pace is 100, alternating 5/15 keys is 50.1.
assert.equal(consistency(Array(30).fill(10)), 100);
assert.equal(consistency(Array.from({ length: 30 }, (_, i) => (i % 2 ? 15 : 5))), 50.1);
assert.equal(consistency(Array(30).fill(0)), 0);
assert.equal(rawWpm(320, 30), 128);
assert.equal(sampleIndex(0, 30), 0);
assert.equal(sampleIndex(1999, 30), 1);
assert.equal(sampleIndex(30050, 30), 29);
const samples = emptySamples(30);
assert.equal(samples.keys.length, 30);
samples.keys.fill(10);
samples.correct.fill(10);
samples.errors[8] = 1;
const chart = runChart(samples);
assert.equal(chart.wpm.split(" ").length, 30);
assert.equal(chart.raw.split(" ").length, 30);
assert.equal(chart.errors.length, 1);
assert.deepEqual(chart.ticks.map((tick) => tick.value), [150, 75, 0]);
assert.equal(chart.wpm.split(" ")[0], "30.0,32.0");
assert.equal(runChart(emptySamples(0)).wpm.split(" ").length, 1);

const about = JSON.parse(await readFile(new URL("../about.json", import.meta.url)));
assert.equal(about.component, true);
assert.equal(words.length, 3000);
assert.equal(new Set(words.map(([word]) => word)).size, words.length);
assert(words.every(([word, pinyin]) => word && /^[a-zv]+$/.test(pinyin)));

compile("common/common.scss");
await build({
  entryPoints: ["javascripts/discourse/api-initializers/moaclab-typing.gjs"],
  loader: { ".gjs": "js" },
  bundle: true,
  external: ["discourse/lib/api"],
  write: false,
});
console.log(`Moaclab Typing ${about.theme_version}: metadata, vocabulary, CSS and JavaScript checks passed.`);
