import assert from "node:assert/strict";
import test from "node:test";
import { SEARCH_CONTEXT_CONCURRENCY, type Mailbox, type ViewOptions } from "./mailbox.ts";
import { mapPool } from "./pool.ts";
import { memoryWorld } from "./testing.ts";
import type { MessageView, StoredMessage } from "./types.ts";

function rawMail(n: number, fields: { subject?: string; body?: string; date?: Date } = {}): Buffer {
  const date = fields.date ?? new Date(Date.UTC(2026, 8, 1, 12, 0, n));
  return Buffer.from(
    [
      `From: Sender ${n} <sender${n}@example.com>`,
      "To: Jon Hebert <lojo@cyberphysical.us>",
      `Subject: ${fields.subject ?? `Note ${n}`}`,
      `Date: ${date.toUTCString()}`,
      `Message-ID: <search-${n}@example.com>`,
      "MIME-Version: 1.0",
      "Content-Type: text/plain; charset=utf-8",
      "",
      fields.body ?? `Ordinary body ${n} with enough text to pass the snippet window.`,
      "",
    ].join("\r\n"),
  );
}

/** The pre-concurrency keyword scan, used as the oracle for identical results. */
async function sequentialSearch(
  mailbox: Mailbox,
  messages: StoredMessage[],
  query: string,
  opts: ViewOptions,
): Promise<MessageView[]> {
  const terms = query.toLowerCase().split(/\s+/).filter(Boolean);
  const hits: StoredMessage[] = [];
  for (const message of messages) {
    const opened = opts.withBody ? await mailbox.openMessage(message) : null;
    const context = opts.withContext && !opened ? await mailbox.contextText(message) : null;
    const haystack = [
      message.subject,
      message.from.email,
      message.from.name ?? "",
      message.snippet,
      message.labels.join(" "),
      opened?.text ?? context ?? "",
      opened?.ai?.summary ?? "",
    ]
      .join("\n")
      .toLowerCase();
    if (terms.every((term) => haystack.includes(term))) hits.push(message);
  }
  return Promise.all(hits.slice(0, 50).map((message) => mailbox.present(message, opts)));
}

test("mapPool keeps input order and never exceeds the concurrency limit", async () => {
  let inFlight = 0;
  let max = 0;
  const items = Array.from({ length: 40 }, (_, i) => i);
  const out = await mapPool(items, 5, async (item) => {
    inFlight += 1;
    max = Math.max(max, inFlight);
    await new Promise((resolve) => setTimeout(resolve, 5));
    inFlight -= 1;
    return item * 2;
  });
  assert.deepEqual(out, items.map((item) => item * 2));
  assert.equal(max, 5);
});

test("keyword search with AI context matches the sequential scan, including order and caps", async () => {
  const w = await memoryWorld({ unlocked: false, llm: null });
  for (let i = 0; i < 60; i++) {
    const contextOnly = i % 7 === 0;
    const subjectHit = i % 5 === 0;
    await w.ingest(
      rawMail(i, {
        subject: subjectHit ? `Lease packet ${i}` : `Note ${i}`,
        body: contextOnly
          ? `${"Padding sentence so the token sits past the snippet window. ".repeat(6)}\nCONTEXTONLY`
          : `${"Padding sentence so the body is longer than the snippet window. ".repeat(6)}\nOrdinary close.`,
        date: new Date(Date.UTC(2026, 8, 1, 12, 0, i)),
      }),
    );
  }

  const listed = await w.store.listMessages({ limit: 1000 });
  const opts: ViewOptions = { withContext: true };
  for (const query of ["lease", "CONTEXTONLY", "lease CONTEXTONLY", "sender3@example.com", "missing-term"]) {
    const expected = await sequentialSearch(w.mailbox, listed, query, opts);
    const actual = await w.mailbox.search(query, "keyword", opts);
    assert.deepEqual(
      actual.map((view) => view.id),
      expected.map((view) => view.id),
      query,
    );
    assert.deepEqual(actual, expected, query);
  }

  const capped = await w.mailbox.search("example.com", "keyword", opts);
  const sequentialCapped = await sequentialSearch(w.mailbox, listed, "example.com", opts);
  assert.equal(capped.length, 50);
  assert.deepEqual(
    capped.map((view) => view.id),
    sequentialCapped.map((view) => view.id),
  );

  const metadataOnly = await w.mailbox.search("CONTEXTONLY", "keyword", {});
  assert.deepEqual(metadataOnly, []);
});

test("keyword search still scans at most 1,000 messages, newest first", async () => {
  const w = await memoryWorld({ unlocked: false, llm: null });
  const { message } = await w.ingest(rawMail(0, { subject: "seed", date: new Date(Date.UTC(2025, 0, 1)) }));
  for (let i = 0; i < 1001; i++) {
    await w.store.putMessage({
      ...message,
      id: `msg_scan_${String(i).padStart(4, "0")}`,
      rfcMessageId: `scan-${i}@example.com`,
      threadId: `thr_scan_${i}`,
      subject: i === 0 ? "OLDONLYTOKEN" : i === 1000 ? "NEWONLYTOKEN" : `scan ${i}`,
      date: new Date(Date.UTC(2026, 0, 1, 0, 0, i)).toISOString(),
      snippet: `scan ${i}`,
      labels: [],
      aiContextKey: undefined,
    });
  }
  const listed = await w.store.listMessages({ limit: 1000 });
  assert.equal(listed.length, 1000);
  assert.equal(listed[0]?.subject, "NEWONLYTOKEN");
  assert.equal((await w.mailbox.search("NEWONLYTOKEN")).length, 1);
  assert.equal((await w.mailbox.search("OLDONLYTOKEN")).length, 0);
});

test("AI-context reads during search stay within SEARCH_CONTEXT_CONCURRENCY", async () => {
  assert.equal(SEARCH_CONTEXT_CONCURRENCY, 24);
  const w = await memoryWorld({ unlocked: false, llm: null });
  for (let i = 0; i < 48; i++) {
    await w.ingest(
      rawMail(i, {
        body: `${"Padding sentence so the token sits past the snippet window. ".repeat(6)}\nCONCURTOKEN-${String(i).padStart(2, "0")}`,
      }),
    );
  }

  let inFlight = 0;
  let max = 0;
  const innerGet = w.blobs.get.bind(w.blobs);
  w.blobs.get = async (key: string) => {
    if (!key.startsWith("ai-context/")) return innerGet(key);
    inFlight += 1;
    max = Math.max(max, inFlight);
    await new Promise((resolve) => setTimeout(resolve, 15));
    try {
      return await innerGet(key);
    } finally {
      inFlight -= 1;
    }
  };

  const hits = await w.mailbox.search("CONCURTOKEN-03", "keyword", { withContext: true });
  assert.equal(hits.length, 1);
  assert.ok(max > 1, `expected concurrent reads, saw max ${max}`);
  assert.ok(max <= SEARCH_CONTEXT_CONCURRENCY, `concurrency ${max} exceeded ${SEARCH_CONTEXT_CONCURRENCY}`);
});

test("search reuses AI context fetched during the scan when presenting hits", async () => {
  const w = await memoryWorld({ unlocked: false, llm: null });
  for (let i = 0; i < 12; i++) {
    await w.ingest(
      rawMail(i, {
        subject: i < 5 ? `Lease packet ${i}` : `Note ${i}`,
        body: `${"Padding sentence so the token sits past the snippet window. ".repeat(6)}\nREUSETOKEN-${String(i).padStart(2, "0")}`,
      }),
    );
  }

  const gets = new Map<string, number>();
  const innerGet = w.blobs.get.bind(w.blobs);
  w.blobs.get = async (key: string) => {
    if (key.startsWith("ai-context/")) gets.set(key, (gets.get(key) ?? 0) + 1);
    return innerGet(key);
  };

  const hits = await w.mailbox.search("lease", "keyword", { withContext: true });
  assert.equal(hits.length, 5);
  for (const hit of hits) {
    assert.match(hit.contextText ?? "", /REUSETOKEN-/);
  }
  assert.ok(gets.size >= hits.length, "scan should read context for messages that have it");
  for (const [key, count] of gets) {
    assert.equal(count, 1, `${key} was read ${count} times`);
  }
});

test("search timing logs omit the query and message text", async () => {
  const logs: Array<Record<string, unknown>> = [];
  const query = "UNIQUE-QUERY-TOKEN-NOT-FOR-LOGS";
  const w = await memoryWorld({
    unlocked: false,
    llm: null,
    deps: {
      requestId: () => "req-search-timing",
      searchLog: (entry) => logs.push({ ...entry }),
    },
  });
  await w.ingest(
    rawMail(1, {
      subject: "Lease packet",
      body: `${"Padding sentence so the token sits past the snippet window. ".repeat(6)}\nCODEWORD-ZEBRA`,
    }),
  );
  const hits = await w.mailbox.search(query, "keyword", { withContext: true });
  assert.equal(hits.length, 0);
  assert.equal(logs.length, 1);
  const entry = logs[0] ?? {};
  assert.equal(entry.requestId, "req-search-timing");
  assert.deepEqual(Object.keys(entry).sort(), [
    "contextAvgMs",
    "contextReads",
    "contextTotalMs",
    "listMs",
    "matchMs",
    "presentMs",
    "requestId",
  ]);
  const logged = JSON.stringify(logs);
  assert.equal(logged.includes(query), false);
  assert.equal(logged.includes("CODEWORD-ZEBRA"), false);
  assert.equal(logged.includes("Lease packet"), false);
});
