/**
 * What the bakery is likely to sell next.
 *
 * Each coming day is the average of the last eight weeks, moved part of the way
 * towards what that weekday usually does. Few weeks of one weekday are mostly
 * luck, so SHRINK holds the weekday back until there are enough of them.
 *
 * The same method is then run on the past as if each week had not happened yet.
 * That gives the error shown on screen, and widens the range when the method
 * has been doing worse than the ups and downs alone would suggest.
 */
import { shiftDay, weekday } from "./dashboard";

const WINDOW = 56;
const SHRINK = 6;
// Too few recent days and the average describes nothing.
const NEEDED = 14;
const NEEDED_WITHIN = 28;
const MIN_TESTS = 5;
// Eight out of ten results should land inside the range.
const SPREAD = 1.28;

const sum = (list) => list.reduce((t, v) => t + v, 0);
const mean = (list) => sum(list) / list.length;
function median(list) {
  const s = [...list].sort((a, b) => a - b);
  return s.length % 2 ? s[(s.length - 1) / 2] : (s[s.length / 2 - 1] + s[s.length / 2]) / 2;
}

/** A guess for each weekday from [{ w, v }] history. */
function learn(history) {
  const level = mean(history.map((h) => h.v));
  return Array.from({ length: 7 }, (_, w) => {
    const same = history.filter((h) => h.w === w).map((h) => h.v);
    return (sum(same) + SHRINK * level) / (same.length + SHRINK);
  });
}

/** Predicts each past week from the days before it. */
function rehearse(history) {
  const tests = [];
  for (let i = NEEDED; i + 7 <= history.length; i++) {
    const guess = learn(history.slice(0, i));
    const week = history.slice(i, i + 7);
    tests.push({ expected: sum(week.map((h) => guess[h.w])), actual: sum(week.map((h) => h.v)) });
  }
  const actual = sum(tests.map((t) => t.actual));
  if (tests.length < MIN_TESTS || !actual) return { error: null, rmse: 0 };
  return {
    error: (sum(tests.map((t) => Math.abs(t.expected - t.actual))) / actual) * 100,
    rmse: Math.sqrt(mean(tests.map((t) => (t.expected - t.actual) ** 2))),
  };
}

/**
 * `recent` is what the server sends: sales by [days before the newest, outlet,
 * product, qty, amount]. `outlet` and `product` narrow it, or are null.
 */
export function forecastSales({ recent, today, outlet = null, product = null, days = 7 }) {
  if (!recent?.newest) return { ready: false, have: 0, needed: NEEDED };

  // Whole bakery first: a day with no sales anywhere was not entered, while a
  // day only the picked shop missed really was a day it sold nothing.
  const sellers = new Map();
  for (const [ago, o] of recent.sales) {
    if (!sellers.has(ago)) sellers.set(ago, new Set());
    sellers.get(ago).add(o);
  }
  const newestSellers = sellers.get(0).size;
  const usualSellers = median([...sellers.values()].map((s) => s.size));
  // The newest day is often still being typed in.
  let leftOut = null;
  if (recent.newest >= today) leftOut = "today";
  else if (newestSellers < usualSellers / 2) leftOut = "partial";
  if (leftOut) sellers.delete(0);

  const lastAgo = Math.min(...sellers.keys());
  const recorded = [...sellers.keys()].filter((ago) => ago < lastAgo + WINDOW).sort((a, b) => b - a);
  const have = recorded.filter((ago) => ago < lastAgo + NEEDED_WITHIN).length;
  const newest = { day: recent.newest, leftOut, sellers: newestSellers, usual: usualSellers };
  if (have < NEEDED) return { ready: false, have, needed: NEEDED, within: NEEDED_WITHIN, newest };

  const amounts = new Map(recorded.map((ago) => [ago, 0]));
  const units = new Map();
  for (const [ago, o, p, qty, amount] of recent.sales) {
    if (!amounts.has(ago) || (outlet !== null && o !== outlet)) continue;
    if (!units.has(p)) units.set(p, new Map());
    units.get(p).set(ago, (units.get(p).get(ago) || 0) + qty);
    if (product === null || p === product) amounts.set(ago, amounts.get(ago) + amount);
  }

  const dayOf = (ago) => shiftDay(recent.newest, -ago);
  const lastDay = dayOf(lastAgo);
  const coming = Array.from({ length: days }, (_, i) => shiftDay(lastDay, i + 1));
  // Four weeks without a single sale on, say, Sundays means Sundays are closed.
  const open = new Set(recorded.map((ago) => weekday(dayOf(ago))));
  const canTellClosed = recorded[0] - lastAgo >= NEEDED_WITHIN - 1;
  const predict = (values) => {
    const guess = learn(recorded.map((ago) => ({ w: weekday(dayOf(ago)), v: values.get(ago) || 0 })));
    return coming.map((day) => (canTellClosed && !open.has(weekday(day)) ? 0 : guess[weekday(day)]));
  };

  const values = recorded.map((ago) => amounts.get(ago));
  const expected = predict(amounts);
  const total = sum(expected);
  if (!total) return { ready: false, empty: true, newest };

  const n = values.length;
  const level = mean(values);
  const sd = Math.sqrt(sum(values.map((v) => (v - level) ** 2)) / (n - 1));
  const history = recorded.map((ago) => ({ w: weekday(dayOf(ago)), v: amounts.get(ago) }));
  const tested = rehearse(history);
  const dayHalf = SPREAD * sd * Math.sqrt(1 + 1 / n);
  const totalHalf = SPREAD * Math.max(sd * Math.sqrt(days + days ** 2 / n), tested.rmse * (days / 7));

  // The last four weeks for the chart, leaving a gap where nothing was entered.
  const past = Array.from({ length: NEEDED_WITHIN }, (_, i) => {
    const ago = lastAgo + NEEDED_WITHIN - 1 - i;
    return { day: dayOf(ago), value: amounts.has(ago) ? amounts.get(ago) : null };
  });
  const latest = recorded.slice(-days);

  return {
    ready: true,
    newest,
    days: n,
    error: tested.error,
    past,
    coming: coming.map((day, i) => ({
      day, value: expected[i], low: expected[i] ? Math.max(0, expected[i] - dayHalf) : 0, high: expected[i] ? expected[i] + dayHalf : 0,
    })),
    total,
    low: Math.max(0, total - totalHalf),
    high: total + totalHalf,
    before: { days: latest.length, total: sum(latest.map((ago) => amounts.get(ago))) },
    products: [...units]
      .map(([id, perDay]) => ({ id, units: sum(predict(perDay)) }))
      .filter((p) => p.units >= 0.5)
      .sort((a, b) => b.units - a.units),
  };
}
