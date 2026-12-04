import assert from "node:assert/strict";
import test from "node:test";
import { testApp } from "./test-app.ts";

const NOTE = "Jon in chat: approved, send that note to Michael";

async function bot(scopes = ["read", "write", "body"]) {
  const app = await testApp();
  const session = await app.login();
  const created = await app.call("/v1/bots", { token: session, body: { name: "grok", scopes } });
  assert.equal(created.status, 201, created.text);
  return { app, session, token: String(created.json.token) };
}

test("add_contact is a bot operation: validate, dedupe, audit, and the kill switch", async () => {
  const { app, session, token } = await bot();
  assert.equal((await app.call("/v1/bot/contacts", { token: "agent-token", body: { email: "rabbitfne@gmail.com", name: "Michael" } })).status, 403);
  assert.equal((await app.call("/v1/bot/contacts", { token, body: { email: "not an email" } })).status, 400);

  const added = await app.call("/v1/bot/contacts", { token, body: { email: "RabbitFNE@gmail.com", name: "Michael Wells", note: "dock" } });
  assert.equal(added.status, 201, added.text);
  assert.equal(added.json.result, "added");
  const contact = added.json.contact as { email: string; source: string; verified: boolean; badge: string; addedBy: string };
  assert.equal(contact.email, "rabbitfne@gmail.com");
  assert.equal(contact.source, "assistant");
  assert.equal(contact.verified, false);
  assert.equal(contact.badge, "added by assistant");
  assert.equal(contact.addedBy, "bot:grok");

  await app.store.putContact({ email: "ada@example.com", name: "Ada", pgpPublicKey: "ADA-KEY" });
  const duplicate = await app.call("/v1/bot/contacts", { token, body: { email: "ada@example.com", name: "Changed" } });
  assert.equal(duplicate.status, 200, duplicate.text);
  assert.equal(duplicate.json.result, "duplicate");
  assert.equal((await app.store.getContact("ada@example.com"))?.name, "Ada");
  assert.equal((await app.store.getContact("ada@example.com"))?.pgpPublicKey, "ADA-KEY");
  assert.equal((await app.call("/v1/bot/contacts/remove", { token, body: { email: "ada@example.com" } })).status, 403);
  assert.equal((await app.store.getContact("ada@example.com"))?.pgpPublicKey, "ADA-KEY");

  const blocked = await app.call("/v1/bot/contacts", { token, body: { email: "noreply@gmail.com" } });
  assert.equal(blocked.status, 403, blocked.text);
  const lookalike = await app.call("/v1/bot/contacts", { token, body: { email: "bob@cyberphysical.com" } });
  assert.equal(lookalike.status, 403, lookalike.text);

  const listed = await app.call("/v1/contacts", { token: session });
  assert.equal(listed.status, 200, listed.text);
  assert.equal(JSON.stringify(listed.json).includes("ADA-KEY"), false);
  assert.match(JSON.stringify(listed.json), /added by assistant/);

  const audit = (await app.store.listAudit(50)).filter((event) => event.action === "contact.add" || event.action === "contact.remove");
  assert.ok(audit.length >= 3);
  assert.ok(audit.every((event) => event.actor === "bot:grok"));
  assert.ok(audit.some((event) => event.outcome === "added" && event.detail === "email:rabbitfne@gmail.com"));
  assert.ok(audit.some((event) => event.outcome === "blocked" && (event.detail ?? "").includes("noreply@gmail.com")));
  assert.equal(JSON.stringify(audit).includes(token), false);
  assert.equal(JSON.stringify(audit).includes("dock"), false);

  await app.call("/v1/bots/kill-switch", { token: session, body: { on: true } });
  const off = await app.call("/v1/bot/contacts", { token, body: { email: "other@gmail.com" } });
  assert.equal(off.status, 401);
  assert.equal(off.json.error, "Bot access is switched off");
  assert.equal(await app.store.getContact("other@gmail.com"), null);
  const removeOff = await app.call("/v1/bot/contacts/remove", { token, body: { email: "rabbitfne@gmail.com" } });
  assert.equal(removeOff.status, 401);
  assert.equal((await app.store.getContact("rabbitfne@gmail.com"))?.source, "assistant");
});

test("the contact add rate limit is the HTTP 429 from the mailbox limits", async () => {
  const app = await testApp({ deps: { assistantContactLimits: { perHour: 1, perDay: 2 } } });
  const session = await app.login();
  const created = await app.call("/v1/bots", { token: session, body: { name: "grok", scopes: ["read", "write"] } });
  const token = String(created.json.token);
  assert.equal((await app.call("/v1/bot/contacts", { token, body: { email: "one@gmail.com", name: "One" } })).status, 201);
  const second = await app.call("/v1/bot/contacts", { token, body: { email: "two@gmail.com" } });
  assert.equal(second.status, 429, second.text);
  assert.equal(await app.store.getContact("two@gmail.com"), null);
  const audit = (await app.store.listAudit(20)).find((event) => event.outcome === "rate_limited");
  assert.equal(audit?.action, "contact.add");
  assert.equal(audit?.actor, "bot:grok");
  assert.match(audit?.detail ?? "", /email:two@gmail.com/);
});

test("drafting to an assistant-added contact is allowed, and sending still needs Jon", async () => {
  const { app, session, token } = await bot();
  const before = await app.call("/v1/drafts", { token, body: { to: ["rabbitfne@gmail.com"], subject: "Hello", text: "Hi Michael." } });
  assert.equal(before.status, 403);
  assert.match(before.text, /not a known correspondent/);

  assert.equal((await app.call("/v1/bot/contacts", { token, body: { email: "rabbitfne@gmail.com", name: "Michael Wells" } })).status, 201);
  const draft = await app.call("/v1/drafts", { token, body: { to: ["rabbitfne@gmail.com"], subject: "Hello", text: "Hi Michael." } });
  assert.equal(draft.status, 201, draft.text);
  const id = (draft.json.draft as { id: string }).id;
  assert.equal((await app.call(`/v1/drafts/${id}/approve-and-send`, { token, body: { approvalToken: "apv_no" } })).status, 403);
  assert.equal(app.sender.sent.length, 0);

  const minted = await app.call(`/v1/drafts/${id}/approval`, { token: session, body: await app.review(id) });
  assert.equal(minted.status, 200, minted.text);
  const sent = await app.call(`/v1/drafts/${id}/approve-and-send`, { token: session, body: { approvalToken: minted.json.approvalToken } });
  assert.equal(sent.status, 200, sent.text);
  assert.equal(app.sender.sent.length, 1);
  assert.deepEqual(app.sender.sent[0]?.to.map((item) => item.email), ["rabbitfne@gmail.com"]);
});

test("a waived send-new window cannot mail an assistant-added contact; Jon's chat approval can", async () => {
  const { app, session, token } = await bot(["read", "write", "body", "send-approved"]);
  assert.equal((await app.call("/v1/bot/contacts", { token, body: { email: "rabbitfne@gmail.com", name: "Michael Wells" } })).status, 201);

  const waivedAt = new Date(Date.now() + 3_600_000).toISOString();
  assert.equal(
    (await app.call("/v1/bots/grok/send-window", { token: session, body: { perHour: 30, perDay: 100, expiresAt: waivedAt, approvalRequired: false } })).status,
    200,
  );
  const waived = await app.call("/v1/bot/send-new", { token, body: { to: ["rabbitfne@gmail.com"], subject: "Hello", text: "Hi Michael, from the dock." } });
  assert.equal(waived.status, 201, waived.text);
  assert.equal(waived.json.approvalRequired, false);
  const review = await app.call("/v1/bot/send-new", { token, body: { draftId: waived.json.draftId } });
  assert.equal(review.json.sendable, false);
  assert.match(JSON.stringify(review.json.recipientRefusals), /assistant-added contact/);
  const refused = await app.call("/v1/bot/send-new", { token, body: { draftId: waived.json.draftId, contentHash: waived.json.contentHash } });
  assert.equal(refused.status, 403, refused.text);
  assert.equal(app.sender.sent.length, 0);

  assert.equal((await app.call("/v1/bots/grok/send-window", { token: session, body: { perHour: 30, perDay: 100, expiresAt: waivedAt, approvalRequired: true } })).status, 200);
  const composed = await app.call("/v1/bot/send-new", { token, body: { to: ["rabbitfne@gmail.com"], subject: "Hello again", text: "Hi Michael, Jon here." } });
  assert.equal(composed.status, 201, composed.text);
  const bare = await app.call("/v1/bot/send-new", { token, body: { draftId: composed.json.draftId, contentHash: composed.json.contentHash } });
  assert.equal(bare.status, 403);
  const approved = await app.call("/v1/bot/send-new", {
    token,
    body: { draftId: composed.json.draftId, contentHash: composed.json.contentHash, approvalNote: NOTE },
  });
  assert.equal(approved.status, 200, approved.text);
  assert.equal(approved.json.approval, "chat");
  assert.equal(app.sender.sent.length, 1);
});
