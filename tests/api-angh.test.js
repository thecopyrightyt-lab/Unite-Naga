const test = require("node:test");
const assert = require("node:assert/strict");
const handler = require("../api/angh.js");

function responseRecorder() {
  return {
    headers: {},
    statusCode: 200,
    body: undefined,
    setHeader(name, value) { this.headers[name] = value; },
    status(code) { this.statusCode = code; return this; },
    json(body) { this.body = body; return this; }
  };
}

function request({ method = "POST", body = {}, ip = "192.0.2.10" } = {}) {
  return {
    method,
    body,
    headers: { "x-forwarded-for": ip },
    socket: { remoteAddress: ip }
  };
}

test("rejects methods other than POST", async () => {
  const res = responseRecorder();
  await handler(request({ method: "GET" }), res);
  assert.equal(res.statusCode, 405);
  assert.equal(res.headers.Allow, "POST");
  assert.equal(res.body.error, "Method not allowed.");
});

test("returns a safe setup message when the Gemini key is missing", async () => {
  const previousKey = process.env.GEMINI_API_KEY;
  delete process.env.GEMINI_API_KEY;
  const res = responseRecorder();
  try {
    await handler(request(), res);
    assert.equal(res.statusCode, 503);
    assert.match(res.body.error, /GEMINI_API_KEY/);
  } finally {
    if (previousKey === undefined) delete process.env.GEMINI_API_KEY;
    else process.env.GEMINI_API_KEY = previousKey;
  }
});

test("validates message length before contacting Gemini", async () => {
  const previousKey = process.env.GEMINI_API_KEY;
  const previousFetch = global.fetch;
  process.env.GEMINI_API_KEY = "test-only-key";
  let called = false;
  global.fetch = async () => { called = true; throw new Error("fetch should not run"); };
  const res = responseRecorder();
  try {
    await handler(request({ body: { message: " " } }), res);
    assert.equal(res.statusCode, 400);
    assert.equal(called, false);
  } finally {
    global.fetch = previousFetch;
    if (previousKey === undefined) delete process.env.GEMINI_API_KEY;
    else process.env.GEMINI_API_KEY = previousKey;
  }
});

test("sends the key server-side and returns the assistant reply", async () => {
  const previousKey = process.env.GEMINI_API_KEY;
  const previousFetch = global.fetch;
  process.env.GEMINI_API_KEY = "test-only-key";
  let captured;
  global.fetch = async (url, options) => {
    captured = { url, options };
    return {
      ok: true,
      status: 200,
      json: async () => ({
        candidates: [{ content: { parts: [{ text: "Hello from A.N.G.H." }] } }]
      })
    };
  };
  const res = responseRecorder();
  try {
    await handler(request({ body: { message: "Hello" }, ip: "192.0.2.11" }), res);
    assert.equal(res.statusCode, 200);
    assert.equal(res.body.reply, "Hello from A.N.G.H.");
    assert.equal(res.body.provider, "gemini-free-tier");
    assert.equal(captured.options.headers["x-goog-api-key"], "test-only-key");
    assert.equal(captured.options.headers["Content-Type"], "application/json");
    assert.equal(JSON.stringify(res.body).includes("test-only-key"), false);
  } finally {
    global.fetch = previousFetch;
    if (previousKey === undefined) delete process.env.GEMINI_API_KEY;
    else process.env.GEMINI_API_KEY = previousKey;
  }
});

test("does not expose upstream provider errors to the client", async () => {
  const previousKey = process.env.GEMINI_API_KEY;
  const previousFetch = global.fetch;
  process.env.GEMINI_API_KEY = "test-only-key";
  global.fetch = async () => ({
    ok: false,
    status: 500,
    json: async () => ({ error: { message: "private upstream detail" } })
  });
  const res = responseRecorder();
  try {
    await handler(request({ body: { message: "Hello" }, ip: "192.0.2.12" }), res);
    assert.equal(res.statusCode, 502);
    assert.match(res.body.error, /try again later/i);
    assert.equal(JSON.stringify(res.body).includes("private upstream detail"), false);
  } finally {
    global.fetch = previousFetch;
    if (previousKey === undefined) delete process.env.GEMINI_API_KEY;
    else process.env.GEMINI_API_KEY = previousKey;
  }
});
