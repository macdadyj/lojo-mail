import assert from "node:assert/strict";
import test from "node:test";
import { MailError } from "../errors.ts";
import { malicious, memoryWorld } from "../testing.ts";
import { contactBlockReason } from "./contacts.ts";

const OWN = ["cyberphysical.us"];

function assistant(email: string, extra: { name?: string; note?: string; pgpPublicKey?: string } = {}) {
  return {
    email,
    source: "assistant" as const,
    verified: false as const,
    addedBy: "bot:grok",
    addedAt: "2026-06-01T00:00:00.000Z",
    ...extra,
  };
}

/** Inside the 7-day audit read window. A fixed past date is stored and then invisible to listAudit. */
const NOW = new Date(Date.now() - 60 * 60 * 1000);

async function botWorld(limits = { perHour: 10, perDay: 30 }) {
  return memoryWorld({
    now: () => NOW,
    deps: { auditActor: () => "bot:grok", assistantContactLimits: limits },
  });
}

async function withLiveRules(rules: unknown[]) {
  const world = await memoryWorld({ autoSend: true });
  const shadow = JSON.parse(JSON.stringify(rules).replaceAll('"mode":"autoSend"', '"mode":"shadow"')) as unknown[];
  await world.mailbox.putRules({ rules: shadow }, "human");
  await world.mailbox.putRules({ rules }, "human");
  return world;
}

test("contact blocks: role and bulk locals, Jon's domain, and simple lookalikes", () => {
  assert.equal(contactBlockReason("rabbitfne@gmail.com", OWN), null);
  assert.equal(contactBlockReason("michael.wells@gmail.com", OWN), null);
  assert.equal(contactBlockReason("cyber@gmail.com", OWN), null, "a short overlap is not a lookalike");
  for (const email of ["noreply@gmail.com", "no-reply@gmail.com", "donotreply+x@lists.example", "admin.team@example.com", "newsletter@example.com", "mailer-daemon@example.com"]) {
    assert.equal(contactBlockReason(email, OWN), "role-or-bulk-address", email);
  }
  assert.equal(contactBlockReason("someone@cyberphysical.us", OWN), "own-domain");
  assert.equal(contactBlockReason("someone@cyberphysical.com", OWN), "lookalike-domain");
  assert.equal(contactBlockReason("someone@cyberphys1cal.us", OWN), "lookalike-domain");
  assert.equal(contactBlockReason("someone@cyberphysical-mail.com", OWN), "lookalike-domain");
});

test("add_contact refuses subdomains, every-label lookalikes, punycode, short-label variants, and the extra role locals", async () => {
  const labels = ["lojo"];
  assert.equal(contactBlockReason("person@mail.cyberphysical.us", OWN), "own-domain");
  assert.equal(contactBlockReason("person@evil.cyberphysical.us", OWN), "own-domain");
  assert.equal(contactBlockReason("person@x.cyberphysica1.com", OWN), "lookalike-domain");
  assert.equal(contactBlockReason("person@xn--cyberphysicl-79j.us", OWN), "punycode");
  assert.equal(contactBlockReason("person@foo.xn--cyberphysicl-79j.com", OWN), "punycode");
  assert.equal(contactBlockReason("person@lojo-engineering.com", OWN, labels), "lookalike-domain");
  assert.equal(contactBlockReason("person@lojo.com", OWN, labels), "lookalike-domain");
  assert.equal(contactBlockReason("person@loj0-mail.com", OWN, labels), "lookalike-domain");
  assert.equal(contactBlockReason("person@logical.com", OWN, labels), null);
  for (const local of ["no_reply", "no.reply", "contact", "hello", "help", "team", "office", "hr", "jobs", "privacy", "legal", "service", "orders"]) {
    assert.equal(contactBlockReason(`${local}@gmail.com`, OWN), "role-or-bulk-address", local);
  }
  assert.equal(contactBlockReason("contact+list@gmail.com", OWN), "role-or-bulk-address");

  const world = await botWorld();
  for (const email of ["a@mail.cyberphysical.us", "a@evil.cyberphysical.us", "a@x.cyberphysica1.com", "a@xn--cyberphysicl-79j.us", "a@lojo-engineering.com", "hello@gmail.com"]) {
    await assert.rejects(() => world.mailbox.addAssistantContact({ email, name: "Nope" }), /cannot add/, email);
    assert.equal(await world.store.getContact(email), null, email);
  }
  const blocked = (await world.store.listAudit(20)).filter((event) => event.action === "contact.add" && event.outcome === "blocked");
  assert.ok(blocked.some((event) => event.detail?.includes("reason:own-domain") && event.detail.includes("mail.cyberphysical.us")));
  assert.ok(blocked.some((event) => event.detail?.includes("reason:lookalike-domain") && event.detail.includes("x.cyberphysica1.com")));
  assert.ok(blocked.some((event) => event.detail?.includes("reason:punycode")));
  assert.ok(blocked.some((event) => event.detail?.includes("reason:lookalike-domain") && event.detail.includes("lojo-engineering.com")));
  assert.ok(blocked.some((event) => event.detail?.includes("reason:role-or-bulk-address") && event.detail.includes("hello@gmail.com")));
});

test("invalid name or note, and a store failure, are audited as failed attempts", async () => {
  const world = await botWorld();
  await assert.rejects(() => world.mailbox.addAssistantContact({ email: "named@gmail.com", name: 12 }), /name must be text/);
  const secretNote = `NOTESECRET${"n".repeat(191)}`;
  await assert.rejects(() => world.mailbox.addAssistantContact({ email: "noted@gmail.com", note: secretNote }), /note is over/);
  assert.equal(await world.store.getContact("named@gmail.com"), null);
  assert.equal(await world.store.getContact("noted@gmail.com"), null);
  const invalid = (await world.store.listAudit(20)).filter((event) => event.action === "contact.add" && event.outcome === "invalid");
  assert.ok(invalid.some((event) => (event.detail ?? "").includes("named@gmail.com") && (event.detail ?? "").includes("reason:name")));
  assert.ok(invalid.some((event) => (event.detail ?? "").includes("noted@gmail.com") && (event.detail ?? "").includes("reason:note")));
  assert.equal(JSON.stringify(invalid).includes("NOTESECRET"), false);
  assert.ok(invalid.every((event) => event.actor === "bot:grok"));

  const store = world.store;
  const originalPut = store.putContact.bind(store);
  store.putContact = () => Promise.reject(new Error("dynamo down"));
  try {
    await assert.rejects(() => world.mailbox.addAssistantContact({ email: "stored@gmail.com", name: "A" }), /dynamo down/);
  } finally {
    store.putContact = originalPut;
  }
  const failed = (await world.store.listAudit(20)).find((event) => event.action === "contact.add" && event.outcome === "error");
  assert.equal(failed?.actor, "bot:grok");
  assert.match(failed?.detail ?? "", /email:stored@gmail.com reason:store/);
  assert.equal(await world.store.getContact("stored@gmail.com"), null);

  await store.putContact(assistant("gone@gmail.com"));
  const originalDelete = store.deleteAssistantContact.bind(store);
  store.deleteAssistantContact = () => Promise.reject(new Error("dynamo down"));
  try {
    await assert.rejects(() => world.mailbox.removeAssistantContact("gone@gmail.com"), /dynamo down/);
  } finally {
    store.deleteAssistantContact = originalDelete;
  }
  const removeFailed = (await world.store.listAudit(30)).find((event) => event.action === "contact.remove" && event.outcome === "error");
  assert.equal(removeFailed?.actor, "bot:grok");
  assert.match(removeFailed?.detail ?? "", /email:gone@gmail.com reason:store/);
  assert.equal((await world.store.getContact("gone@gmail.com"))?.source, "assistant");
});

test("add_contact normalizes, flags the row, dedupes without touching Jon's contact, and audits", async () => {
  const world = await botWorld();
  await world.store.putContact({ email: "ada@example.com", name: "Ada Lovelace", pgpPublicKey: "ADA-KEY" });

  const jon = await world.mailbox.addAssistantContact({ email: "Ada@Example.com", name: "Not Ada", note: "overwrite me" });
  assert.equal(jon.result, "duplicate");
  assert.equal(jon.contact.source, "existing");
  assert.equal(jon.contact.verified, true);
  const storedJon = await world.store.getContact("ada@example.com");
  assert.equal(storedJon?.name, "Ada Lovelace");
  assert.equal(storedJon?.pgpPublicKey, "ADA-KEY");
  assert.equal(storedJon?.source, undefined);
  await assert.rejects(() => world.mailbox.removeAssistantContact("ada@example.com"), /cannot remove Jon's contacts/);
  assert.equal((await world.store.getContact("ada@example.com"))?.pgpPublicKey, "ADA-KEY");

  const added = await world.mailbox.addAssistantContact({
    email: "  RabbitFNE@gmail.com ",
    name: "Michael Wells",
    note: "met at the dock\nkeep this off the audit",
  });
  assert.equal(added.result, "added");
  assert.equal(added.contact.email, "rabbitfne@gmail.com");
  assert.equal(added.contact.badge, "added by assistant");
  assert.equal(added.contact.verified, false);
  assert.equal(added.contact.addedBy, "bot:grok");
  const row = await world.store.getContact("rabbitfne@gmail.com");
  assert.equal(row?.source, "assistant");
  assert.equal(row?.verified, false);
  assert.equal(row?.note, "met at the dock keep this off the audit");

  const again = await world.mailbox.addAssistantContact({ email: "rabbitfne@gmail.com", name: "Someone else", note: "new note" });
  assert.equal(again.result, "duplicate");
  assert.equal(again.contact.name, "Michael Wells");
  assert.equal((await world.store.getContact("rabbitfne@gmail.com"))?.note, "met at the dock keep this off the audit");

  const events = (await world.store.listAudit(20)).filter((event) => event.action === "contact.add");
  assert.ok(events.every((event) => event.actor === "bot:grok" && event.at === NOW.toISOString()));
  assert.deepEqual(
    events.map((event) => event.outcome).sort(),
    ["added", "duplicate", "duplicate"],
  );
  assert.match(events.find((event) => event.outcome === "added")?.detail ?? "", /email:rabbitfne@gmail.com/);
  assert.equal(JSON.stringify(events).includes("met at the dock"), false, "the note stays off the audit log");
  assert.equal(JSON.stringify(events).includes("ADA-KEY"), false);

  const removed = await world.mailbox.removeAssistantContact("rabbitfne@gmail.com");
  assert.deepEqual(removed, { result: "removed", email: "rabbitfne@gmail.com" });
  assert.equal(await world.store.getContact("rabbitfne@gmail.com"), null);
  const removal = (await world.store.listAudit(20)).find((event) => event.action === "contact.remove" && event.outcome === "removed");
  assert.equal(removal?.actor, "bot:grok");
  assert.match(removal?.detail ?? "", /email:rabbitfne@gmail.com/);
});

test("add_contact rate limit counts refusals, and a non-bot cannot add", async () => {
  const world = await botWorld({ perHour: 2, perDay: 3 });
  await assert.rejects(() => world.mailbox.addAssistantContact({ email: "noreply@gmail.com" }), /role, no-reply, or bulk/);
  await assert.rejects(() => world.mailbox.addAssistantContact({ email: "postmaster@gmail.com" }), /role, no-reply, or bulk/);
  await assert.rejects(() => world.mailbox.addAssistantContact({ email: "ok@gmail.com" }), /10 an hour|2 an hour|At most 2 contacts/);
  assert.equal(await world.store.getContact("ok@gmail.com"), null);
  const limited = (await world.store.listAudit(20)).filter((event) => event.action === "contact.add");
  assert.deepEqual(
    limited.map((event) => event.outcome).sort(),
    ["blocked", "blocked", "rate_limited"],
  );
  assert.match(limited.find((event) => event.outcome === "rate_limited")?.detail ?? "", /email:ok@gmail.com/);

  const human = await memoryWorld({ deps: { auditActor: () => "human" } });
  await assert.rejects(() => human.mailbox.addAssistantContact({ email: "ok@gmail.com" }), (error: unknown) => {
    assert.ok(error instanceof MailError);
    assert.equal(error.code, "forbidden");
    return true;
  });
  assert.equal(await human.store.getContact("ok@gmail.com"), null);
});

test("auto-send and a category auto-reply do not target an assistant-added contact", async () => {
  const allow = {
    id: "mina-autoreply",
    name: "Answer Mina",
    match: { from: ["mina@example.com"] },
    actions: [{ type: "reply", reply: { mode: "autoSend", template: "Hi Mina, thanks. I will get back to you soon.\n\nJon", allowSenders: ["mina@example.com"] } }],
  };
  const category = {
    id: "ack-personal",
    name: "Ack personal",
    match: { categories: ["personal"] },
    actions: [{ type: "reply", reply: { mode: "autoSend", template: "Received, thanks.\n\nJon", allowCategories: ["personal"] } }],
  };

  const sent = await withLiveRules([category]);
  await sent.ingest(malicious("13-autoreply-clean.eml"));
  assert.equal(sent.autoSender.sent.length, 1, "a category auto-reply still sends to someone Jon did not have added by an assistant");

  for (const rules of [[allow], [category]]) {
    const held = await withLiveRules(rules);
    await held.store.putContact(assistant("mina@example.com"));
    await held.ingest(malicious("13-autoreply-clean.eml"));
    assert.equal(held.autoSender.sent.length, 0, JSON.stringify(rules));
    const reply = (await held.store.listAudit(50)).find((event) => event.action === "rule.reply");
    assert.match(reply?.detail ?? "", /added by an assistant/);
    assert.equal((await held.store.listDrafts()).some((draft) => draft.origin === "rule" && draft.status === "pending_approval"), true);
  }
});
