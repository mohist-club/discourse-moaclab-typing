// Pure helpers for the stats and leaderboard pages; kept free of DOM and
// network code so scripts/validate.mjs can test them.

export const STATS_DURATIONS = [15, 30, 60, 90];
export const RANKED_GROUP = "random";
export const RANKED_LANGUAGE = "zh";

export function avatarUrl(template, size = 48) {
  return template ? String(template).replace("{size}", String(size)) : "";
}

// The trend shows the duration the user last ran, so a first 15 s run is
// visible straight away instead of an empty 30 s chart.
export function preferredDuration(recentRuns, fallback = 30) {
  const latest = (recentRuns || [])[0];
  return latest && STATS_DURATIONS.includes(latest.duration) ? latest.duration : fallback;
}

// 15140 seconds -> { hours: 4, minutes: 12 }
export function splitDuration(seconds) {
  const total = Math.max(0, Math.round(Number(seconds) || 0));
  return { hours: Math.floor(total / 3600), minutes: Math.floor((total % 3600) / 60) };
}

export function heatLevel(runs) {
  if (!runs) return 0;
  if (runs <= 2) return 1;
  if (runs <= 5) return 2;
  if (runs <= 10) return 3;
  return 4;
}

// Week columns ending with the week that holds `today` (Monday first). Days
// after today stay empty so the grid never shows the future as "no practice".
export function calendarCells(calendar, today, weeks = 26) {
  const counts = new Map((calendar || []).map((day) => [day.date, day.runs]));
  const end = new Date(`${today}T00:00:00Z`);
  const weekday = (end.getUTCDay() + 6) % 7;
  const start = new Date(end);
  start.setUTCDate(end.getUTCDate() - weekday - (weeks - 1) * 7);
  const cells = [];
  for (let i = 0; i < weeks * 7; i++) {
    const day = new Date(start);
    day.setUTCDate(start.getUTCDate() + i);
    const date = day.toISOString().slice(0, 10);
    const future = day > end;
    const runs = future ? 0 : counts.get(date) || 0;
    cells.push({ date, runs, level: future ? -1 : heatLevel(runs) });
  }
  return cells;
}

// SVG coordinates for the WPM trend; y axis rounded out to tens.
export function trendPoints(values, { width = 840, height = 220, left = 40, top = 20, bottom = 20 } = {}) {
  const list = (values || []).map(Number).filter((value) => Number.isFinite(value));
  if (!list.length) return null;
  const min = Math.floor((Math.min(...list) - 5) / 10) * 10;
  const max = Math.ceil((Math.max(...list) + 5) / 10) * 10;
  const span = Math.max(10, max - min);
  const plotHeight = height - top - bottom;
  const x = (i) => (list.length === 1 ? (left + width) / 2 : left + (i * (width - left)) / (list.length - 1));
  const y = (value) => top + plotHeight - ((value - min) / span) * plotHeight;
  const points = list.map((value, i) => [Number(x(i).toFixed(1)), Number(y(value).toFixed(1))]);
  const line = points.map(([px, py]) => `${px},${py}`).join(" ");
  const base = top + plotHeight;
  const ticks = [0, 1, 2, 3].map((step) => {
    const value = min + (span * (3 - step)) / 3;
    return { value: Math.round(value), y: Number(y(value).toFixed(1)) };
  });
  const [lastX, lastY] = points[points.length - 1];
  return { line, area: `${points[0][0]},${base} ${line} ${lastX},${base}`, last: { x: lastX, y: lastY, value: list[list.length - 1] }, ticks };
}

export function rankedConfig({ group, language, hard }) {
  return group === RANKED_GROUP && language === RANKED_LANGUAGE && !hard;
}

// Which note the result card shows under the score.
// Guests submit too when the plugin allows it (guestRuns) and rank as one shared Guest.
export function resultNote({ enabled, loggedIn, guestRuns, config, response, failed }) {
  if (!enabled) return { kind: "none" };
  if (!loggedIn && !guestRuns) return { kind: "guest" };
  if (failed) return { kind: "failed" };
  if (!response) return { kind: "saving" };
  if (response.ranked && response.rank != null) return { kind: "ranked" };
  if (!rankedConfig(config)) return { kind: "unranked_mode" };
  if (response.flagged) return { kind: "flagged" };
  return { kind: "unranked_accuracy" };
}

// "+9" against the previous best, or null when this is the first best.
export function bestDelta(response) {
  if (!response?.best_updated || response.previous_best == null) return null;
  return Math.round((response.run.wpm - response.previous_best) * 100) / 100;
}

export function lastPage(total, pageSize) {
  return Math.max(1, Math.ceil((Number(total) || 0) / (pageSize || 50)));
}

// Per-second counters for one run: keys pressed, correct keys and wrong keys.
export function emptySamples(duration) {
  const length = Math.max(1, Math.round(Number(duration) || 0));
  return { keys: Array(length).fill(0), correct: Array(length).fill(0), errors: Array(length).fill(0) };
}

// Second of the run a key at `elapsedMs` belongs to; late keys count in the
// last second so the samples always add up to the keystrokes.
export function sampleIndex(elapsedMs, duration) {
  return Math.min(Math.max(0, Math.floor((Number(elapsedMs) || 0) / 1000)), Math.max(0, duration - 1));
}

// Same formula as the plugin (Monkeytype style): the coefficient of
// variation of per-second speed mapped onto 0..100. Even pace scores 100.
export function consistency(keys) {
  const list = (keys || []).map(Number);
  if (!list.length) return 0;
  const mean = list.reduce((sum, value) => sum + value, 0) / list.length;
  if (!mean) return 0;
  const variance = list.reduce((sum, value) => sum + (value - mean) ** 2, 0) / list.length;
  const cov = Math.sqrt(variance) / mean;
  return Math.round(100 * (1 - Math.tanh(cov + cov ** 3 / 3 + cov ** 5 / 5)) * 100) / 100;
}

export function rawWpm(keystrokes, seconds) {
  return seconds > 0 ? (Number(keystrokes) || 0) / 5 / (seconds / 60) : 0;
}

// SVG coordinates for the per-second chart on the result card. The WPM line
// is the running average (what the score converges to); the raw line is the
// per-second key rate, lightly smoothed; error marks sit above the WPM line.
export function runChart(samples, { width = 544, height = 150, left = 30, top = 10, bottom = 120 } = {}) {
  const keys = samples?.keys || [];
  const n = keys.length;
  if (!n) return null;
  let correctSoFar = 0;
  const wpmSeries = samples.correct.map((value, i) => {
    correctSoFar += value;
    return correctSoFar / 5 / ((i + 1) / 60);
  });
  const rawSeries = keys.map((_, i) => {
    const window = keys.slice(Math.max(0, i - 1), Math.min(n, i + 2));
    return (window.reduce((sum, value) => sum + value, 0) / window.length) * 12;
  });
  const peak = Math.max(60, ...wpmSeries, ...rawSeries);
  // Headroom so the lines never hug the top edge.
  const max = Math.ceil((peak * 1.05) / 30) * 30;
  const x = (i) => (n === 1 ? (left + width) / 2 : left + (i * (width - left)) / (n - 1));
  const y = (value) => bottom - (Math.min(value, max) / max) * (bottom - top);
  const line = (series) => series.map((value, i) => `${x(i).toFixed(1)},${y(value).toFixed(1)}`).join(" ");
  const errors = [];
  samples.errors.forEach((count, i) => {
    if (count > 0) errors.push({ x: Number(x(i).toFixed(1)), y: Number(Math.max(top + 4, y(wpmSeries[i]) - 10).toFixed(1)), count });
  });
  return {
    width,
    height,
    left,
    bottom,
    wpm: line(wpmSeries),
    raw: line(rawSeries),
    errors,
    ticks: [max, max / 2, 0].map((value) => ({ value: Math.round(value), y: Number(y(value).toFixed(1)) })),
  };
}
