import { test } from "node:test";
import assert from "node:assert/strict";
import worker, { nearestArea } from "./worker.js";

// worker.js hits the network (Craigslist's sapi, and its own area-lookup page)
// and reads two bindings (env.AREAS, env.RATE_LIMITER). These tests stub both
// so the HTTP-error-mapping logic -- the part that decides what the client
// sees when Craigslist errors out -- is exercised without a real network call.

function makeEnv({ rateLimited = false, areaId = 54321 } = {}) {
  return {
    AREAS: { get: async () => String(areaId), put: async () => {} },
    RATE_LIMITER: { limit: async () => ({ success: !rateLimited }) },
  };
}

function withFetch(impl, fn) {
  const real = globalThis.fetch;
  globalThis.fetch = impl;
  return fn().finally(() => { globalThis.fetch = real; });
}

test("unknown city returns 404 with an error message, not a crash", async () => {
  const env = { AREAS: { get: async () => null, put: async () => {} }, RATE_LIMITER: { limit: async () => ({ success: true }) } };
  await withFetch(async () => new Response("not found", { status: 404 }), async () => {
    const res = await worker.fetch(new Request("https://x/api/search?city=nowhereville"), env);
    assert.equal(res.status, 404);
    const body = await res.json();
    assert.match(body.error, /nowhereville/);
  });
});

test("upstream non-OK response surfaces as 502, never a raw 500", async () => {
  const env = makeEnv();
  await withFetch(async () => new Response("", { status: 503 }), async () => {
    const res = await worker.fetch(new Request("https://x/api/search?city=vancouver"), env);
    assert.equal(res.status, 502);
    const body = await res.json();
    assert.equal(body.error, "upstream refused the search");
  });
});

test("a failed search is never cached, so trying again really tries again", async () => {
  await withFetch(async () => new Response("", { status: 503 }), async () => {
    const res = await worker.fetch(new Request("https://x/api/search?city=vancouver"), makeEnv());
    assert.equal(res.headers.get("cache-control"), "no-store");
  });
  const limited = await worker.fetch(new Request("https://x/api/search"), makeEnv({ rateLimited: true }));
  assert.equal(limited.headers.get("cache-control"), "no-store");
});

test("upstream error payload forwards Craigslist's own message", async () => {
  const env = makeEnv();
  await withFetch(async () => Response.json({ errors: [{ message: "bad details_length" }] }), async () => {
    const res = await worker.fetch(new Request("https://x/api/search?city=vancouver"), env);
    assert.equal(res.status, 502);
    const body = await res.json();
    assert.equal(body.error, "bad details_length");
  });
});

test("rate limiting returns 429 before any upstream call is made", async () => {
  const env = makeEnv({ rateLimited: true });
  let fetchCalled = false;
  await withFetch(async () => { fetchCalled = true; return new Response(""); }, async () => {
    const res = await worker.fetch(new Request("https://x/api/search?city=vancouver"), env);
    assert.equal(res.status, 429);
    assert.equal(fetchCalled, false, "a rate-limited request must short-circuit before touching the network");
  });
});

test("an unrecognized route returns 404, not a silent empty body", async () => {
  const env = makeEnv();
  const res = await worker.fetch(new Request("https://x/api/nonsense"), env);
  assert.equal(res.status, 404);
});

test("post lookup for a missing uuid returns 404 with craigslist's own error when present", async () => {
  const env = makeEnv();
  await withFetch(async () => Response.json({ errors: [{ message: "not found" }] }), async () => {
    const res = await worker.fetch(new Request("https://x/api/post/doesnotexist"), env);
    assert.equal(res.status, 404);
    const body = await res.json();
    assert.equal(body.error, "not found");
  });
});

test("nearestArea picks the closest Craigslist city", () => {
  const areas = [
    { Hostname: "vancouver", Latitude: 49.25, Longitude: -123.1 },
    { Hostname: "newyork", Latitude: 40.7, Longitude: -74.0 },
  ];
  assert.equal(nearestArea(areas, 49.28, -123.12), "vancouver");
  assert.equal(nearestArea(areas, 40.71, -74.0), "newyork");
});

test("report mails the developer, and rejects a bad posting id", async () => {
  const sent = [];
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (url, init) => { sent.push({ url, body: JSON.parse(init.body) }); return new Response("{}", { status: 200 }); };
  try {
    const env = { ...makeEnv(), RESEND_API_KEY: "k", REPORT_TO: "dev@example.com" };
    const post = (body) => worker.fetch(new Request("https://x/api/report", { method: "POST", body: JSON.stringify(body) }), env);
    const ok = await post({ kind: "block", uuid: "abc-123", title: "Bike", url: "https://vancouver.craigslist.org/x", reason: "Scam" });
    assert.equal(ok.status, 200);
    assert.equal(sent.length, 1);
    assert.equal(sent[0].url, "https://api.resend.com/emails");
    assert.equal(sent[0].body.to, "dev@example.com");
    assert.match(sent[0].body.subject, /block: Bike/);
    assert.match(sent[0].body.text, /Reason: Scam/);
    assert.equal((await post({ uuid: "../etc" })).status, 400);
    assert.equal(sent.length, 1);
  } finally {
    globalThis.fetch = realFetch;
  }
});

test("a plain search returns one of each repeated ad, with city, offset and upstream total", async () => {
  const raw = [
    [1000, 0, 1, 5, "0:0~49~-123", "x", [10, "$5"], [13, "uuid-1"], "Cheap thing"],
    [1001, 0, 1, 5, "0:0~49~-123", "x", [10, "$5"], [13, "uuid-2"], "Cheap thing"],
    [1002, 0, 1, 9, "0:0~49~-123", "x", [10, "$9"], [13, "uuid-3"], "Other thing"],
  ];
  const real = globalThis.fetch;
  const payload = { data: { items: raw, totalResultCount: raw.length, location: { city: "vancouver" }, decode: { minPostingId: 0, minPostedDate: 0, locationDescriptions: [] } } };
  globalThis.fetch = async () => Response.json(payload);
  try {
    const res = await worker.fetch(new Request("https://x/api/search?city=vancouver"), makeEnv());
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.deepEqual(body.items.map((i) => i.id), [1000, 1002]);
    assert.equal(body.total, 3, "total is Craigslist's own count, not the deduplicated one");
    assert.equal(body.city, "vancouver");
    assert.equal(body.offset, 0);
  } finally {
    globalThis.fetch = real;
  }
});

test("post lookup with a non-JSON upstream reply returns 502, not a crash", async () => {
  const env = makeEnv();
  await withFetch(async () => new Response("<html>Service Unavailable</html>", { status: 503 }), async () => {
    const res = await worker.fetch(new Request("https://x/api/post/abc-uuid"), env);
    assert.equal(res.status, 502);
    const body = await res.json();
    assert.equal(body.error, "upstream refused the post");
  });
});

test("opening a post sanitises its body and expands image tokens to full-size URLs", async () => {
  let fetched = "";
  const real = globalThis.fetch;
  globalThis.fetch = async (url) => {
    fetched = String(url);
    return Response.json({ data: { items: [{ id: 1000, body: "Sleek desk<br>\nPrice: $70", images: ["3:00J0J_abc"] }] } });
  };
  try {
    const res = await worker.fetch(new Request("https://x/api/post/abc-uuid"), makeEnv());
    assert.equal(res.status, 200);
    assert.ok(fetched.includes("/abc-uuid?cc=US"), fetched);
    const body = await res.json();
    assert.equal(body.body, "Sleek desk\nPrice: $70");
    assert.deepEqual(body.images, ["https://images.craigslist.org/00J0J_abc_600x450.jpg"]);
  } finally {
    globalThis.fetch = real;
  }
});

test("paging asks Craigslist for the batch starting at the offset, 360 at a time", async () => {
  let fetched = "";
  const real = globalThis.fetch;
  globalThis.fetch = async (url) => {
    fetched = String(url);
    return Response.json({ data: { items: [], totalResultCount: 0, location: {}, decode: { minPostingId: 0, minPostedDate: 0, locationDescriptions: [] } } });
  };
  try {
    const res = await worker.fetch(new Request("https://x/api/search?city=vancouver&offset=360"), makeEnv({ areaId: 54321 }));
    assert.equal(res.status, 200);
    assert.ok(fetched.includes("batch=54321-360-360-0-0"), fetched);
    const body = await res.json();
    assert.equal(body.offset, 360);
  } finally {
    globalThis.fetch = real;
  }
});

test("a typed search is sent to Craigslist with its words and category intact", async () => {
  let fetched = "";
  const real = globalThis.fetch;
  globalThis.fetch = async (url) => {
    fetched = String(url);
    return Response.json({ data: { items: [], totalResultCount: 0, location: {}, decode: { minPostingId: 0, minPostedDate: 0, locationDescriptions: [] } } });
  };
  try {
    const res = await worker.fetch(new Request("https://x/api/search?city=vancouver&q=bike"), makeEnv({ areaId: 54321 }));
    assert.equal(res.status, 200);
    assert.ok(fetched.includes("query=bike"), fetched);
    assert.ok(fetched.includes("searchPath=sss"), fetched);
    assert.ok(fetched.includes("batch=54321-0-360-0-0"), fetched);
  } finally {
    globalThis.fetch = real;
  }
});

test("/api/cities lists each area by slug, preferring the short name", async () => {
  const areas = [
    { Hostname: "vancouver", AreaID: 1, ShortDescription: "Vancouver", Description: "Vancouver BC" },
    { Hostname: "boise", AreaID: 2, ShortDescription: "", Description: "Boise" },
  ];
  const real = globalThis.fetch;
  globalThis.fetch = async () => Response.json(areas);
  try {
    const res = await worker.fetch(new Request("https://x/api/cities"), makeEnv());
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), [
      { slug: "vancouver", name: "Vancouver" },
      { slug: "boise", name: "Boise" },
    ]);
  } finally {
    globalThis.fetch = real;
  }
});

test("an unreachable Craigslist answers with JSON, not a thrown error", async () => {
  const real = globalThis.fetch, log = console.error;
  globalThis.fetch = async () => { throw new Error("offline"); };
  console.error = () => {};
  try {
    const res = await worker.fetch(new Request("https://x/api/post/abc"), makeEnv());
    assert.equal(res.status, 502);
    assert.ok((await res.json()).error);
  } finally {
    globalThis.fetch = real;
    console.error = log;
  }
});
