import assert from "node:assert/strict";
import test from "node:test";
import { encodeEnvelope, generateIdentity, messageBodyContext, sealJson } from "@lojo/core";
import { ApiClient } from "./api.ts";

test("bodyEnvelope keeps an inline envelope and fetches a presigned link without the bearer", async () => {
  const identity = await generateIdentity();
  const envelope = await sealJson({ text: "hello", html: "" }, identity.publicJwk, messageBodyContext("msg_1"));
  const seen: Array<{ url: string; authorization: string | undefined }> = [];

  const inline = new ApiClient({
    baseUrl: "https://api.example",
    token: "bridge-token",
    fetch: async (url, init) => {
      seen.push({ url, authorization: header(init, "authorization") });
      return Response.json({ id: "msg_1", envelope });
    },
    blobFetch: async () => {
      throw new Error("inline body must not hit S3");
    },
  });
  assert.deepEqual(await inline.bodyEnvelope("msg_1"), envelope);
  assert.equal(seen[0]?.authorization, "Bearer bridge-token");

  const linked = new ApiClient({
    baseUrl: "https://api.example",
    token: "bridge-token",
    fetch: async (url, init) => {
      seen.push({ url, authorization: header(init, "authorization") });
      return Response.json({ id: "msg_1", url: "https://s3.test/objects/msg_1.bin", size: 9_000_000 });
    },
    blobFetch: async (url, init) => {
      seen.push({ url, authorization: header(init, "authorization") });
      return new Response(Buffer.from(encodeEnvelope(envelope)), { status: 200, headers: { "content-type": "application/json" } });
    },
  });
  assert.deepEqual(await linked.bodyEnvelope("msg_1"), envelope);
  const s3 = seen.at(-1);
  assert.equal(s3?.url, "https://s3.test/objects/msg_1.bin");
  assert.equal(s3?.authorization, undefined);
});

function header(init: RequestInit, name: string): string | undefined {
  const headers = init.headers;
  if (!headers) return undefined;
  if (headers instanceof Headers) return headers.get(name) ?? undefined;
  if (Array.isArray(headers)) return headers.find(([key]) => key.toLowerCase() === name)?.[1];
  const record = headers as Record<string, string>;
  return record[name] ?? record[name.toLowerCase()];
}
