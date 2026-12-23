import assert from "node:assert/strict";
import test from "node:test";
import { botBodyContext, encodeEnvelope, generateIdentity, messageBodyContext, PRESIGN_ABOVE_BYTES, sealJson, type BlobStore, type EnvelopeBlob } from "@lojo/core";
import { fixture } from "@lojo/core/testing";
import { testApp } from "./test-app.ts";

const PRESIGN_EXPIRES = 300;

function enablePresign(blobs: BlobStore): string[] {
  const keys: string[] = [];
  blobs.presignGet = async (key, expiresSeconds) => {
    keys.push(`${key}:${expiresSeconds}`);
    return `https://s3.test/get/${encodeURIComponent(key)}?e=${expiresSeconds}`;
  };
  return keys;
}

async function storeLargeBody(app: Awaited<ReturnType<typeof testApp>>, messageId: string, bodyKey: string, bytes: number): Promise<Uint8Array> {
  const sealed = await sealJson({ text: "x".repeat(bytes), html: "" }, app.publicJwk, messageBodyContext(messageId));
  const encoded = encodeEnvelope(sealed);
  await app.blobs.put(bodyKey, encoded);
  return encoded;
}

test("a small sealed body is still returned inline", async () => {
  const t = await testApp({ unlocked: false });
  enablePresign(t.blobs);
  const { message } = await t.ingest(fixture("personal.eml"));
  const sealed = await t.call(`/v1/messages/${message.id}/body`, { token: "read-token" });
  assert.equal(sealed.status, 200);
  assert.equal((sealed.json.envelope as { v: number }).v, 2);
  assert.equal(sealed.json.url, undefined);
  assert.doesNotMatch(sealed.text, /CODEWORD-ZEBRA/);
});

test("a sealed body over 4 MiB is a short-lived S3 link, not the envelope", async () => {
  const t = await testApp({ unlocked: false });
  const signed = enablePresign(t.blobs);
  const { message } = await t.ingest(fixture("personal.eml"));
  const encoded = await storeLargeBody(t, message.id, message.bodyKey, PRESIGN_ABOVE_BYTES);
  assert.ok(encoded.byteLength > PRESIGN_ABOVE_BYTES, `stored body is ${encoded.byteLength} bytes`);
  const sealed = await t.call(`/v1/messages/${message.id}/body`, { token: "read-token" });
  assert.equal(sealed.status, 200, sealed.text);
  assert.equal(sealed.json.envelope, undefined);
  assert.equal(sealed.json.size, encoded.byteLength);
  assert.equal(sealed.json.url, `https://s3.test/get/${encodeURIComponent(message.bodyKey)}?e=${PRESIGN_EXPIRES}`);
  assert.deepEqual(signed, [`${message.bodyKey}:${PRESIGN_EXPIRES}`]);
  assert.ok(sealed.text.length < 500, "the Lambda reply stays small");
});

test("a bot copy over 4 MiB is a short-lived S3 link", async () => {
  const t = await testApp({ unlocked: false, botCopies: true });
  const signed = enablePresign(t.blobs);
  const session = await t.login();
  const created = await t.call("/v1/bots", { token: session, body: { name: "grok" } });
  const token = String(created.json.token);
  const bot = await generateIdentity();
  const key = await t.call("/v1/bots/envelope-key", { method: "PUT", token: session, body: { publicJwk: bot.publicJwk } });
  const keyId = String(key.json.keyId);
  const { message } = await t.ingest(fixture("personal.eml"));
  const copyKey = message.botBodyKey ?? "";
  assert.ok(copyKey);
  const sealed = await sealJson({ text: "y".repeat(PRESIGN_ABOVE_BYTES), html: "" }, bot.publicJwk, botBodyContext(message.id, keyId));
  const encoded = encodeEnvelope(sealed);
  assert.ok(encoded.byteLength > PRESIGN_ABOVE_BYTES);
  await t.blobs.put(copyKey, encoded);
  const copy = await t.call(`/v1/messages/${message.id}/bot-copy`, { token });
  assert.equal(copy.status, 200, copy.text);
  assert.equal(copy.json.keyId, keyId);
  assert.equal(copy.json.envelope, undefined);
  assert.equal(copy.json.size, encoded.byteLength);
  assert.equal(copy.json.url, `https://s3.test/get/${encodeURIComponent(copyKey)}?e=${PRESIGN_EXPIRES}`);
  assert.deepEqual(signed, [`${copyKey}:${PRESIGN_EXPIRES}`]);
});

test("an oversized inline body is 413 too large instead of a Lambda payload overflow", async () => {
  const t = await testApp({ unlocked: false });
  const { message } = await t.ingest(fixture("personal.eml"));
  const encoded = await storeLargeBody(t, message.id, message.bodyKey, 5_000_000);
  assert.ok(encoded.byteLength > 6_000_000, `inline body is ${encoded.byteLength} bytes`);
  const sealed = await t.call(`/v1/messages/${message.id}/body`, { token: "read-token" });
  assert.equal(sealed.status, 413, sealed.text);
  assert.deepEqual(sealed.json, { error: "too large" });
  assert.equal(t.accessLog.at(-1)?.status, 413);
});

test("a small bot copy is still returned inline", async () => {
  const t = await testApp({ unlocked: false, botCopies: true });
  enablePresign(t.blobs);
  const session = await t.login();
  const created = await t.call("/v1/bots", { token: session, body: { name: "grok" } });
  const token = String(created.json.token);
  const bot = await generateIdentity();
  await t.call("/v1/bots/envelope-key", { method: "PUT", token: session, body: { publicJwk: bot.publicJwk } });
  const { message } = await t.ingest(fixture("reply.eml"));
  const copy = await t.call(`/v1/messages/${message.id}/bot-copy`, { token });
  assert.equal(copy.status, 200, copy.text);
  assert.equal((copy.json.envelope as EnvelopeBlob).v, 2);
  assert.equal(copy.json.url, undefined);
});
