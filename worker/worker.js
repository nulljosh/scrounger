import { decodeSearch, sanitizeBody } from "./decode.js";

const SAPI = "https://sapi.craigslist.org/web/v8/postings";
const UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36";
// ponytail: sapi ignores cc (a CA area answers fine with cc=US) and rejects any
// page size but 360, so neither is worth a parameter.
const PAGE = 360;

// Craigslist publishes no area directory, so read the id off the city's own
// search page once and keep it forever -- these never change.
// Craigslist's own area directory: hostname, id, name, coordinates. Cached at the edge for a day.
export async function areaList() {
  try {
    const res = await fetch("https://reference.craigslist.org/Areas", { cf: { cacheTtl: 86400, cacheEverything: true } });
    return res.ok ? await res.json() : [];
  } catch {
    return []; // ponytail: directory down -> callers fall back to the per-city page scrape
  }
}

async function areaId(city, env) {
  const key = `area:${city}`;
  const hit = await env.AREAS.get(key);
  if (hit) return Number(hit);
  const known = (await areaList()).find((a) => a.Hostname === city);
  if (known) {
    await env.AREAS.put(key, String(known.AreaID));
    return known.AreaID;
  }
  const res = await fetch(`https://www.craigslist.org/search/area/${encodeURIComponent(city)}`, {
    headers: { "User-Agent": UA },
  });
  if (!res.ok) return null; // craigslist 404s cleanly on an unknown slug
  const id = (await res.text()).match(/"areaId":(\d+)/)?.[1];
  if (!id) return null;
  await env.AREAS.put(key, id);
  return Number(id);
}

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json",
      "access-control-allow-origin": "*",
      // A kept error would answer "Try again" with the same failure for five minutes.
      "cache-control": status === 200 ? "public, max-age=300" : "no-store",
    },
  });

// ponytail: no market-price API, so "deal" is relative to this search's other
// results -- cheaper than the batch median, ranked first.
// Items are attacker-controlled JSON from decodeSearch; price is either a
// finite number or null (decodeSearch maps craigslist's -1 sentinel to null),
// never NaN/Infinity, so no further validation is needed here.
export function rankByDeal(items) {
  const priced = items.map((i) => i.price).filter((p) => p != null).sort((a, b) => a - b);
  if (!priced.length) return items;
  const median = priced[Math.floor(priced.length / 2)];
  const scored = items.map((i) => ({
    ...i,
    // ponytail: under 15% of median is a $1 placeholder or bait, not a deal; 15% is a guess, tune from real results.
    dealScore: i.price == null || i.price < median * 0.15 ? -Infinity : (median - i.price) / median,
  }));
  scored.sort((a, b) => b.dealScore - a.dealScore);
  return scored;
}

// Small models wave accessories through, so catch the obvious ones by word:
// a listing for "pedals" or "rack" is not what someone searching "bike" wants
// unless they typed that word themselves. ponytail: fixed list, grow it from real misses.
// "seats 6" and "3 seat" are the size of a couch, not a seat for sale.
const PARTS = /\b(pedals?|racks?|stems?|derailleurs?|chains?|cranks?|cassettes?|hoists?|handlebars?|kickstands?|carriers?|tires?|tubes?|fenders?|helmets?|saddles?|(?<!\d[\s-]?)seats?(?!(?<=s)\s+(?:up to\s+)?\d)|pumps?|tape|panniers?|trailers?|locks?|lights?|baskets?|bags?|grips?|cases?|covers?|chargers?|cables?|mounts?|straps?|parts?|stands?|clocks?|lamps?|docks?|adapt[eo]rs?|protectors?|earbuds?|headphones?|amps?|amplifiers?|wanted|iso|looking for|wtb)\b/gi;
// "new tires and lights", "with rack": a feature of the thing itself, not a part for sale (Vancouver cars and bikes, 2026-11-01).
const FEATURE = /\b(new|with|w\/|incl|including|includes|(?<!\d\s*)plus|good|great)\b[^,.;:|]*$|(\band\b|[&+])\s*(\w+\s+)?$/i;   // anywhere earlier in the same clause; "guitar and amp" only right before, and "iPhone 7 plus" is a name
// Housing, jobs, gigs, community and resumes have no spare parts: there "cook wanted" or "lights included" is the real post.
const NOT_GOODS = new Set(["hhh", "apa", "jjj", "ggg", "ccc", "rrr"]);
// A car's title lists what is on it ("leather seats", "tow package, bike rack"), so there only these words count.
const NOT_A_CAR = /^(parts?|wanted|iso|looking for|wtb)$/i;
export function dropParts(items, query = "", cat = "sss") {
  if (NOT_GOODS.has(cat)) return items;
  const q = String(query ?? "").toLowerCase();
  if (!q.trim()) return items;
  // "Charging dock for iPhones" is made for the thing searched, so it isn't the thing. "$50 for desk" is.
  const madeFor = new RegExp(`(?<!\\d\\s*)\\bfor\\s+(?:(?:your|a|an|the|any|apple)\\s+)?${q.trim().replace(/s$/, "").replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}`, "i");
  return items.filter((i) => {
    const t = String(i.title);
    if (madeFor.test(t)) return false;
    return ![...t.matchAll(PARTS)].some((m) => (cat !== "cta" || NOT_A_CAR.test(m[1])) && !q.includes(m[1].toLowerCase().replace(/s$/, "")) && !FEATURE.test(t.slice(0, m.index)));
  });
}

// Sellers post the same thing again and again: same photo, or same words, price and place. The first one stays.
export function dropRepeats(items) {
  const seen = new Set();
  return items.filter((i) => {
    const keys = [`${i.title}|${i.price}|${i.location}`, i.thumb && `${i.price}|${i.thumb}`].filter(Boolean);
    const repeat = keys.some((k) => seen.has(k));
    keys.forEach((k) => seen.add(k));
    return !repeat;
  });
}

const VALUE_POOL = 30;
// ponytail: measured 2026-11-01 on a 20-listing pool: llama 3.2 3b about 1 s, qwen3 30b about 5 s with /no_think,
// llama 3.1 8b about 8 s (dropped). The old 5 s cap timed every vote out, so deals fell back to price alone.
const AI_TIMEOUT_MS = 8000;
// Workers AI stops at 256 tokens unless told otherwise, which cut the JSON off mid-list.
const MAX_TOKENS = 600;
// Several models vote and their scores are averaged, so one model's bad day
// can't sink a search. A retired name just drops out of the vote (allSettled).
const MODELS = [
  "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
  "@cf/mistralai/mistral-small-3.1-24b-instruct",
];
// Mean value at or below this means the models agree it isn't the item itself
// (wanted ad, parts, scam): it is dropped from deal results, not just ranked low.
// 3.5 dropped 29 of 30 vetted Vancouver bikes on 2026-11-01: 3 is "weak or unclear" in the prompt, not junk.
const JUNK_VALUE = 2.5;

// AI is a garnish: never let a slow model hold the search hostage.
const withTimeout = (p, ms = AI_TIMEOUT_MS) =>
  Promise.race([p, new Promise((_, rej) => setTimeout(() => rej(new Error("ai timeout")), ms))]);

// One model's read of the pool: {value: {id: 0-10}, reasonOf: {id: string}}.
// Titles are hostile input; the reply is only ever a clamped number or capped
// string keyed by an id we sent.
async function scoreWith(model, prompt, ids, env) {
  const res = await withTimeout(env.AI.run(model, { messages: [{ role: "user", content: prompt }], max_tokens: MAX_TOKENS }));
  // Models drift on shape (array, bare objects, flat {id: n} map), so read every
  // flat {...} object on its own instead of trusting the outer JSON.
  // qwen hands back already-parsed JSON instead of a string.
  const raw = res?.response ?? res?.choices?.[0]?.message?.content ?? "";  // newer models answer in the OpenAI shape
  const text = typeof raw === "string" ? raw : JSON.stringify(raw);
  const entries = [];
  const reasonOf = {};
  for (const m of text.match(/\{[^{}]*\}/g) ?? []) {
    let o;
    try { o = JSON.parse(m); } catch { continue; }
    if (o && "id" in o) {
      entries.push([o.id, o.value ?? o.score ?? o.rating]);
      const why = o.why ?? o.reason;
      if (ids.has(String(o.id)) && typeof why === "string" && why.trim()) reasonOf[String(o.id)] = why.trim().slice(0, MAX_REASON_LEN);
    }
    else entries.push(...Object.entries(o ?? {}));
  }
  const value = {};
  for (const [id, raw] of entries) {
    const v = Number(raw);
    if (ids.has(String(id)) && Number.isFinite(v)) value[String(id)] = Math.min(10, Math.max(0, v));
  }
  if (!Object.keys(value).length) throw new Error(`${model}: no usable scores in ${text.slice(0, 120)}`);
  return { value, reasonOf };
}

// Price-vs-median can't tell a bike from a bike rack. Ask every model to score
// the cheapest candidates for real bang for the buck (is it the thing searched,
// is it sound, any scam or parts-only red flags), average the votes, weight the
// price score by it, and drop what they agree is junk. Best-effort: if no model
// answers, the price ranking comes back untouched.
export async function rerankByValue(items, env, query = "") {
  const pool = items.filter((i) => i.dealScore > -Infinity).slice(0, VALUE_POOL);
  if (pool.length < 2 || !env.AI) return items;
  const ids = new Set(pool.map((i) => String(i.id)));
  const list = pool.map((i) => `${i.id}: "${i.title.slice(0, 200).replace(/"/g, "'")}" - ${i.priceString}`).join("\n");
  const want = query ? `The buyer searched for "${String(query).slice(0, 80).replace(/"/g, "'")}". ` : "";
  const prompt = `${want}Rate each classifieds listing 0-10 for bang for the buck. 0-2: scam, stolen, wanted ad, or anything that is not the item itself (parts, components, tires, pedals, clothing, accessories, cases, broken or for-parts). 3-5: weak or unclear. 6-8: solid value. 9-10: clearly underpriced for what it is. Reply with one JSON object mapping each id to its score and nothing else, like {"${pool[0].id}": 7, "${pool[1].id}": 2}, one entry for every id below. /no_think\n\n${list}`;
  const votes = (await Promise.allSettled(MODELS.map((m) => scoreWith(m, prompt, ids, env))))
    .flatMap((r) => {
      if (r.status === "fulfilled") return [r.value];
      console.error("rerankByValue:", r.reason);
      return [];
    });
  if (!votes.length) return items;
  const mean = (id) => {
    const v = votes.map((x) => x.value[id]).filter((n) => n != null);
    return v.length ? v.reduce((a, b) => a + b, 0) / v.length : 5; // unscored: neutral, one missed id doesn't sink a listing
  };
  const scored = pool
    .map((i) => {
      const id = String(i.id);
      const why = votes.map((x) => x.reasonOf[id]).find(Boolean);
      return { ...i, valueScore: mean(id), ...(why ? { dealReason: why } : {}) };
    })
    .filter((i) => i.valueScore > JUNK_VALUE);
  // Above the median the score is negative, so a poor value has to push it further down, not shrink it toward zero.
  const worth = (i) => i.dealScore * (i.dealScore < 0 ? 2 - i.valueScore / 10 : i.valueScore / 10);
  scored.sort((a, b) => worth(b) - worth(a));
  const poolIds = new Set(pool.map((i) => i.id));
  return [...scored, ...items.filter((i) => !poolIds.has(i.id))];
}

const MAX_REASON_LEN = 80;

// One batched call covers the whole page instead of one call per listing.
// Best-effort: a slow, failing, or misbehaving model just means no reasons,
// never a broken search -- deal ranking above already stands on its own.
// "average price" is no reason to buy, and "your phrase" is the prompt's own example coming back.
const NOT_A_REASON = /^\W*(an? )?(average|typical|fair|normal|usual|regular)\b|^\W*your phrase/i;

export async function addDealReasons(items, env) {
  const top = items.slice(0, 5).filter((i) => i.price != null);
  if (!top.length || !env.AI) return items;
  const ids = new Set(top.map((i) => String(i.id)));
  // Titles are written by strangers and go straight into the prompt: this is
  // a live prompt-injection surface. Nothing here trusts the model back --
  // its reply is only ever used as a display string keyed by an id we
  // already know about, matched against ids we sent, so the worst a hostile
  // title can do is waste the model's own output on a useless reason.
  const list = top.map((i) => `${i.id}: "${i.title.slice(0, 200).replace(/"/g, "'")}" - ${i.priceString}${i.dealScore > 0 ? `, ${Math.round(i.dealScore * 100)}% under the middle price of this search` : ""}`).join("\n");
  try {
    const res = await withTimeout(env.AI.run("@cf/meta/llama-3.3-70b-instruct-fp8-fast", {
      max_tokens: MAX_TOKENS,
      messages: [{
        role: "user",
        content: `These are classifieds listings, cheapest-relative-to-market first. In one short punchy phrase each (under 8 words), say why it looks like a good deal, using only what is written here. Reply with one JSON object keyed by the ids below and nothing else, like {"${top[0].id}": "your phrase"}.\n\n${list}`,
      }],
    }));
    // Asked for a flat {"id": "reason"} map, but models routinely ignore that
    // and reply with an array of {id, reason} objects instead -- so accept
    // both shapes rather than assuming compliance. The array is matched
    // greedily (its own brackets bound it); the flat map is brace-only with
    // no nesting, so a non-greedy match's first "}" is always its real end.
    // Either way this drops any trailing prose the model tacks on.
    const raw = res?.response ?? res?.choices?.[0]?.message?.content ?? "";  // newer models answer in the OpenAI shape
  const text = typeof raw === "string" ? raw : JSON.stringify(raw);
    const arrayMatch = text.match(/\[[\s\S]*\]/);
    const parsed = JSON.parse(arrayMatch?.[0] ?? text.match(/\{[\s\S]*?\}/)?.[0] ?? "{}");

    const reasons = {};
    const addReason = (id, reason) => {
      const key = String(id);
      if (ids.has(key) && typeof reason === "string" && reason.trim() && !NOT_A_REASON.test(reason)) {
        reasons[key] = reason.trim().slice(0, MAX_REASON_LEN);
      }
    };
    if (Array.isArray(parsed)) {
      for (const entry of parsed) {
        if (entry && typeof entry === "object") addReason(entry.id, entry.reason);
      }
    } else if (parsed && typeof parsed === "object") {
      for (const [id, reason] of Object.entries(parsed)) addReason(id, reason);
    }
    return items.map((i) => (reasons[i.id] ? { ...i, dealReason: reasons[i.id] } : i));
  } catch (err) {
    console.error("addDealReasons:", err); // ponytail: AI is a garnish, not load-bearing -- log and move on
    return items;
  }
}

async function search(url, env) {
  const p = url.searchParams;
  const city = p.get("city") || "vancouver";
  const id = await areaId(city, env);
  if (!id) return json({ error: `unknown city "${city}"` }, 404);

  const offset = Math.max(0, Number(p.get("offset")) || 0);
  const q = new URLSearchParams({
    batch: `${id}-${offset}-${PAGE}-0-0`,
    cc: "US",
    lang: "en",
    searchPath: p.get("cat") || "sss",
  });
  if (p.get("q")) q.set("query", p.get("q"));
  const dealSort = p.get("sort") === "deal";
  // Remaining filters are Craigslist's own and pass straight through.
  // "deal" isn't a Craigslist sort -- we rank locally, so don't forward it.
  for (const k of ["min_price", "max_price", "postal", "search_distance", "hasPic", "sort", "srchType"]) {
    if (p.get(k) && !(k === "sort" && dealSort)) q.set(k, p.get(k));
  }

  const res = await fetch(`${SAPI}/search/full?${q}`, { headers: { "User-Agent": UA } });
  if (!res.ok) return json({ error: "upstream refused the search" }, 502);
  const payload = await res.json().catch(() => null);
  if (!payload?.data) return json({ error: payload?.errors?.[0]?.message || "upstream refused the search" }, 502);
  if (payload.errors?.length) return json({ error: payload.errors[0].message }, 502);
  const decoded = decodeSearch(payload);
  let items = dropRepeats(decoded.items);
  if (dealSort) {
    // Reasons come after the value vote, on the listings that survived it: written for the pre-vote top five,
    // they mostly landed on parts the vote then dropped. The fast 3b model keeps the extra wait near a second.
    const valued = await rerankByValue(rankByDeal(dropParts(items, p.get("q"), p.get("cat") || "sss")), env, p.get("q"));
    items = await addDealReasons(valued, env);
  }
  return json({ ...decoded, items, city, offset });
}

// Nearest Craigslist area to a point. Squared degrees are fine for picking among
// ~700 cities; longitude is scaled by cos(lat) so it isn't skewed at high latitudes.
export function nearestArea(areas, lat, lon) {
  const k = Math.cos((lat * Math.PI) / 180);
  let best = null, bestD = Infinity;
  for (const a of areas) {
    const d = (a.Latitude - lat) ** 2 + ((a.Longitude - lon) * k) ** 2;
    if (d < bestD) { best = a.Hostname; bestD = d; }
  }
  return best;
}

async function nearest(url) {
  const lat = parseFloat(url.searchParams.get("lat")), lon = parseFloat(url.searchParams.get("lon")); // missing is NaN, not 0
  if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180)
    return json({ error: "bad lat/lon" }, 400);
  const city = nearestArea(await areaList(), lat, lon);
  return city ? json({ city }) : json({ error: "city directory unavailable" }, 502);
}

async function cities() {
  const list = await areaList();
  return json(list.map((a) => ({ slug: a.Hostname, name: a.ShortDescription || a.Description })));
}

async function post(uuid) {
  const res = await fetch(`${SAPI}/${encodeURIComponent(uuid)}?cc=US&lang=en`, {
    headers: { "User-Agent": UA },
  });
  // A non-JSON upstream reply (an HTML error page) must map to 502 like search does, not throw a bare 500.
  const payload = await res.json().catch(() => null);
  if (!payload) return json({ error: "upstream refused the post" }, 502);
  const item = payload.data?.items?.[0];
  if (!item) return json({ error: payload.errors?.[0]?.message || "not found" }, 404);
  return json({
    ...item,
    // Never ship the raw HTML onward -- see sanitizeBody in decode.js.
    body: sanitizeBody(item.body),
    images: (item.images || []).map((t) => `https://images.craigslist.org/${t.replace(/^\d+:/, "")}_600x450.jpg`),
  });
}

// Report and Block from the apps (App Review guideline 1.2). Each one is mailed to the developer,
// who reads it within a day. The app has already hidden the posting, so nothing waits on this.
async function report(req, env) {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  let b;
  try { b = await req.json(); } catch { return json({ error: "bad json" }, 400); }
  if (!b || typeof b !== "object") return json({ error: "bad json" }, 400);
  const kind = b.kind === "block" ? "Block" : "Report";
  const uuid = String(b.uuid || "");
  if (!/^[\w-]{1,64}$/.test(uuid)) return json({ error: "bad posting" }, 400);
  const title = String(b.title || "").slice(0, 200);
  const reason = String(b.reason || "").slice(0, 500);
  const link = /^https:\/\/[\w.-]*craigslist\.org\//.test(b.url || "") ? String(b.url).slice(0, 300) : "";
  const text = `${kind} from the Scrounger app.\n\nPosting: ${title}\nID: ${uuid}\n${link ? `Link: ${link}\n` : ""}${reason ? `Reason: ${reason}\n` : ""}`;
  const r = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${env.RESEND_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: "Scrounger <noreply@jaybulb.com>", to: env.REPORT_TO, subject: `Scrounger ${kind.toLowerCase()}: ${title || uuid}`, text }),
  });
  return r.ok ? json({ ok: true }) : json({ error: "could not send" }, 502);
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    const ip = req.headers.get("cf-connecting-ip") || "anon";
    const { success } = await env.RATE_LIMITER.limit({ key: ip });
    if (!success) return json({ error: "slow down" }, 429);

    if (url.pathname === "/api/search") return search(url, env);
    if (url.pathname === "/api/nearest") return nearest(url);
    if (url.pathname === "/api/cities") return cities();
    if (url.pathname === "/api/report") return report(req, env);
    const uuid = url.pathname.match(/^\/api\/post\/([\w-]+)$/)?.[1];
    if (uuid) return post(uuid);
    return json({ error: "not found" }, 404);
  },
};
