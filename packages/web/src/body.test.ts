import assert from "node:assert/strict";
import test from "node:test";
import { generateIdentity, messageBodyContext, sealJson } from "@lojo/core/crypto";
import { envelopeFromBodyReply } from "./unlock.ts";

test("an inline body reply is used as-is", async () => {
  const identity = await generateIdentity();
  const envelope = await sealJson({ text: "hi" }, identity.publicJwk, messageBodyContext("m"));
  assert.deepEqual(await envelopeFromBodyReply({ id: "m", envelope }), envelope);
});

test("a presigned body link is fetched without credentials", async () => {
  const identity = await generateIdentity();
  const envelope = await sealJson({ text: "hi" }, identity.publicJwk, messageBodyContext("m"));
  const original = globalThis.fetch;
  const calls: Array<{ url: string; credentials: RequestCredentials | undefined; authorization: string | null }> = [];
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input);
    const headers = new Headers(init?.headers);
    calls.push({ url, credentials: init?.credentials, authorization: headers.get("authorization") });
    return new Response(JSON.stringify(envelope), { status: 200, headers: { "content-type": "application/json" } });
  }) as typeof fetch;
  try {
    const opened = await envelopeFromBodyReply({ id: "m", url: "https://s3.test/objects/m.bin", size: 8_000_000 });
    assert.deepEqual(opened, envelope);
    assert.equal(calls.length, 1);
    assert.equal(calls[0]?.url, "https://s3.test/objects/m.bin");
    assert.equal(calls[0]?.credentials, "omit");
    assert.equal(calls[0]?.authorization, null);
  } finally {
    globalThis.fetch = original;
  }
});
