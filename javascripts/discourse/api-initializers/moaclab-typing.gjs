import { apiInitializer } from "discourse/lib/api";
import HSK_WORDS from "../lib/moaclab-typing-words";
import { completedRowAt, overdriveActive, rollingWindow, speedMilestone, tokenIndexAtOffset, visibleRows } from "../lib/moaclab-typing-layout";
import { avatarUrl, bestDelta, calendarCells, consistency, emptySamples, lastPage, preferredDuration, rawWpm, resultNote, runChart, sampleIndex, splitDuration, STATS_DURATIONS, trendPoints } from "../lib/moaclab-typing-board";

export default apiInitializer((api) => {
  const NS = "moaclab-typing";
  const I18N_NS = "moaclab_typing";
  const modalId = `${NS}-modal`;
  const themeSettings = typeof settings !== "undefined" ? settings : {};
  const setting = (name, fallback) => themeSettings[name] ?? fallback;
  const interpolate = (text, vars) => String(text ?? "").replace(/%\{(\w+)\}/g, (match, name) => (vars && name in vars ? String(vars[name]) : match));
  const t = (key, fallback, vars) => {
    try {
      // Theme translations live under theme_translations.<theme id>; themePrefix
      // (injected by Discourse into theme modules) builds that path.
      const path = typeof themePrefix === "function" ? themePrefix(`${I18N_NS}.${key}`) : `${I18N_NS}.${key}`;
      return interpolate(I18n.t(path, { defaultValue: interpolate(fallback, vars), ...vars }), vars);
    } catch {
      return interpolate(fallback, vars);
    }
  };
  // Stats and leaderboards need the discourse-moaclab-tools endpoints; without
  // them (setting off or older plugin) the component keeps its local-only mode.
  const siteSettings = api.container?.lookup?.("service:site-settings");
  const statsEnabled = () => Boolean(siteSettings?.moaclab_typing_stats_enabled);
  const currentUser = () => api.getCurrentUser?.() || null;
  // Plugin 1.11.0+: visitors who are not logged in play as one shared Guest.
  const guestRuns = () => statsEnabled() && siteSettings?.moaclab_typing_guest_runs_enabled === true;
  const canSubmit = () => statsEnabled() && Boolean(currentUser() || guestRuns());
  // Anonymous pages may be served without a CSRF meta tag; ask the session for one.
  let csrfToken = "";
  async function csrf() {
    csrfToken ||= document.querySelector('meta[name="csrf-token"]')?.content || api.container?.lookup?.("service:session")?.csrfToken || "";
    if (!csrfToken) {
      const json = await fetch("/session/csrf", { credentials: "same-origin", headers: { Accept: "application/json", "X-Requested-With": "XMLHttpRequest" } }).then((r) => r.json()).catch(() => ({}));
      csrfToken = json.csrf || "";
    }
    return csrfToken;
  }
  async function request(method, url, body) {
    const response = await fetch(url, {
      method,
      credentials: "same-origin",
      headers: {
        Accept: "application/json",
        "X-Requested-With": "XMLHttpRequest",
        ...(method === "GET" ? {} : { "X-CSRF-Token": await csrf() }),
        ...(body ? { "Content-Type": "application/json" } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    const json = await response.json().catch(() => ({}));
    if (!response.ok) throw Object.assign(new Error(json.error || String(response.status)), { status: response.status });
    return json;
  }
  const reducedMotion = () => Boolean(window.matchMedia?.("(prefers-reduced-motion: reduce)").matches);
  const comboMilestones = [10, 25, 50, 100, 150, 200, 300, 400, 500];
  // Energy meter, tuned like a rhythm game: every correct key adds a fixed
  // amount, a mistake takes a share away, and the meter drains when you stop.
  const POWER_GAIN = 1.95;
  const SUSTAIN_AT = 92;
  const SUSTAIN_PULSE_EVERY = 8;
  const OVERDRIVE_ON = 98;
  const OVERDRIVE_OFF = 84;
  const mistakePower = (power) => Math.max(0, power * .915 - .9);
  const backspacePower = (power) => Math.max(0, power * .88 - 2.4);
  const escape = (value) => String(value || "").replace(/[&<>"']/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[ch]));
  const iconPaths = {
    restart: '<path d="M20 11a8 8 0 1 1-2.34-5.66L20 8M20 3v5h-5"/>',
    clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    shuffle: '<path d="M3 6h3c4 0 4 12 8 12h7M18 15l3 3-3 3M3 18h3c1.5 0 2.5-1.4 3.5-3M14.5 9C15.5 7.4 16.5 6 18 6h3M18 3l3 3-3 3"/>',
    globe: '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.4 2.5 3.6 5.5 3.6 9S14.4 18.5 12 21M12 3C9.6 5.5 8.4 8.5 8.4 12S9.6 18.5 12 21"/>',
    bolt: '<path d="m13 2-8 12h7l-1 8 8-12h-7l1-8Z"/>',
    spark: '<path d="m12 3 1.2 3.8L17 8l-3.8 1.2L12 13l-1.2-3.8L7 8l3.8-1.2L12 3ZM18.5 14l.7 2.3 2.3.7-2.3.7-.7 2.3-.7-2.3-2.3-.7 2.3-.7.7-2.3ZM5 14l.8 2.2L8 17l-2.2.8L5 20l-.8-2.2L2 17l2.2-.8L5 14Z"/>',
    sound: '<path d="M5 10v4h3l4 3V7L8 10H5ZM16 9.5a4 4 0 0 1 0 5M18.5 7a7 7 0 0 1 0 10"/>',
    bump: '<path d="M4 15c3-8 5 4 8-4s5 4 8-4"/>',
    wave: '<path d="M3 12h3l2-6 4 12 3-9 2 3h4"/>',
    space: '<path d="M5 8v8h14V8M8 13h8"/>',
    keyboard: '<rect x="3" y="6" width="18" height="12" rx="2"/><path d="M7 10h.01M11 10h.01M15 10h.01M7 14h10"/>',
    chart: '<path d="M5 20V11M12 20V5M19 20v-6"/>',
    trophy: '<path d="M8 21h8M12 17v4M7 4h10v5a5 5 0 0 1-10 0z"/><path d="M7 6H4a3 3 0 0 0 3 4M17 6h3a3 3 0 0 1-3 4"/>',
    chevron: '<path d="m6 9 6 6 6-6"/>',
    sliders: '<path d="M4 7h10M18 7h2M4 17h4M12 17h8"/><circle cx="16" cy="7" r="2"/><circle cx="10" cy="17" r="2"/>',
  };
  const icon = (name) => `<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${iconPaths[name] || iconPaths.spark}</svg>`;
  const craftPairs = [
    ["机械", "jixie"], ["键盘", "jianpan"], ["轴体", "zhouti"],
    ["键帽", "jianmao"], ["手感", "shougan"], ["声音", "shengyin"],
    ["调音", "tiaoyin"], ["配列", "peilie"], ["固件", "gujian"],
    ["消音", "xiaoyin"], ["结构", "jiegou"], ["敲击", "qiaoji"],
    ["回弹", "huitan"], ["触发", "chufa"], ["定位板", "dingweiban"],
    ["电路板", "dianluban"], ["套件", "taojian"], ["卫星轴", "weixingzhou"],
  ];
  const pinyin = Object.fromEntries([...HSK_WORDS, ...craftPairs].map(([word, pronunciation]) => [word, pronunciation]));
  const allWords = HSK_WORDS.map(([word]) => word);
  const chineseGroups = {
    random: { label: "全部", words: allWords },
    basic: { label: "基础", words: HSK_WORDS.filter(([, , level]) => level <= 2).map(([word]) => word) },
    life: { label: "常用", words: HSK_WORDS.filter(([, , level]) => level <= 5).map(([word]) => word) },
    craft: { label: "键盘", words: craftPairs.map(([word]) => word) },
  };
  const englishWords = "thock switch keycap gasket firmware plate foam spacebar layout build quiet deep poppy type fast clean every press is tuned by hand".split(" ");
  const durations = String(setting("durations", "15|30|60|90")).split("|").map(Number).filter((n) => n > 0);
  const defaultDuration = Number(setting("default_duration", 30)) || durations[0] || 30;
  const rowCount = 5;
  const maxRows = 5;
  const getColumnCount = () => {
    const width = document.querySelector(`.${NS}-modal__text`)?.clientWidth || window.innerWidth;
    return width >= 960 ? 5 : width >= 720 ? 4 : width >= 520 ? 3 : 2;
  };
  const effectStorageKey = `${NS}:effects`;
  const flowBestKey = `${NS}:flow-best`;
  const readStorage = (key, fallback) => {
    try { return localStorage.getItem(key) ?? fallback; } catch { return fallback; }
  };
  const writeStorage = (key, value) => {
    try { localStorage.setItem(key, value); } catch { /* storage may be unavailable */ }
  };
  const loadEffects = () => {
    try {
      return { pinyinBump: true, awesomenessBoost: true, spaceFeedback: true, ...JSON.parse(readStorage(effectStorageKey, "{}")) };
    } catch {
      return { pinyinBump: true, awesomenessBoost: true, spaceFeedback: true };
    }
  };
  const languageName = () => (state.language === "zh" ? "中文" : "English");
  const state = { open: false, duration: defaultDuration, rows: rowCount, columns: getColumnCount(), group: "random", language: "zh", hard: false, tokens: [], target: "", display: "", pinyin: "", typed: "", running: false, finished: false, startedAt: 0, elapsed: 0, correct: 0, total: 0, muted: true, timer: null, audio: null, streak: 0, bestStreak: Number(readStorage(flowBestKey, "0")) || 0, flowPower: 0, lastInputAt: 0, cadence: 0, effects: loadEffects(), resizeFrame: null, mistakeTokens: new Set(), celebratedRows: new Set(), restartArmed: false, overdrive: false, cleanRows: 0, sustainHits: 0, runBestStreak: 0, tokenPromise: null, runSeq: 0, samples: emptySamples(defaultDuration), focus: false, focusPointer: null };
  let routeObserver = null;
  let reconcileFrame = null;
  let layoutObserver = null;
  let renderedTokens = null;
  let renderedWindow = "";
  let renderedTopRow = null;
  let reachedSpeed = 0;

  const isTypingRoute = () => {
    const url = new URL(window.location.href);
    return url.pathname === "/typing";
  };

  if (setting("show_sidebar_link", false)) {
    api.addCommunitySectionLink((BaseCommunitySectionLink) => class MoaclabTypingSectionLink extends BaseCommunitySectionLink {
      get name() { return "moaclab-typing"; }
      get href() { return "/typing"; }
      get currentWhen() { return "moaclab-typing"; }
      get title() { return t("open", "Typing"); }
      get text() { return t("open", "Typing"); }
      get prefixValue() { return "keyboard"; }
    });
  }

  const pickWords = (count) => {
    let pool = state.language === "en" ? englishWords : (chineseGroups[state.group] || chineseGroups.random).words.filter((word) => pinyin[word]);
    if (state.hard && state.language === "zh") pool = pool.filter((word) => pinyin[word].length >= 8);
    return Array.from({ length: count }, (_, i) => pool[(i * 7 + Math.floor(Math.random() * pool.length)) % pool.length]);
  };
  const targetFor = (words) => words.map((word) => state.language === "zh" ? pinyin[word] : word).join(" ");
  const randomText = () => {
    const selected = pickWords((rowCount + 1) * state.columns);
    const display = selected.join(" ");
    const pronunciation = state.language === "zh" ? targetFor(selected) : "";
    return { tokens: selected, target: targetFor(selected), display, pinyin: pronunciation };
  };
  // Rows keep coming: append words so the visible window never runs dry.
  const extendTokens = (count) => {
    const words = pickWords(count);
    state.tokens.push(...words);
    state.target += ` ${targetFor(words)}`;
    state.display += ` ${words.join(" ")}`;
    if (state.language === "zh") state.pinyin += ` ${targetFor(words)}`;
  };
  const bestKey = () => `${NS}:best:${state.duration}`;
  const best = () => Number(readStorage(bestKey(), "0")) || 0;
  const format = (n) => Math.max(0, Math.round(n));
  const wpm = () => {
    const minutes = Math.max(state.elapsed / 60000, 1 / 60);
    return format(state.correct / 5 / minutes);
  };
  const accuracy = () => state.total ? format((state.correct / state.total) * 100) : 100;
  const errorCount = () => Math.max(0, state.total - state.correct);

  function playClick() {
    if (state.muted) return;
    const AudioContext = window.AudioContext || window.webkitAudioContext;
    if (!AudioContext) return;
    if (!state.audio) state.audio = new AudioContext();
    const ctx = state.audio;
    if (ctx.state === "suspended") ctx.resume();
    const now = ctx.currentTime;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = "sine";
    osc.frequency.setValueAtTime(180, now);
    osc.frequency.exponentialRampToValueAtTime(75, now + 0.06);
    gain.gain.setValueAtTime(0.001, now);
    gain.gain.exponentialRampToValueAtTime(0.14, now + 0.004);
    gain.gain.exponentialRampToValueAtTime(0.001, now + 0.09);
    osc.connect(gain).connect(ctx.destination);
    osc.start(now);
    osc.stop(now + 0.1);
  }

  function renderText() {
    const root = document.getElementById(modalId);
    const el = root?.querySelector(`.${NS}-modal__text`);
    if (!el) return;
    root.style.setProperty("--typing-columns", String(state.columns));
    root.style.setProperty("--typing-rows", String(state.rows));
    let pronunciations = state.tokens.map((word) => state.language === "zh" ? (pinyin[word] || word) : word);
    let view = rollingWindow(pronunciations.map((word) => word.length), state.typed.length, state.columns, state.rows);
    if (state.tokens.length < view.needed + state.columns) {
      extendTokens(view.needed + state.columns * 2 - state.tokens.length);
      pronunciations = state.tokens.map((word) => state.language === "zh" ? (pinyin[word] || word) : word);
      view = rollingWindow(pronunciations.map((word) => word.length), state.typed.length, state.columns, state.rows);
    }
    const { start: first, end: last } = view;
    const topRow = view.firstRow + view.hiddenRows;
    const windowKey = `${first}:${last}:${state.language}:${state.columns}:${state.rows}`;
    const freshTokens = renderedTokens !== state.tokens;
    const rebuilt = freshTokens || renderedWindow !== windowKey;
    // A finished row slides up out of view; anything else (new run, resize) jumps.
    const slide = rebuilt && !freshTokens && renderedTopRow !== null && topRow === renderedTopRow + 1
      && renderedWindow.split(":").slice(2).join(":") === windowKey.split(":").slice(2).join(":") && !reducedMotion();
    let cursorShift = 0;
    if (rebuilt) {
      let cursor = 0;
      const words = state.tokens.map((word, wi) => {
        const py = pronunciations[wi];
        const start = cursor;
        cursor += py.length + 1;
        if (wi < first || wi >= last) return "";
        const chars = Array.from(py).map((ch, i) => `<span class="${NS}-modal__char" data-index="${start + i}">${escape(ch)}</span>`).join("");
        const lengthClass = py.length > 11 ? " is-long" : py.length > 8 ? " is-medium" : "";
        return `<span class="${NS}-modal__word${lengthClass}" data-token-index="${wi}" data-word-start="${start}" data-word-end="${start + py.length}" style="--typing-chars: ${py.length}"><span class="${NS}-modal__hanzi">${state.language === "zh" ? escape(word) : ""}</span><span class="${NS}-modal__pinyin">${chars}</span></span>`;
      }).join("");
      el.innerHTML = `<div class="${NS}-modal__lines">${words}</div>`;
      const lines = el.firstElementChild;
      const style = getComputedStyle(lines);
      const step = (parseFloat(style.gridAutoRows) || 72) + (parseFloat(style.rowGap) || 0);
      const settled = `translate3d(0, ${-view.hiddenRows * step}px, 0)`;
      if (slide) {
        // Start where the previous layout was, then glide up by one row.
        lines.style.transition = "none";
        lines.style.transform = `translate3d(0, ${-(view.hiddenRows - 1) * step}px, 0)`;
        lines.getBoundingClientRect();
        lines.style.transition = "";
        lines.style.transform = settled;
        cursorShift = -step;
        // Keys typed while the rows glide measure a moving target; settle the
        // cursor once the slide ends.
        const settle = (event) => {
          if (event.target !== lines) return;
          lines.removeEventListener("transitionend", settle);
          placeCursor();
        };
        lines.addEventListener("transitionend", settle);
      } else {
        lines.style.transform = settled;
      }
      renderedTokens = state.tokens;
      renderedWindow = windowKey;
      renderedTopRow = topRow;
    }
    // Keep character nodes alive so one keystroke does not cancel the previous impact.
    el.querySelectorAll("[data-index]").forEach((char) => {
      const index = Number(char.dataset.index);
      const status = index < state.typed.length ? (state.typed[index] === state.target[index] ? "is-done" : "is-wrong") : index === state.typed.length ? "is-current" : "";
      char.className = `${NS}-modal__char ${status}`;
    });
    el.querySelectorAll(`.${NS}-modal__word`).forEach((word) => {
      word.classList.toggle("is-active", state.typed.length >= Number(word.dataset.wordStart) && state.typed.length <= Number(word.dataset.wordEnd));
      // A letter typed where the separating space belongs has no glyph of its own; mark it after the word.
      const spaceInput = state.typed[Number(word.dataset.wordEnd)];
      word.classList.toggle("has-space-error", spaceInput !== undefined && spaceInput !== " ");
    });
    root.querySelector("[data-space-key]").classList.toggle("is-current", state.target[state.typed.length] === " ");
    placeCursor(rebuilt && !slide, cursorShift);
  }

  // One block cursor glides between letters (and across rows) instead of
  // jumping; the current letter is drawn on top of it in the page colour.
  function placeCursor(instant = false, shiftY = 0) {
    const root = document.getElementById(modalId);
    const cursor = root?.querySelector("[data-cursor]");
    const stage = root?.querySelector(`.${NS}-modal__stage`);
    if (!cursor || !stage) return;
    const index = state.typed.length;
    let box = root.querySelector(`[data-index="${index}"]`)?.getBoundingClientRect();
    if (!box) {
      // Waiting for a space: sit just after the word that was finished.
      const previous = root.querySelector(`[data-index="${index - 1}"]`)?.getBoundingClientRect();
      if (!previous) {
        cursor.dataset.ready = "false";
        return;
      }
      const width = Math.max(4, previous.width * .45);
      box = { left: previous.right + 2, top: previous.top, width, height: previous.height };
    }
    const stageBox = stage.getBoundingClientRect();
    cursor.classList.toggle("is-instant", instant || cursor.dataset.ready !== "true");
    cursor.style.setProperty("--cursor-x", `${box.left - stageBox.left}px`);
    cursor.style.setProperty("--cursor-y", `${box.top - stageBox.top + shiftY}px`);
    cursor.style.setProperty("--cursor-w", `${box.width}px`);
    cursor.style.setProperty("--cursor-h", `${box.height}px`);
    cursor.dataset.ready = "true";
    if (cursor.classList.contains("is-instant")) {
      cursor.getBoundingClientRect();
      requestAnimationFrame(() => cursor.classList.remove("is-instant"));
    }
  }

  // Short text that floats up from a point on the stage (combo milestones).
  function floatLabel(root, text, x, y, className) {
    const layer = root.querySelector("[data-impact-layer]");
    if (!layer) return;
    const label = document.createElement("b");
    label.className = `${NS}-modal__float-label ${className || ""}`;
    label.textContent = text;
    label.style.left = `${x}px`;
    label.style.top = `${y}px`;
    layer.appendChild(label);
    const animation = label.animate([
      { opacity: 0, transform: "translate(-50%, 0) scale(.6)" },
      { opacity: 1, transform: "translate(-50%, -8px) scale(1.12)", offset: .25 },
      { opacity: 0, transform: "translate(-50%, -22px) scale(1)" },
    ], { duration: 820, easing: "cubic-bezier(.22,1,.36,1)" });
    animation.finished.then(() => label.remove(), () => label.remove());
  }

  function renderFlow() {
    const root = document.getElementById(modalId);
    if (!root) return;
    const meter = root.querySelector("[data-flow-meter]");
    const track = root.querySelector("[data-flow-track]");
    root.querySelector("[data-flow]").textContent = `×${state.streak}`;
    root.querySelector("[data-flow-best]").textContent = `×${state.bestStreak}`;
    if (meter) meter.style.transform = `scaleX(${state.effects.awesomenessBoost ? state.flowPower / 100 : 0})`;
    if (track) {
      track.setAttribute("aria-valuenow", String(Math.round(state.flowPower)));
      track.setAttribute("aria-valuetext", `${Math.round(state.flowPower)}%`);
    }
    root.classList.toggle("is-flow-hot", state.effects.awesomenessBoost && state.flowPower >= 70);
    root.style.setProperty("--flow-glow", String(state.effects.awesomenessBoost ? state.flowPower / 100 : 0));
    root.style.setProperty("--flow-fill", `${state.effects.awesomenessBoost ? state.flowPower : 0}%`);
    const sustained = state.effects.awesomenessBoost && state.flowPower >= SUSTAIN_AT;
    root.classList.toggle("is-flow-sustain", sustained);
    if (!sustained) state.sustainHits = 0;
    const overdrive = state.effects.awesomenessBoost && overdriveActive(state.flowPower, state.overdrive, OVERDRIVE_ON, OVERDRIVE_OFF);
    if (overdrive !== state.overdrive) {
      state.overdrive = overdrive;
      root.classList.toggle("is-overdrive", overdrive);
      if (overdrive) burstOverdrive(root);
    }
    root.querySelectorAll("[data-effect]").forEach((button) => {
      const enabled = Boolean(state.effects[button.dataset.effect]);
      button.classList.toggle("is-active", enabled);
      button.setAttribute("aria-pressed", String(enabled));
    });
  }

  function burstOverdrive(root) {
    const status = root.querySelector("[data-batch-status]");
    if (status) {
      status.textContent = "";
      requestAnimationFrame(() => { status.textContent = t("overdrive", "Overdrive"); });
    }
    if (window.matchMedia?.("(prefers-reduced-motion: reduce)").matches) return;
    powerBurst(root);
    const track = root.querySelector("[data-flow-track]");
    const stage = root.querySelector(`.${NS}-modal__stage`);
    const layer = root.querySelector("[data-impact-layer]");
    track?.animate([
      { filter: "brightness(1)", transform: "scaleY(1)" },
      { filter: "brightness(1.9)", transform: "scaleY(2.4)", offset: .3 },
      { filter: "brightness(1)", transform: "scaleY(1)" },
    ], { duration: 520, easing: "cubic-bezier(.22,1,.36,1)" });
    if (!track || !stage || !layer) return;
    const trackBox = track.getBoundingClientRect();
    const stageBox = stage.getBoundingClientRect();
    const originX = trackBox.left - stageBox.left + trackBox.width * Math.min(1, state.flowPower / 100);
    const originY = trackBox.top - stageBox.top + trackBox.height / 2;
    [[-34, -26], [-12, -38], [14, -32], [36, -18], [-40, 10], [-18, 22], [20, 24], [42, 8]].forEach(([x, y], shardIndex) => {
      const shard = document.createElement("i");
      shard.className = `${NS}-modal__overdrive-shard`;
      shard.style.left = `${originX}px`;
      shard.style.top = `${originY}px`;
      layer.appendChild(shard);
      const rotate = Math.atan2(y, x) * 180 / Math.PI;
      const animation = shard.animate([
        { opacity: 1, transform: `rotate(${rotate}deg) translateX(0) scaleX(.6)` },
        { opacity: 0, transform: `rotate(${rotate}deg) translateX(${Math.hypot(x, y) * 1.6}px) scaleX(1.4)` },
      ], { duration: 460, delay: shardIndex * 12, easing: "cubic-bezier(.22,1,.36,1)" });
      animation.finished.then(() => shard.remove(), () => shard.remove());
    });
  }

  // A one-shot element in the impact layer, removed when its CSS animation is done.
  function impact(root, className, style, ms) {
    const layer = root.querySelector("[data-impact-layer]");
    if (!layer) return null;
    const el = document.createElement("span");
    el.className = className;
    Object.entries(style || {}).forEach(([key, value]) => el.style.setProperty(key, value));
    layer.appendChild(el);
    setTimeout(() => el.remove(), ms);
    return el;
  }

  // Light that runs along the meter and washes down over the words.
  function powerWave(root, big = false) {
    const rail = root.querySelector("[data-flow-rail]");
    const stage = root.querySelector(`.${NS}-modal__stage`);
    if (!rail || !stage) return;
    const top = rail.getBoundingClientRect().top - stage.getBoundingClientRect().top;
    impact(root, `${NS}-modal__wave${big ? " is-big" : ""}`, { "--wave-top": `${top}px` }, big ? 1250 : 980);
  }

  function quake(el) {
    if (!el) return;
    el.classList.remove("is-quake");
    void el.offsetWidth;
    el.classList.add("is-quake");
  }

  // Overdrive and runs of clean rows: a big wave, a slanted flash and beams
  // thrown from the meter across the stage; the live numbers jolt in turn.
  function powerBurst(root) {
    if (!state.effects.awesomenessBoost || reducedMotion()) return;
    quake(root.querySelector(`.${NS}-modal__live`));
    powerWave(root, true);
    impact(root, `${NS}-modal__flash`, null, 1000);
    const rail = root.querySelector("[data-flow-rail]");
    const stage = root.querySelector(`.${NS}-modal__stage`);
    const layer = root.querySelector("[data-impact-layer]");
    if (!rail || !stage || !layer) return;
    const stageBox = stage.getBoundingClientRect();
    const top = rail.getBoundingClientRect().top - stageBox.top;
    const width = stageBox.width;
    const height = Math.max(120, stageBox.height - top);
    [[-.42, .18, -8], [.36, .16, 8], [-.32, .34, 12], [.31, .35, -12], [-.1, .47, -4], [.12, .48, 4], [-.5, .07, -4], [.48, .08, 4], [-.44, .27, 10], [.42, .28, -10], [-.24, .42, 16], [.24, .42, -16]].forEach(([x, y, r], i) => {
      const beam = document.createElement("i");
      beam.className = `${NS}-modal__beam`;
      beam.style.left = "50%";
      beam.style.top = `${top}px`;
      layer.appendChild(beam);
      const animation = beam.animate([
        { opacity: 0, transform: `translate(0, 0) rotate(${r}deg) scaleX(.2)` },
        { opacity: 1, offset: .2 },
        { opacity: 0, transform: `translate(${x * width}px, ${y * height * 1.6}px) rotate(${r}deg) scaleX(1)` },
      ], { duration: 760, delay: i * 14, easing: "cubic-bezier(.2,.7,.2,1)", fill: "backwards" });
      animation.finished.then(() => beam.remove(), () => beam.remove());
    });
  }

  function setCleanChip(root, count) {
    const chip = root?.querySelector("[data-clean-chip]");
    if (!chip) return;
    if (!count || !state.effects.awesomenessBoost) {
      chip.classList.remove("is-on");
      return;
    }
    chip.textContent = count > 1 ? t("clean_rows", "%{count} clean rows", { count }) : t("perfect_row", "Perfect row");
    chip.classList.remove("is-on");
    void chip.offsetWidth;
    chip.classList.add("is-on");
  }

  // Where the filled part of the flow meter ends, in stage coordinates.
  function meterHead(root) {
    const rail = root.querySelector("[data-flow-rail]");
    const stage = root.querySelector(`.${NS}-modal__stage`);
    if (!rail || !stage) return null;
    const box = rail.getBoundingClientRect();
    const stageBox = stage.getBoundingClientRect();
    const fill = state.effects.awesomenessBoost ? Math.min(1, state.flowPower / 100) : 0;
    return { x: box.left - stageBox.left + box.width * fill, y: box.top - stageBox.top + box.height / 2, left: box.left - stageBox.left, width: box.width };
  }

  // Comet-like sparks thrown off the meter head; they stay in the band above the words.
  function meterSparks(root, count, spread) {
    const head = meterHead(root);
    const layer = root.querySelector("[data-impact-layer]");
    if (!head || !layer) return;
    for (let i = 0; i < count; i++) {
      const spark = document.createElement("i");
      spark.className = `${NS}-modal__meter-spark`;
      spark.style.left = `${head.x}px`;
      spark.style.top = `${head.y}px`;
      layer.appendChild(spark);
      const angle = Math.PI + (Math.random() - .5) * spread;
      const distance = 18 + Math.random() * (14 + state.flowPower * .35);
      const x = Math.cos(angle) * distance;
      const y = Math.sin(angle) * distance * .55 - 4;
      const animation = spark.animate([
        { opacity: 1, transform: `translate(-50%, -50%) rotate(${angle}rad) scaleX(1.4)` },
        { opacity: 0, transform: `translate(calc(-50% + ${x}px), calc(-50% + ${y}px)) rotate(${angle}rad) scaleX(.3)` },
      ], { duration: 260 + Math.random() * 160, easing: "cubic-bezier(.22,1,.36,1)" });
      animation.finished.then(() => spark.remove(), () => spark.remove());
    }
  }

  // A streak of light that runs along the filled part of the meter, from its
  // start to the head (word completed, perfect row).
  function meterSweep(root, strong = false) {
    const flare = root.querySelector("[data-space-wave]");
    const track = root.querySelector("[data-flow-track]");
    if (!flare || !track) return;
    const fill = state.effects.awesomenessBoost ? Math.min(1, state.flowPower / 100) : 1;
    const end = track.clientWidth * fill - flare.offsetWidth / 2;
    if (end <= 0) return;
    flare.animate([
      { opacity: 0, transform: `translateX(${-flare.offsetWidth}px)` },
      { opacity: strong ? 1 : .85, offset: .2 },
      { opacity: strong ? 1 : .85, offset: .8 },
      { opacity: 0, transform: `translateX(${end}px)` },
    ], { duration: Math.min(strong ? 640 : 460, 220 + end * .5), easing: "cubic-bezier(.45,0,.2,1)" });
  }

  function triggerKeystrokeFeedback({ index, char, correct }) {
    const root = document.getElementById(modalId);
    if (!root || reducedMotion()) return;
    const cursor = root.querySelector("[data-cursor]");
    const rail = root.querySelector("[data-flow-rail]");
    const headDot = root.querySelector("[data-meter-head]");

    // The word area stays calm: only the cursor reports a mistake.
    if (!correct) {
      cursor?.animate([
        { background: "var(--danger, #ed4956)", boxShadow: "0 0 10px color-mix(in srgb, var(--danger, #ed4956) 70%, transparent)" },
        {},
      ], { duration: 320, easing: "ease-out" });
      rail?.animate([
        { translate: "0 0", filter: "none" },
        { translate: "-3px 0", filter: "hue-rotate(160deg) saturate(2)", offset: .25 },
        { translate: "3px 0", offset: .55 },
        { translate: "0 0", filter: "none" },
      ], { duration: 240, easing: "cubic-bezier(.22,1,.36,1)" });
      return;
    }

    const isBurstBeat = state.streak >= 4 && state.streak % 4 === 0;
    if (state.effects.pinyinBump) {
      headDot?.animate([
        { scale: "1" },
        { scale: isBurstBeat ? "2.1" : "1.6", offset: .3 },
        { scale: "1" },
      ], { duration: isBurstBeat ? 260 : 180, easing: "cubic-bezier(.22,1,.36,1)" });
      meterSparks(root, isBurstBeat ? 7 : 2, isBurstBeat ? 1.6 : .9);
    }

    if (state.effects.awesomenessBoost) {
      root.querySelector("[data-flow-track]")?.animate([
        { transform: "scaleY(1)", filter: "brightness(1)" },
        { transform: `scaleY(${isBurstBeat ? 2.4 : 2.1})`, filter: "brightness(1.5) saturate(1.3)", offset: .35 },
        { transform: "scaleY(1)", filter: "brightness(1)" },
      ], { duration: 240, easing: "cubic-bezier(0.2, 0.8, 0.3, 1)" });
      quake(root.querySelector("[data-flow]"));
      if (state.flowPower >= SUSTAIN_AT) {
        state.sustainHits += 1;
        if (state.sustainHits % SUSTAIN_PULSE_EVERY === 0) powerWave(root);
      }
    }

    if (state.effects.awesomenessBoost && state.streak >= 4) {
      if (comboMilestones.includes(state.streak)) {
        const head = meterHead(root);
        // Keep the label clear of the SPACE key at the right end of the meter.
        if (head) floatLabel(root, `×${state.streak}`, Math.max(head.left + 24, Math.min(head.x, head.left + head.width - 120)), head.y - 18, state.streak >= 100 ? "is-big" : "");
        meterSparks(root, 12, Math.PI * 1.6);
      }
    }

    if (char === " ") {
      const spaceKey = root.querySelector("[data-space-key]");
      if (state.effects.spaceFeedback) {
        spaceKey?.animate([
          { transform: "translateY(0) scale(1)" },
          { transform: "translateY(-5px) scale(1.04)" },
          { transform: "translateY(2px) scale(.98)" },
          { transform: "translateY(0) scale(1)" },
        ], { duration: 220, easing: "cubic-bezier(0.22, 1, 0.36, 1)" });
      }
      // A cleanly finished word sends a pulse down the meter.
      const word = root.querySelector(`.${NS}-modal__word[data-word-end="${index}"]`);
      const clean = word && ![...word.querySelectorAll(`.${NS}-modal__char`)].some((ch) => !ch.classList.contains("is-done"));
      if (clean && (state.effects.spaceFeedback || state.effects.awesomenessBoost)) meterSweep(root);
    }
  }

  const remainingSeconds = () => Math.max(0, state.duration - Math.ceil(state.elapsed / 1000));

  // Focus mode: once typing starts everything but the words, cursor, meter and
  // countdown fades out (keeping its space, so nothing moves). Moving the
  // mouse or pressing Esc brings it back; the next key hides it again.
  function setFocus(active) {
    state.focus = active;
    state.focusPointer = null;
    document.getElementById(modalId)?.classList.toggle("is-focus", active);
  }

  function onPointerMove(event) {
    if (!state.focus) return;
    // Ignore the tiny jitter of a resting hand; a deliberate move shows the UI.
    if (!state.focusPointer) {
      state.focusPointer = { x: event.clientX, y: event.clientY };
      return;
    }
    if (Math.hypot(event.clientX - state.focusPointer.x, event.clientY - state.focusPointer.y) > 12) setFocus(false);
  }

  function renderStats() {
    const root = document.getElementById(modalId);
    if (!root) return;
    const countdown = root.querySelector("[data-countdown]");
    if (countdown) countdown.textContent = String(remainingSeconds());
    root.querySelector("[data-wpm]").textContent = String(wpm());
    root.querySelector("[data-accuracy]").textContent = `${accuracy()}%`;
    root.querySelector("[data-errors]").textContent = String(errorCount());
    root.querySelector("[data-time]").textContent = `${remainingSeconds()} ${t("seconds", "sec")}`;
    root.querySelector("[data-best]").textContent = best() ? `${best()} ${escape(t("wpm", "WPM"))}` : t("no_score", "No score yet");
    renderFlow();
  }

  function clearRestartShortcut() {
    state.restartArmed = false;
    document.getElementById(modalId)?.classList.remove("is-restart-armed");
  }

  function celebratePerfectRow(row) {
    const root = document.getElementById(modalId);
    if (!root) return;
    state.cleanRows += 1;
    setCleanChip(root, state.cleanRows);
    const status = root.querySelector("[data-batch-status]");
    status.textContent = "";
    requestAnimationFrame(() => { status.textContent = t("perfect_row", "Perfect row"); });
    if (!state.effects.awesomenessBoost || reducedMotion()) return;
    meterSweep(root, true);
    meterSparks(root, 10, Math.PI * 1.4);
    rowBand(root, row);
    if (state.cleanRows >= 2) {
      powerBurst(root);
    } else {
      quake(root.querySelector(`.${NS}-modal__live`));
      powerWave(root);
    }
  }

  // A band of light that runs across the words of a finished clean row.
  function rowBand(root, row) {
    const stage = root.querySelector(`.${NS}-modal__stage`);
    if (!stage || !row) return;
    const words = [...root.querySelectorAll(`.${NS}-modal__word[data-token-index]`)].filter((word) => {
      const index = Number(word.dataset.tokenIndex);
      return index >= row.start && index < row.end;
    });
    if (!words.length) return;
    const stageBox = stage.getBoundingClientRect();
    const first = words[0].getBoundingClientRect();
    const last = words[words.length - 1].getBoundingClientRect();
    const band = impact(root, `${NS}-modal__row-band`, {
      left: `${first.left - stageBox.left - 8}px`,
      top: `${first.top - stageBox.top - 4}px`,
      width: `${last.right - first.left + 16}px`,
      height: `${first.height + 8}px`,
    }, 800);
    band?.animate([
      { backgroundPosition: "-60% 0", boxShadow: "inset 0 0 0 1.5px rgb(253 191 77 / 70%)" },
      { backgroundPosition: "160% 0", boxShadow: "inset 0 0 0 1.5px rgb(253 191 77 / 0%)" },
    ], { duration: 700, easing: "cubic-bezier(.3,.7,.2,1)", fill: "forwards" });
  }

  function reset() {
    clearInterval(state.timer);
    clearRestartShortcut();
    reachedSpeed = 0;
    const generated = randomText();
    state.tokens = generated.tokens;
    state.target = generated.target;
    state.display = generated.display;
    state.pinyin = generated.pinyin;
    state.typed = "";
    state.running = false;
    state.finished = false;
    state.startedAt = 0;
    state.elapsed = 0;
    state.correct = 0;
    state.total = 0;
    state.streak = 0;
    state.flowPower = 0;
    state.overdrive = false;
    state.cleanRows = 0;
    state.sustainHits = 0;
    document.getElementById(modalId)?.classList.remove("is-overdrive", "is-flow-sustain");
    setCleanChip(document.getElementById(modalId), 0);
    state.lastInputAt = 0;
    state.cadence = 0;
    state.mistakeTokens.clear();
    state.celebratedRows.clear();
    state.runBestStreak = 0;
    state.tokenPromise = null;
    state.runSeq += 1;
    state.samples = emptySamples(state.duration);
    setFocus(false);
    renderText();
    renderStats();
    const root = document.getElementById(modalId);
    if (root) {
      const result = root.querySelector("[data-result]");
      result.dataset.open = "false";
      result.hidden = true;
      root.classList.remove("is-finished");
      root.querySelectorAll("[data-restart-label]").forEach((label) => { label.textContent = t("restart", "Reset"); });
      root.querySelector("[data-batch-status]").textContent = "";
    }
  }

  function finish() {
    clearInterval(state.timer);
    state.running = false;
    state.finished = true;
    state.elapsed = Math.min(state.elapsed, state.duration * 1000);
    const score = wpm();
    if (score > best()) writeStorage(bestKey(), String(score));
    const root = document.getElementById(modalId);
    if (!root) return;
    const result = root.querySelector("[data-result]");
    setFocus(false);
    closeSettingPanels();
    renderStats();
    const groupName = state.language === "en" ? "English" : t(`group_${state.group}`, (chineseGroups[state.group] || chineseGroups.random).label);
    result.querySelector("[data-final-context]").textContent = t("result_context", "Run complete · %{duration} s · %{group}", { duration: state.duration, group: groupName });
    result.querySelector("[data-final-wpm]").textContent = String(score);
    result.querySelector("[data-final-accuracy]").textContent = `${accuracy()}%`;
    result.querySelector("[data-final-raw]").textContent = String(format(rawWpm(state.total, state.duration)));
    result.querySelector("[data-final-consistency]").textContent = state.total ? `${Math.round(consistency(state.samples.keys))}%` : "—";
    result.querySelector("[data-final-errors]").textContent = t("chart_errors", "%{count} errors", { count: errorCount() });
    result.querySelector("[data-final-best]").textContent = best() ? t("result_local_best", "Best %{wpm} WPM", { wpm: best() }) : "";
    result.querySelector("[data-final-combo]").textContent = `×${state.runBestStreak}`;
    renderRunChart(result.querySelector("[data-final-chart]"));
    result.hidden = false;
    root.classList.add("is-finished");
    requestAnimationFrame(() => { result.dataset.open = "true"; });
    root.querySelectorAll("[data-restart-label]").forEach((label) => { label.textContent = t("next", "Next run"); });
    root.querySelector("[data-start]")?.focus({ preventScroll: true });
    submitRun();
  }

  function renderRunChart(svg) {
    if (!svg) return;
    const chart = runChart(state.samples, { width: 880, height: 170, left: 30, top: 10, bottom: 140 });
    if (!chart) {
      svg.innerHTML = "";
      return;
    }
    svg.setAttribute("aria-label", t("chart_label", "Speed per second: WPM %{wpm}, raw %{raw}, %{errors} errors", { wpm: wpm(), raw: format(rawWpm(state.total, state.duration)), errors: errorCount() }));
    const grid = chart.ticks.map((tick) => `<line x1="${chart.left}" x2="${chart.width}" y1="${tick.y}" y2="${tick.y}"></line><text x="0" y="${tick.y + 4}">${tick.value}</text>`).join("");
    const marks = chart.errors.map((mark) => `<path d="M${mark.x - 4} ${mark.y - 4}l8 8M${mark.x - 4} ${mark.y + 4}l8-8"></path>`).join("");
    svg.innerHTML = `<g class="${NS}-chart__grid">${grid}<text x="${chart.left}" y="${chart.height - 4}">1</text><text x="${chart.width}" y="${chart.height - 4}" text-anchor="end">${escape(t("seconds_label", "%{duration} s", { duration: state.duration }))}</text></g><polyline class="${NS}-chart__raw" points="${chart.raw}"></polyline><polyline class="${NS}-chart__wpm" points="${chart.wpm}"></polyline><g class="${NS}-chart__errors">${marks}</g>`;
  }

  // --- saving runs ---------------------------------------------------------

  const runConfig = () => ({ group: state.group, language: state.language, hard: state.hard });

  async function submitRun() {
    const seq = state.runSeq;
    const context = { enabled: statsEnabled(), loggedIn: Boolean(currentUser()), guestRuns: guestRuns(), config: runConfig() };
    renderResultNote(resultNote(context));
    if (!canSubmit()) return;
    try {
      const token = await state.tokenPromise;
      if (!token) throw new Error("token");
      const response = await request("POST", "/moaclab-typing/runs", {
        token,
        duration: state.duration,
        wordlist: state.group,
        language: state.language,
        hard: state.hard,
        correct_chars: state.correct,
        keystrokes: state.total,
        best_streak: state.runBestStreak,
        samples: state.samples.keys,
      });
      if (seq === state.runSeq) renderResultNote(resultNote({ ...context, response }), response);
    } catch {
      if (seq === state.runSeq) renderResultNote({ kind: "failed" });
    }
  }

  function renderResultNote(note, response) {
    const box = document.getElementById(modalId)?.querySelector("[data-result-note]");
    if (!box) return;
    box.hidden = note.kind === "none";
    box.dataset.kind = note.kind;
    const statsLink = currentUser()
      ? `<a class="${NS}-modal__note-link" href="/typing/stats">${escape(t("tab_stats", "My stats"))}</a>`
      : `<a class="${NS}-modal__note-link" href="/login">${escape(t("guest_login_rank", "Log in to rank under your name"))}</a>`;
    if (note.kind === "guest") {
      box.innerHTML = `<b>${escape(t("guest_title", "Log in to save runs and join the leaderboard"))}</b><span>${escape(t("guest_body", "Your stats and rank are kept with your account."))}</span><span class="${NS}-modal__note-actions"><a class="${NS}-modal__note-button" href="/login">${escape(t("guest_login", "Log in"))}</a><a class="${NS}-modal__note-link" href="/signup">${escape(t("guest_signup", "Sign up"))}</a></span>`;
    } else if (note.kind === "saving") {
      box.innerHTML = `<span>${escape(t("saving", "Saving your run…"))}</span>`;
    } else if (note.kind === "failed") {
      box.innerHTML = `<span>${escape(t("save_failed", "This run could not be saved. Check your connection and try another run."))}</span>`;
    } else if (note.kind === "ranked") {
      const delta = bestDelta(response);
      const badge = response.best_updated
        ? `<em>${escape(delta == null ? t("first_best", "First record for this duration") : t("new_best", "New personal best +%{delta}", { delta }))}</em>`
        : "";
      const move = response.rank_delta > 0 ? `<i>↑ ${response.rank_delta}</i>` : response.rank_delta == null ? `<i>${escape(t("rank_new", "New"))}</i>` : "";
      const gap = response.rank === 1
        ? t("rank_top", "You are first")
        : response.gap_to_next != null ? t("rank_gap", "%{gap} WPM more passes #%{rank}", { gap: response.gap_to_next, rank: response.rank - 1 }) : "";
      const label = currentUser() ? t("rank_label", "%{duration}s leaderboard", { duration: state.duration }) : t("rank_label_guest", "%{duration}s leaderboard · as Guest", { duration: state.duration });
      box.innerHTML = `${badge}<a class="${NS}-modal__note-rank" href="/typing/leaderboard"><small>${escape(label)}</small><strong>${escape(t("rank_value", "#%{rank}", { rank: response.rank }))} ${move}</strong><small>${escape(gap)}</small></a>${statsLink}`;
    } else {
      const text = note.kind === "unranked_mode"
        ? t("unranked_mode", "Only the full Chinese word list without hard mode is ranked. This run is in your stats.")
        : note.kind === "flagged"
          ? t("flagged", "This run is outside the usual range and is waiting for review.")
          : t("unranked_accuracy", "Accuracy is below the leaderboard minimum. This run is in your stats.");
      box.innerHTML = `<span>${escape(text)}</span>${statsLink}`;
    }
  }

  function startClock() {
    if (state.running) return;
    state.running = true;
    state.startedAt = Date.now();
    if (canSubmit()) {
      state.tokenPromise = request("POST", "/moaclab-typing/runs/start").then((json) => json.token, () => null);
    }
    state.timer = setInterval(() => {
      state.elapsed = Date.now() - state.startedAt;
      const idleFor = state.lastInputAt ? performance.now() - state.lastInputAt : 0;
      if (idleFor > 220) {
        state.flowPower = Math.max(0, state.flowPower - (idleFor > 850 ? 3.2 : 1.6));
        if (idleFor > 1200) state.streak = 0;
      }
      renderStats();
      if (state.elapsed >= state.duration * 1000) finish();
    }, 100);
  }

  function processInput(chars) {
    if (!chars || state.finished) return;
    startClock();
    if (!state.focus) setFocus(true);
    const feedback = [];
    const completedRows = [];
    const lengths = state.tokens.map((word) => (state.language === "zh" ? (pinyin[word] || word) : word).length);
    for (const rawChar of chars) {
      if (state.typed.length >= state.target.length) break;
      const inputAt = performance.now();
      const interval = state.lastInputAt ? inputAt - state.lastInputAt : 0;
      if (interval) state.cadence = state.cadence ? state.cadence * .72 + interval * .28 : interval;
      const char = rawChar.toLowerCase();
      const index = state.typed.length;
      const expected = state.target[index];
      const correct = char === expected;
      state.total += 1;
      const second = sampleIndex(Date.now() - state.startedAt, state.duration);
      state.samples.keys[second] += 1;
      state.samples[correct ? "correct" : "errors"][second] += 1;
      if (correct) {
        state.correct += 1;
        state.streak += 1;
        state.runBestStreak = Math.max(state.runBestStreak, state.streak);
        state.flowPower = Math.min(100, state.flowPower + POWER_GAIN);
        if (state.streak > state.bestStreak) {
          state.bestStreak = state.streak;
          writeStorage(flowBestKey, String(state.bestStreak));
        }
      } else {
        state.mistakeTokens.add(tokenIndexAtOffset(lengths, index));
        state.streak = 0;
        state.flowPower = mistakePower(state.flowPower);
        if (state.cleanRows) {
          state.cleanRows = 0;
          setCleanChip(document.getElementById(modalId), 0);
        }
      }
      state.lastInputAt = inputAt;
      feedback.push({ index, char, correct });
      playClick();
      // Wrong keys are accepted and marked; Backspace corrects them.
      state.typed += char;
      const row = correct ? completedRowAt(lengths, state.typed.length, state.columns) : null;
      const rowHasMistake = row && [...state.mistakeTokens].some((token) => token >= row.start && token < row.end);
      if (row && !rowHasMistake && !state.celebratedRows.has(row.key)) {
        state.celebratedRows.add(row.key);
        completedRows.push(row);
      }
    }
    renderText();
    renderStats();
    feedback.forEach(triggerKeystrokeFeedback);
    completedRows.forEach((row) => celebratePerfectRow(row));
    const milestone = speedMilestone(wpm(), state.elapsed);
    if (milestone > reachedSpeed) {
      reachedSpeed = milestone;
      const root = document.getElementById(modalId);
      if (state.effects.awesomenessBoost && !window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
        root?.querySelector("[data-wpm]")?.animate([
          { transform: "scale(1)", color: "var(--typing-ink)" },
          { transform: "scale(1.16)", color: "var(--typing-accent)", offset: .35 },
          { transform: "scale(1)", color: "var(--typing-ink)" },
        ], { duration: 450, easing: "cubic-bezier(.22,1,.36,1)" });
      }
    }
  }

  function onResize() {
    cancelAnimationFrame(state.resizeFrame);
    state.resizeFrame = requestAnimationFrame(() => {
      if (!state.open) return;
      const root = document.getElementById(modalId);
      if (!root) return;
      const viewport = window.visualViewport;
      const viewportHeight = viewport?.height || window.innerHeight;
      const available = Math.max(0, viewportHeight - Math.max(0, root.getBoundingClientRect().top + window.scrollY));
      root.style.setProperty("--typing-available-height", `${available}px`);
      // The result replaces the words; keep the row count until the next run.
      if (state.finished) return;
      const text = root.querySelector(`.${NS}-modal__text`);
      const style = getComputedStyle(text);
      const word = root.querySelector(`.${NS}-modal__word`);
      // Size the word grid from what is left of the viewport once the tabs,
      // settings, live stats and footer have their place.
      const rootStyle = getComputedStyle(root);
      const children = [...root.children].filter((child) => child.offsetParent !== null || getComputedStyle(child).position === "fixed");
      let used = (parseFloat(rootStyle.paddingTop) || 0) + (parseFloat(rootStyle.paddingBottom) || 0) + (parseFloat(rootStyle.rowGap) || 0) * Math.max(0, children.length - 1);
      children.forEach((child) => {
        const childStyle = getComputedStyle(child);
        used += child.offsetHeight + (parseFloat(childStyle.marginTop) || 0) + (parseFloat(childStyle.marginBottom) || 0);
      });
      const chrome = used - text.offsetHeight;
      const lineStyle = getComputedStyle(text.firstElementChild || text);
      const nextRows = Math.min(maxRows, visibleRows(available - chrome - (parseFloat(style.paddingTop) || 0) - (parseFloat(style.paddingBottom) || 0), word?.offsetHeight || 80, parseFloat(lineStyle.rowGap) || 0));
      const nextColumns = getColumnCount();
      if (nextColumns === state.columns && nextRows === state.rows) {
        placeCursor(true);
        return;
      }
      state.columns = nextColumns;
      state.rows = nextRows;
      // Reflow the current batch without discarding an in-progress result.
      if (state.running || state.typed.length || state.finished) renderText();
      else reset();
    });
  }

  function onKeyDown(event) {
    if (!state.open || event.metaKey || event.ctrlKey || event.altKey) return;
    const root = document.getElementById(modalId);
    const interactiveTarget = event.target.closest?.("button, a, input, select, textarea");
    if (event.key === "Tab" && !event.shiftKey && !interactiveTarget) {
      event.preventDefault();
      closeSettingPanels();
      state.restartArmed = true;
      root?.classList.add("is-restart-armed");
      root?.querySelector("[data-start]")?.focus({ preventScroll: true });
      return;
    }
    if (event.key === "Enter" && state.restartArmed) {
      event.preventDefault();
      reset();
      root?.querySelector(`.${NS}-modal__text`)?.focus({ preventScroll: true });
      return;
    }
    if (event.key === "Escape") {
      event.preventDefault();
      if (state.focus) {
        setFocus(false);
        return;
      }
      clearRestartShortcut();
      if (closeSettingPanels()) document.querySelector(`.${NS}-modal__text`)?.focus({ preventScroll: true });
      else close();
      return;
    }
    if (state.finished) return;
    if (interactiveTarget) return;
    if (event.code === "Backspace" || event.key === "Backspace") {
      event.preventDefault();
      state.typed = state.typed.slice(0, -1);
      state.streak = 0;
      state.flowPower = backspacePower(state.flowPower);
      renderText();
      renderStats();
      return;
    }
    let character = event.key;
    if (state.language === "zh") {
      const physicalLetter = /^Key([A-Z])$/.exec(event.code);
      character = physicalLetter ? physicalLetter[1].toLowerCase() : event.code === "Space" ? " " : "";
    }
    if (character.length !== 1) return;
    event.preventDefault();
    processInput(character);
  }

  function closeSettingPanels() {
    const root = document.getElementById(modalId);
    if (!root) return false;
    const openPanels = [...root.querySelectorAll("[data-settings-panel][data-open='true']")];
    if (!openPanels.length) return false;
    openPanels.forEach((panel) => {
      panel.dataset.open = "false";
      window.setTimeout(() => { if (panel.dataset.open !== "true") panel.hidden = true; }, 120);
    });
    root.querySelectorAll("[data-panel-toggle]").forEach((button) => button.setAttribute("aria-expanded", "false"));
    return true;
  }

  function toggleSettingPanel(name, trigger) {
    const root = document.getElementById(modalId);
    const panel = root?.querySelector(`[data-settings-panel="${name}"]`);
    if (!root || !panel) return;
    const shouldOpen = panel.hidden || panel.dataset.open !== "true";
    closeSettingPanels();
    if (!shouldOpen) return;
    panel.hidden = false;
    panel.dataset.open = "false";
    requestAnimationFrame(() => { panel.dataset.open = "true"; });
    trigger.setAttribute("aria-expanded", "true");
  }

  function modalHtml() {
    const segments = durations.map((duration) => `<button type="button" class="${NS}-modal__segment${duration === state.duration ? " is-active" : ""}" data-duration="${duration}" aria-pressed="${duration === state.duration}">${escape(t("seconds_label", "%{duration} s", { duration }))}</button>`).join("");
    const groups = Object.entries(chineseGroups).map(([id, group]) => `<button type="button" class="${NS}-modal__choice${state.group === id ? " is-active" : ""}" data-group="${id}">${icon("shuffle")}<span>${escape(t(`group_${id}`, group.label))}</span></button>`).join("");
    const effects = [
      ["pinyinBump", "bump", "effect_bump", "Keystroke sparks", "effect_bump_description", "Meter head flashes and throws sparks on each correct key"],
      ["awesomenessBoost", "wave", "effect_flow", "Flow boost", "effect_flow_description", "Meter glow, combo counts, perfect rows and overdrive"],
      ["spaceFeedback", "space", "effect_space", "Space feedback", "effect_space_description", "Space key lift and a meter pulse after each word"],
    ].map(([id, iconName, labelKey, labelFallback, descriptionKey, descriptionFallback]) => `<button type="button" class="${NS}-modal__effect-choice${state.effects[id] ? " is-active" : ""}" data-effect="${id}" aria-pressed="${state.effects[id]}">${icon(iconName)}<span><b>${escape(t(labelKey, labelFallback))}</b><small>${escape(t(descriptionKey, descriptionFallback))}</small></span><i aria-hidden="true"></i></button>`).join("");
    const activeGroup = chineseGroups[state.group] || chineseGroups.random;
    const settingsLabel = escape(t("settings_label", "Typing settings"));
    const soundLabel = escape(t(state.muted ? "sound_off" : "sound_on", state.muted ? "Sound off" : "Sound on"));
    return `<section id="${modalId}" class="${NS}-modal" aria-label="${escape(t("title", "Typing Lab"))}">
      ${tabsHtml("practice")}<div class="${NS}-modal__controls"><div class="${NS}-modal__settings" role="toolbar" aria-label="${settingsLabel}">
      <div class="${NS}-modal__segmented" role="group" aria-label="${escape(t("time_label", "Time"))}">${segments}</div>
      <span class="${NS}-modal__settings-divider" aria-hidden="true"></span>
      <button type="button" class="${NS}-modal__text-button" data-panel-toggle="mode" aria-controls="${modalId}-mode-panel" aria-expanded="false"><span>${escape(t("wordlist_prefix", "Words: "))}<span data-current-group>${escape(t(`group_${state.group}`, activeGroup.label))}</span></span>${icon("chevron")}</button>
      <button type="button" class="${NS}-modal__text-button" data-panel-toggle="language" aria-label="${escape(t("language_label", "Language"))}" aria-controls="${modalId}-language-panel" aria-expanded="false"><span data-current-language>${languageName()}</span>${icon("chevron")}</button>
      <button type="button" class="${NS}-modal__text-button${state.hard ? " is-active" : ""}" data-hard="true" aria-pressed="${state.hard}">${escape(t("hard", "Hard"))}</button>
      <span class="${NS}-modal__settings-spacer" aria-hidden="true"></span>
      <button type="button" class="${NS}-modal__icon-button${state.muted ? " is-muted" : " is-active"}" data-sound data-tooltip="${soundLabel}" aria-label="${soundLabel}" aria-pressed="${!state.muted}">${icon("sound")}</button>
      <button type="button" class="${NS}-modal__icon-button" data-panel-toggle="effects" data-tooltip="${escape(t("effects_label", "Effects"))}" aria-label="${escape(t("effects_label", "Effects"))}" aria-controls="${modalId}-effects-panel" aria-expanded="false">${icon("sliders")}</button>
      </div>
      <div id="${modalId}-mode-panel" class="${NS}-modal__settings-panel" data-settings-panel="mode" data-open="false" hidden><strong>${escape(t("mode_label", "Mode"))}</strong><div class="${NS}-modal__choice-grid">${groups}</div></div>
      <div id="${modalId}-language-panel" class="${NS}-modal__settings-panel" data-settings-panel="language" data-open="false" hidden><strong>${escape(t("language_label", "Language"))}</strong><div class="${NS}-modal__choice-grid"><button type="button" class="${NS}-modal__choice${state.language === "zh" ? " is-active" : ""}" data-language="zh">${icon("globe")}<span>中文</span></button><button type="button" class="${NS}-modal__choice${state.language === "en" ? " is-active" : ""}" data-language="en">${icon("globe")}<span>English</span></button></div></div>
      <div id="${modalId}-effects-panel" class="${NS}-modal__settings-panel ${NS}-modal__settings-panel--effects" data-settings-panel="effects" data-open="false" hidden><strong>${escape(t("effects_label", "Effects"))}</strong><div class="${NS}-modal__effect-list">${effects}</div></div>
      </div>
      <p class="${NS}-modal__mobile-note">${escape(t("mobile_note", "Typing practice needs a physical keyboard. Open this page on a computer."))}</p>
      <div class="${NS}-modal__stage">
      <div class="${NS}-modal__live"><div class="${NS}-modal__live-clock"><strong data-countdown>${state.duration}</strong><span>${escape(t("seconds", "sec"))}</span></div><div class="${NS}-modal__stat"><strong data-wpm>0</strong><span>${escape(t("wpm", "WPM"))}</span></div><div class="${NS}-modal__stat"><strong data-accuracy>100%</strong><span>${escape(t("accuracy", "accuracy"))}</span></div><span class="${NS}-sr-only"><b data-errors>0</b> ${escape(t("errors", "errors"))} · <b data-time></b> · ${escape(t("best", "best"))} <b data-best></b></span>
      <div class="${NS}-modal__flow-meta"><span class="${NS}-modal__clean-chip" data-clean-chip aria-hidden="true"></span><span>${escape(t("flow", "flow"))} <b data-flow>×0</b></span><span aria-hidden="true">·</span><span>${escape(t("flow_best", "best"))} <b data-flow-best>×${state.bestStreak}</b></span><span class="${NS}-modal__space-key" data-space-key>${escape(t("space_key", "SPACE"))}</span></div></div>
      <div class="${NS}-modal__flow-rail" data-flow-rail><div class="${NS}-modal__flow-track" data-flow-track role="progressbar" aria-label="${escape(t("flow_meter", "Flow meter"))}" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0"><i data-flow-meter></i><span data-space-wave></span></div><span class="${NS}-modal__meter-head" data-meter-head aria-hidden="true"></span></div>
      <div class="${NS}-modal__board"><span class="${NS}-modal__cursor" data-cursor data-ready="false" aria-hidden="true"></span><div class="${NS}-modal__text" tabindex="0" role="textbox" aria-readonly="true" aria-label="${escape(t("hint", "Type the text above. Backspace works."))}"></div>
      <div class="${NS}-modal__result" data-result data-open="false" role="region" aria-labelledby="${modalId}-result-title" hidden>
      <div class="${NS}-modal__result-head"><span data-final-context>${escape(t("finished", "Run complete"))}</span><span data-final-best></span></div>
      <div class="${NS}-modal__result-metrics"><div class="is-main"><strong id="${modalId}-result-title" data-final-wpm>0</strong><span>${escape(t("wpm", "WPM"))}</span></div><div><b data-final-accuracy>100%</b><span>${escape(t("accuracy", "accuracy"))}</span></div><div><b data-final-raw>0</b><span><abbr title="${escape(t("raw_hint", "Speed counting every key, mistakes included"))}">${escape(t("raw", "raw"))}</abbr></span></div><div><b data-final-consistency>—</b><span><abbr title="${escape(t("consistency_hint", "How steady your speed was from second to second"))}">${escape(t("consistency", "consistency"))}</abbr></span></div><div><b data-final-combo>×0</b><span>${escape(t("result_combo", "best combo"))}</span></div></div>
      <figure class="${NS}-modal__result-chart"><svg data-final-chart viewBox="0 0 880 170" role="img"></svg><figcaption><span><i class="is-wpm"></i>${escape(t("wpm", "WPM"))}</span><span><i class="is-raw"></i>${escape(t("raw", "raw"))}</span><span><b class="is-error">×</b><span data-final-errors></span></span></figcaption></figure>
      <div class="${NS}-modal__result-note" data-result-note hidden></div>
      </div></div>
      <span class="${NS}-modal__impact-layer" data-impact-layer aria-hidden="true"></span><span class="${NS}-sr-only" data-batch-status aria-live="polite"></span>
      </div>
      <div class="${NS}-modal__footer"><button type="button" class="${NS}-modal__restart" data-start aria-label="${escape(t("restart", "Reset"))}">${icon("restart")}<span data-restart-label>${escape(t("restart", "Reset"))}</span><kbd>Tab</kbd><kbd>Enter</kbd></button>
      <p class="${NS}-modal__hint">${escape(t("ready", "Start typing directly"))}</p></div>
    </section>`;
  }

  // --- stats and leaderboard pages ------------------------------------------

  const boardPaths = { "/typing/stats": "stats", "/typing/leaderboard": "leaderboard" };
  const boardKindFor = () => boardPaths[window.location.pathname.replace(/\/$/, "")] || null;
  const board = { kind: null, duration: 30, page: 1, data: null, recent: [], loading: false, error: false, seq: 0 };
  const uiLocale = () => document.documentElement.lang || "zh-CN";
  const formatDate = (iso) => new Intl.DateTimeFormat(uiLocale(), { month: "short", day: "numeric" }).format(new Date(iso));
  const formatTime = (iso) => new Intl.DateTimeFormat(uiLocale(), { hour: "2-digit", minute: "2-digit", hour12: false }).format(new Date(iso));
  const fixed = (value, digits = 2) => Number(value).toFixed(digits);
  const localToday = () => {
    const now = new Date();
    return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-${String(now.getDate()).padStart(2, "0")}`;
  };
  // Runs saved before plugin 1.9.0 have no consistency.
  const percent = (value) => (value == null ? "—" : `${Math.round(value)}%`);
  const metricHeads = () => `<th scope="col" class="is-num"><abbr title="${escape(t("raw_hint", "Speed counting every key, mistakes included"))}">${escape(t("raw", "raw"))}</abbr></th><th scope="col" class="is-num"><abbr title="${escape(t("consistency_hint", "How steady your speed was from second to second"))}">${escape(t("consistency", "consistency"))}</abbr></th>`;
  const groupLabel = (run) => run.language === "en" ? "English" : t(`group_${run.wordlist}`, (chineseGroups[run.wordlist] || chineseGroups.random).label);

  function tabsHtml(active) {
    if (!statsEnabled()) return "";
    const tabs = [["practice", "/typing", "keyboard", t("tab_practice", "Practice")], ["stats", "/typing/stats", "chart", t("tab_stats", "My stats")], ["leaderboard", "/typing/leaderboard", "trophy", t("tab_leaderboard", "Leaderboard")]];
    return `<nav class="${NS}-tabs" aria-label="${escape(t("open", "Typing"))}">${tabs.map(([id, href, iconName, label]) => `<a href="${href}"${id === active ? ' aria-current="page"' : ""}>${icon(iconName)}<span>${escape(label)}</span></a>`).join("")}</nav>`;
  }

  function segmentHtml(active) {
    return `<div class="${NS}-board__segmented" role="group" aria-label="${escape(t("time_label", "Time"))}">${STATS_DURATIONS.map((duration) => `<button type="button" data-board-duration="${duration}" aria-pressed="${duration === active}"${duration === active ? ' class="is-active"' : ""}>${duration}s</button>`).join("")}</div>`;
  }

  function loginPrompt(title) {
    return `<div class="${NS}-board__empty"><b>${escape(title)}</b><a class="${NS}-board__button" href="/login">${escape(t("guest_login", "Log in"))}</a></div>`;
  }

  function statsHtml() {
    const user = currentUser();
    if (!user) return loginPrompt(t("stats_login", "Log in to see your typing stats"));
    if (board.error) return `<div class="${NS}-board__empty"><b>${escape(t("board_error", "Could not load. Try again later."))}</b></div>`;
    const data = board.data;
    if (!data) return `<div class="${NS}-board__empty"><span>${escape(t("board_loading", "Loading…"))}</span></div>`;
    const { hours, minutes } = splitDuration(data.totals.seconds);
    const rank = data.ranks?.[board.duration];
    const header = `<header class="${NS}-board__profile">
      <img src="${escape(avatarUrl(user.avatar_template, 96))}" alt="" width="88" height="88">
      <div><div class="${NS}-board__name"><h1>${escape(user.username)}</h1>${rank ? `<span class="${NS}-board__badge">${escape(t("rank_label", "%{duration}s leaderboard", { duration: board.duration }))} · ${escape(t("rank_value", "#%{rank}", { rank: rank.rank }))}</span>` : ""}</div>
      <p><span><b>${data.totals.runs}</b> ${escape(t("stats_runs", "runs"))}</span><span><b>${escape(hours ? t("stats_time", "%{hours} h %{minutes} min", { hours, minutes }) : minutes ? t("stats_minutes", "%{minutes} min", { minutes }) : t("stats_under_minute", "under 1 min"))}</b> ${escape(t("stats_total", "total"))}</span><span><b>${escape(t("stats_days", "%{days} days", { days: data.totals.streak_days }))}</b> ${escape(t("stats_streak", "streak"))}</span>${data.totals.average_accuracy != null ? `<span><b>${data.totals.average_accuracy}%</b> ${escape(t("stats_accuracy", "average accuracy"))}</span>` : ""}</p></div>
    </header>`;
    if (!data.totals.runs) return `${header}<div class="${NS}-board__empty"><b>${escape(t("stats_empty", "No runs yet."))}</b><a class="${NS}-board__button" href="/typing">${escape(t("stats_go", "Start a run"))}</a></div>`;
    const bests = `<section aria-labelledby="${NS}-bests"><h2 id="${NS}-bests">${escape(t("stats_bests", "Personal bests"))}</h2><div class="${NS}-board__tiles">${STATS_DURATIONS.map((duration) => {
      const item = data.bests[duration];
      return `<div class="${NS}-board__tile"><span>${escape(t("seconds_label", "%{duration} s", { duration }))}</span><strong>${item ? fixed(item.wpm) : "—"} <small>WPM</small></strong><span>${item ? `${escape(formatDate(item.created_at))} · ${item.accuracy}%` : escape(t("stats_none", "No run yet"))}</span>${item?.raw != null ? `<small>${escape(t("raw", "raw"))} ${Math.round(item.raw)} · ${escape(t("consistency", "consistency"))} ${percent(item.consistency)}</small>` : ""}</div>`;
    }).join("")}</div></section>`;
    const points = trendPoints((data.trend.runs || []).map((run) => run.wpm));
    const average = data.trend.runs?.length ? Math.round(data.trend.runs.reduce((sum, run) => sum + run.wpm, 0) / data.trend.runs.length) : null;
    const chart = points
      ? `<svg viewBox="0 0 840 220" width="100%" role="img" aria-label="${escape(t("trend_label", "WPM over the last %{count} runs", { count: data.trend.runs.length }))}"><g class="${NS}-board__grid">${points.ticks.map((tick) => `<line x1="40" x2="840" y1="${tick.y}" y2="${tick.y}"></line><text x="0" y="${tick.y + 4}">${tick.value}</text>`).join("")}</g><polyline class="${NS}-board__area" points="${points.area}"></polyline><polyline class="${NS}-board__line" points="${points.line}"></polyline><circle class="${NS}-board__dot" cx="${points.last.x}" cy="${points.last.y}" r="5"></circle></svg>`
      : `<p class="${NS}-board__muted">${escape(t("trend_empty", "No runs at this duration yet."))}</p>`;
    const trend = `<section class="${NS}-board__card" aria-labelledby="${NS}-trend"><div class="${NS}-board__card-head"><div><h2 id="${NS}-trend">${escape(t("trend_title", "Speed · last 30 runs"))}</h2>${average != null ? `<span>${escape(t("trend_average", "%{duration} s · average %{wpm} WPM", { duration: data.trend.duration, wpm: average }))}</span>` : ""}</div>${segmentHtml(board.duration)}</div>${chart}</section>`;
    const cells = calendarCells(data.calendar, localToday(), 26);
    const calendar = `<section class="${NS}-board__card" aria-labelledby="${NS}-calendar"><div class="${NS}-board__card-head"><h2 id="${NS}-calendar">${escape(t("calendar_title", "Practice · last 26 weeks"))}</h2><span class="${NS}-board__legend">${escape(t("calendar_less", "Less"))}${[0, 1, 2, 3, 4].map((level) => `<i data-level="${level}"></i>`).join("")}${escape(t("calendar_more", "More"))}</span></div><div class="${NS}-board__calendar">${cells.map((cell) => `<i data-level="${cell.level}" title="${cell.level < 0 ? "" : escape(t("calendar_cell", "%{date}: %{runs} runs", { date: cell.date, runs: cell.runs }))}"></i>`).join("")}</div></section>`;
    const rows = board.recent.map((run) => `<tr><td>${escape(formatDate(run.created_at))} ${escape(formatTime(run.created_at))}</td><td>${escape(t("seconds_label", "%{duration} s", { duration: run.duration }))}</td><td>${escape(groupLabel(run))}${run.hard ? ` · ${escape(t("hard", "Hard"))}` : ""}</td><td class="is-num"><b>${fixed(run.wpm)}</b></td><td class="is-num">${run.accuracy}%</td><td class="is-num">${run.raw != null ? fixed(run.raw) : "—"}</td><td class="is-num">${percent(run.consistency)}</td><td class="is-num is-muted">${run.errors}</td></tr>`).join("");
    const recent = `<section class="${NS}-board__card ${NS}-board__card--table" aria-labelledby="${NS}-recent"><div class="${NS}-board__card-head"><h2 id="${NS}-recent">${escape(t("recent_title", "Recent runs"))}</h2><span>${escape(t("recent_note", "Only the full Chinese word list counts on the leaderboard"))}</span></div><table><thead><tr><th scope="col">${escape(t("col_time", "Time"))}</th><th scope="col">${escape(t("col_duration", "Duration"))}</th><th scope="col">${escape(t("col_wordlist", "Word list"))}</th><th scope="col" class="is-num">WPM</th><th scope="col" class="is-num">${escape(t("accuracy", "accuracy"))}</th>${metricHeads()}<th scope="col" class="is-num">${escape(t("errors_label", "errors"))}</th></tr></thead><tbody>${rows}</tbody></table>${data.recent.more ? `<button type="button" class="${NS}-board__more" data-board-more>${escape(t("recent_more", "Show more"))}</button>` : ""}</section>`;
    return `${header}${bests}${trend}${calendar}${recent}<p class="${NS}-board__foot">${escape(t("stats_foot", "Your runs are saved here and every best run takes part in the leaderboard."))}</p>`;
  }

  const guestAvatar = '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><circle cx="12" cy="9" r="3.6"/><path d="M5.5 19.5c1.2-3.4 3.6-5 6.5-5s5.3 1.6 6.5 5"/></svg>';

  function avatarHtml(row, size) {
    return row.guest || !row.avatar_template
      ? `<span class="${NS}-board__avatar is-guest" style="--size:${size}px">${guestAvatar}</span>`
      : `<img class="${NS}-board__avatar" src="${escape(avatarUrl(row.avatar_template, size * 2))}" alt="" width="${size}" height="${size}">`;
  }

  // One column: title and duration on top, then the viewer's own position,
  // then the rules and pager, then the table.
  function leaderboardHtml() {
    const data = board.data;
    const user = currentUser();
    const me = data?.me;
    const guest = !user;
    const who = user ? { avatar_template: user.avatar_template } : { guest: true };
    const meLabel = guest ? t("lb_me_guest", "Your rank as Guest") : t("lb_me", "Your rank");
    let meBody;
    let meAction;
    if (guest && !guestRuns()) {
      meBody = `<span>${escape(t("guest_title", "Log in to save runs and join the leaderboard"))}</span>`;
      meAction = `<a class="${NS}-board__button" href="/login">${escape(t("guest_login", "Log in"))}</a>`;
    } else if (me) {
      meBody = `<strong>#${me.rank}</strong><span>${fixed(me.wpm)} WPM${me.top_percent ? ` · ${escape(t("lb_top", "top %{percent}%", { percent: me.top_percent }))}` : ""}</span>`;
      meAction = `<button type="button" class="${NS}-board__ghost" data-board-page="${me.page}">${escape(t("lb_jump", "Jump to my position"))}</button>`;
    } else {
      meBody = `<span>${escape(data ? t("lb_unranked", "Not on this leaderboard yet") : "")}</span>`;
      meAction = `<a class="${NS}-board__ghost" href="/typing">${escape(t("stats_go", "Start a run"))}</a>`;
    }
    const guestHint = guest && guestRuns() ? `<a class="${NS}-board__me-login" href="/login">${escape(t("guest_login_rank", "Log in to rank under your name"))}</a>` : "";
    const meBar = `<div class="${NS}-board__me">${avatarHtml(who, 36)}<div class="${NS}-board__me-text"><small>${escape(meLabel)}</small><div>${meBody}</div></div>${guestHint}${meAction}</div>`;
    const durations = `<div class="${NS}-board__segmented ${NS}-board__durations" role="group" aria-label="${escape(t("time_label", "Time"))}">${STATS_DURATIONS.map((duration) => `<button type="button" data-board-duration="${duration}" aria-pressed="${duration === board.duration}"${duration === board.duration ? ' class="is-active"' : ""}>${escape(t("seconds_label", "%{duration} s", { duration }))}</button>`).join("")}</div>`;
    let body;
    if (board.error) body = `<div class="${NS}-board__empty"><b>${escape(t("board_error", "Could not load. Try again later."))}</b></div>`;
    else if (!data) body = `<div class="${NS}-board__empty"><span>${escape(t("board_loading", "Loading…"))}</span></div>`;
    else if (!data.rows.length) body = `<div class="${NS}-board__empty"><b>${escape(t("lb_empty", "Nobody is on this leaderboard yet."))}</b><a class="${NS}-board__button" href="/typing">${escape(t("stats_go", "Start a run"))}</a></div>`;
    else {
      const rows = data.rows.map((row) => {
        const name = row.guest ? `${escape(t("guest_name", "Guest"))}<em>${escape(t("guest_tag", "all visitors"))}</em>` : `${escape(row.username)}${row.title ? `<em>${escape(row.title)}</em>` : ""}`;
        return `<tr${me && row.rank === me.rank ? ' class="is-me"' : ""}><td class="is-rank">${row.rank === 1 ? `<span role="img" aria-label="${escape(t("rank_value", "#%{rank}", { rank: 1 }))}">${crown}</span>` : row.rank}</td><td><span class="${NS}-board__user">${avatarHtml(row, 28)}${name}</span></td><td class="is-num"><b>${fixed(row.wpm)}</b></td><td class="is-num">${fixed(row.accuracy)}%</td><td class="is-num">${row.raw != null ? fixed(row.raw) : "—"}</td><td class="is-num">${percent(row.consistency)}</td><td class="is-num"><span class="${NS}-board__when">${escape(formatDate(row.achieved_at))}<small>${escape(formatTime(row.achieved_at))}</small></span></td></tr>`;
      }).join("");
      body = `<table class="${NS}-board__ranking"><thead><tr><th scope="col">${escape(t("col_rank", "Rank"))}</th><th scope="col">${escape(t("col_user", "User"))}</th><th scope="col" class="is-num">WPM</th><th scope="col" class="is-num">${escape(t("accuracy", "accuracy"))}</th>${metricHeads()}<th scope="col" class="is-num">${escape(t("col_date", "Date"))}</th></tr></thead><tbody>${rows}</tbody></table>`;
    }
    const last = data ? lastPage(data.total, data.page_size) : 1;
    const pager = `<div class="${NS}-board__pager"><button type="button" data-board-page="1" aria-label="${escape(t("lb_first", "Back to first place"))}"${board.page === 1 ? " disabled" : ""}>${crown}</button><button type="button" data-board-page="${board.page - 1}" aria-label="${escape(t("lb_prev", "Previous page"))}"${board.page === 1 ? " disabled" : ""}>‹</button><span>${escape(t("lb_page", "Page %{page}", { page: board.page }))}</span><button type="button" data-board-page="${board.page + 1}" aria-label="${escape(t("lb_next", "Next page"))}"${board.page >= last ? " disabled" : ""}>›</button></div>`;
    const updated = data?.updated_at ? t("lb_updated", "Updated every 5 minutes · last at %{time}", { time: formatTime(data.updated_at) }) : "";
    const rules = t("lb_rules", "Full Chinese word list only · best run per user · accuracy at least 90%");
    return `<section class="${NS}-board__main" aria-labelledby="${NS}-lb-title"><header class="${NS}-board__lb-head"><h1 id="${NS}-lb-title">${escape(t("lb_title", "%{duration}s leaderboard", { duration: board.duration }))}</h1>${durations}</header>${meBar}<div class="${NS}-board__meta"><span>${escape([updated, rules].filter(Boolean).join(" · "))}</span>${pager}</div>${body}</section>`;
  }

  const crown = '<svg aria-hidden="true" viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="m3 8 4.5 4L12 5l4.5 7L21 8l-2 11H5z"/></svg>';

  function renderBoard() {
    const body = document.querySelector(`.${NS}-board [data-board-body]`);
    if (!body) return;
    body.innerHTML = board.kind === "stats" ? statsHtml() : leaderboardHtml();
  }

  async function loadBoard({ append = false } = {}) {
    const seq = ++board.seq;
    board.error = false;
    if (!append) board.data = null;
    renderBoard();
    if (board.kind === "stats" && !currentUser()) return;
    try {
      const url = board.kind === "stats"
        ? `/moaclab-typing/stats?duration=${board.duration}&page=${board.page}`
        : `/moaclab-typing/leaderboard?duration=${board.duration}&page=${board.page}`;
      const data = await request("GET", url);
      if (seq !== board.seq || !board.kind) return;
      if (board.kind === "stats") board.recent = append ? [...board.recent, ...data.recent.runs] : data.recent.runs;
      board.data = data;
      if (board.kind === "stats" && !board.durationChosen) {
        board.durationChosen = true;
        const preferred = preferredDuration(data.recent.runs, board.duration);
        if (preferred !== board.duration) {
          board.duration = preferred;
          loadBoard();
          return;
        }
      }
    } catch {
      if (seq !== board.seq) return;
      board.error = true;
    }
    renderBoard();
  }

  async function onBoardClick(event) {
    const duration = event.target.closest("[data-board-duration]");
    const page = event.target.closest("[data-board-page]");
    if (duration) {
      board.duration = Number(duration.dataset.boardDuration);
      board.durationChosen = true;
      board.page = 1;
      board.data = null;
      loadBoard();
    } else if (page && !page.disabled) {
      board.page = Math.max(1, Number(page.dataset.boardPage));
      board.data = null;
      loadBoard();
    } else if (event.target.closest("[data-board-more]")) {
      board.page += 1;
      loadBoard({ append: true });
    }
  }

  function openBoard(kind) {
    if (board.kind === kind && document.querySelector(`.${NS}-board[data-board="${kind}"]`)) return;
    close();
    const mount = ensureMount();
    if (!mount) return;
    document.body.classList.add(`${NS}-route`);
    Object.assign(board, { kind, duration: kind === "stats" ? 30 : 60, durationChosen: false, page: 1, data: null, recent: [], error: false });
    mount.insertAdjacentHTML("beforeend", `<section class="${NS}-board" data-board="${kind}">${tabsHtml(kind)}<div class="${NS}-board__body ${NS}-board__body--${kind}" data-board-body></div></section>`);
    mount.addEventListener("click", onBoardClick);
    loadBoard();
  }

  function ensureMount() {
    let mount = document.getElementById(`${NS}-page`);
    if (mount) return mount;
    const outlet = document.getElementById("main-outlet");
    if (!outlet) return null;
    outlet.insertAdjacentHTML("beforeend", `<main id="${NS}-page" class="${NS}-page" aria-label="${escape(t("open", "Typing"))}"></main>`);
    return document.getElementById(`${NS}-page`);
  }

  function open() {
    if (state.open && document.getElementById(modalId)) return true;
    if (board.kind) close();
    if (state.open) {
      clearInterval(state.timer);
      state.open = false;
      document.removeEventListener("keydown", onKeyDown);
      document.removeEventListener("mousemove", onPointerMove);
      window.removeEventListener("resize", onResize);
      window.visualViewport?.removeEventListener("resize", onResize);
    }
    const mount = ensureMount();
    if (!mount) return false;
    state.open = true;
    mount.insertAdjacentHTML("beforeend", modalHtml());
    document.body.classList.add(`${NS}-route`);
    state.columns = getColumnCount();
    reset();
    const root = document.getElementById(modalId);
    root.querySelectorAll("[data-tooltip]").forEach((button) => {
      button.title = button.dataset.tooltip;
    });
    root.querySelector(`.${NS}-modal__text`)?.focus();
    root.addEventListener("click", (event) => {
      const target = event.target.closest("button[data-close], button[data-start], [data-sound], [data-duration], [data-group], [data-language], [data-hard], [data-effect], [data-panel-toggle]");
      if (!target) {
        if (!event.target.closest("[data-settings-panel], .moaclab-typing-modal__settings")) closeSettingPanels();
        return;
      }
      if (!target.matches("[data-start]")) clearRestartShortcut();
      if (target.matches("[data-close]")) close();
      if (target.matches("[data-start]")) { reset(); root.querySelector(`.${NS}-modal__text`)?.focus(); }
      if (target.matches("[data-panel-toggle]")) { toggleSettingPanel(target.dataset.panelToggle, target); return; }
      if (target.matches("[data-sound]")) {
        state.muted = !state.muted;
        const label = t(state.muted ? "sound_off" : "sound_on", state.muted ? "Sound off" : "Sound on");
        target.classList.toggle("is-muted", state.muted);
        target.classList.toggle("is-active", !state.muted);
        target.setAttribute("aria-pressed", String(!state.muted));
        target.setAttribute("aria-label", label);
        target.dataset.tooltip = label;
        target.title = label;
      }
      if (target.matches("[data-duration]")) {
        state.duration = Number(target.dataset.duration);
        root.querySelectorAll("[data-duration]").forEach((el) => {
          el.classList.toggle("is-active", el === target);
          el.setAttribute("aria-pressed", String(el === target));
        });
        closeSettingPanels();
        reset();
      }
      if (target.matches("[data-group]")) {
        state.group = target.dataset.group;
        state.language = "zh";
        root.querySelectorAll("[data-group]").forEach((el) => el.classList.toggle("is-active", el === target));
        root.querySelectorAll("[data-language]").forEach((el) => el.classList.toggle("is-active", el.dataset.language === state.language));
        root.querySelector("[data-current-group]").textContent = t(`group_${state.group}`, chineseGroups[state.group].label);
        root.querySelector("[data-current-language]").textContent = languageName();
        closeSettingPanels();
        reset();
      }
      if (target.matches("[data-language]")) {
        state.language = target.dataset.language;
        root.querySelectorAll("[data-language]").forEach((el) => el.classList.toggle("is-active", el.dataset.language === state.language));
        root.querySelector("[data-current-language]").textContent = languageName();
        closeSettingPanels();
        reset();
      }
      if (target.matches("[data-hard]")) {
        state.hard = !state.hard;
        target.classList.toggle("is-active", state.hard);
        target.setAttribute("aria-pressed", String(state.hard));
        reset();
      }
      if (target.matches("[data-effect]")) {
        const id = target.dataset.effect;
        state.effects[id] = !state.effects[id];
        writeStorage(effectStorageKey, JSON.stringify(state.effects));
        renderFlow();
      }
      if (!target.matches("[data-effect]")) root.querySelector(`.${NS}-modal__text`)?.focus({ preventScroll: true });
    });
    document.addEventListener("keydown", onKeyDown);
    document.addEventListener("mousemove", onPointerMove, { passive: true });
    window.addEventListener("resize", onResize, { passive: true });
    window.visualViewport?.addEventListener("resize", onResize, { passive: true });
    layoutObserver?.disconnect();
    layoutObserver = new ResizeObserver(onResize);
    layoutObserver.observe(root.querySelector(`.${NS}-modal__text`));
    onResize();
    return true;
  }

  function close() {
    clearInterval(state.timer);
    cancelAnimationFrame(reconcileFrame);
    state.open = false;
    board.kind = null;
    board.seq += 1;
    document.getElementById(modalId)?.remove();
    document.getElementById(`${NS}-page`)?.remove();
    document.body.classList.remove(`${NS}-route`);
    document.removeEventListener("keydown", onKeyDown);
    document.removeEventListener("mousemove", onPointerMove);
    window.removeEventListener("resize", onResize);
    window.visualViewport?.removeEventListener("resize", onResize);
    state.focus = false;
    renderedTokens = null;
    renderedTopRow = null;
    cancelAnimationFrame(state.resizeFrame);
    layoutObserver?.disconnect();
    layoutObserver = null;
  }

  function syncSidebarSelection(active = isTypingRoute()) {
    if (!setting("show_sidebar_link", false)) return;
    const typingLink = document.querySelector('.sidebar-section-link[data-link-name="moaclab-typing"]');
    if (typingLink) {
      typingLink.classList.toggle(`${NS}-sidebar-selected`, active);
      if (active) typingLink.setAttribute("aria-current", "page");
      else typingLink.removeAttribute("aria-current");
    }
  }

  function reconcileTypingRoute() {
    cancelAnimationFrame(reconcileFrame);
    reconcileFrame = window.requestAnimationFrame(() => {
      if (!isTypingRoute()) return;
      syncSidebarSelection(true);
      open();
    });
  }

  function observeTypingRoute() {
    if (routeObserver || !document.body) return;
    routeObserver = new MutationObserver(() => {
      // Discourse can swap the outlet before onPageChange is delivered. Always
      // reconcile both entering and leaving, otherwise a tool page can survive
      // underneath /t/... and /c/... URLs until a full refresh.
      cancelAnimationFrame(reconcileFrame);
      reconcileFrame = window.requestAnimationFrame(syncRoute);
    });
    routeObserver.observe(document.body, { childList: true, subtree: true });
  }

  function syncRoute() {
    const kind = boardKindFor();
    if (isTypingRoute()) {
      document.body.classList.add(`${NS}-route`);
      syncSidebarSelection(true);
      reconcileTypingRoute();
    } else if (kind && statsEnabled()) {
      syncSidebarSelection(true);
      openBoard(kind);
    } else {
      syncSidebarSelection(false);
      close();
    }
  }

  window.addEventListener("popstate", syncRoute);
  observeTypingRoute();
  api.onPageChange(() => {
    cancelAnimationFrame(reconcileFrame);
    reconcileFrame = window.requestAnimationFrame(syncRoute);
  });
  syncRoute();
});
