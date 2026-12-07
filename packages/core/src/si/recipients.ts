import { MailError } from "../errors.ts";
import { cleanEmail } from "../mime/compose.ts";
import type { Address, RecipientOrigin } from "../types.ts";

const ADDRESS = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
const HEADER = /^(to|cc|bcc)\s*:\s*(.*)$/i;

export interface ReplyModelRecipients {
  ok: true;
  text: string;
  to: string[];
  cc: string[];
  bcc: string[];
}

export type ReplyModelParse = ReplyModelRecipients | { ok: false };

/** From, To, and Cc of the messages being answered. Bcc is never on a received message. */
export function participantEmails(messages: readonly { from: Address; to: Address[]; cc: Address[] }[]): Set<string> {
  const out = new Set<string>();
  for (const message of messages) {
    for (const address of [message.from, ...message.to, ...message.cc]) {
      const email = address.email.trim().toLowerCase();
      if (email) out.add(email);
    }
  }
  return out;
}

/** Addresses in text Jon wrote (the reply instruction, or the compose fields). */
export function emailsTypedIn(text: string | undefined): string[] {
  if (!text) return [];
  return [...text.matchAll(ADDRESS)].map((match) => match[0] ?? "").filter(Boolean);
}

function keepEmail(value: string): string | null {
  const found = value.match(ADDRESS);
  const email = found?.[0] ?? value.trim();
  if (!email) return null;
  try {
    return cleanEmail(email);
  } catch (error) {
    if (error instanceof MailError) return null;
    throw error;
  }
}

function emailsIn(value: unknown): string[] {
  if (typeof value === "string") {
    const email = keepEmail(value);
    return email ? [email] : [];
  }
  if (!value || typeof value !== "object") return [];
  const email = (value as { email?: unknown }).email;
  if (typeof email !== "string") return [];
  const kept = keepEmail(email);
  return kept ? [kept] : [];
}

function emailList(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap((item) => emailsIn(item));
}

/**
 * A reply the model returned. A leading To/Cc/Bcc block, or JSON `{ text, to, cc, bcc }`,
 * is the model adding recipients. An address mentioned only in the body is not a recipient.
 * JSON without a body is refused, the same as any other unusable reply.
 */
export function parseReplyModelOutput(raw: string): ReplyModelParse {
  const trimmed = raw.trim();
  if (!trimmed) return { ok: false };
  if (trimmed.startsWith("{")) return parseJsonReply(trimmed);
  return parseHeaderReply(trimmed);
}

function parseJsonReply(raw: string): ReplyModelParse {
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return { ok: false };
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return { ok: false };
  const row = parsed as { text?: unknown; body?: unknown; to?: unknown; cc?: unknown; bcc?: unknown };
  const text = typeof row.text === "string" ? row.text : typeof row.body === "string" ? row.body : "";
  const body = text.trim();
  if (!body || body.startsWith("{")) return { ok: false };
  return { ok: true, text: body, to: emailList(row.to), cc: emailList(row.cc), bcc: emailList(row.bcc) };
}

function pushHeader(field: string, found: string[], to: string[], cc: string[], bcc: string[]): boolean {
  switch (field) {
    case "to":
      to.push(...found);
      return true;
    case "cc":
      cc.push(...found);
      return true;
    case "bcc":
      bcc.push(...found);
      return true;
    default:
      return false;
  }
}

function parseHeaderReply(raw: string): ReplyModelRecipients {
  const lines = raw.split(/\r?\n/);
  const to: string[] = [];
  const cc: string[] = [];
  const bcc: string[] = [];
  let index = 0;
  while (index < lines.length) {
    const match = HEADER.exec((lines[index] ?? "").trim());
    if (!match) break;
    const found = [...(match[2] ?? "").matchAll(ADDRESS)].map((item) => keepEmail(item[0] ?? "")).filter((item): item is string => item !== null);
    if (!pushHeader((match[1] ?? "").toLowerCase(), found, to, cc, bcc)) break;
    index += 1;
  }
  if (index > 0 && (lines[index] ?? "").trim() === "") index += 1;
  const text = (index > 0 ? lines.slice(index).join("\n") : raw).trim();
  return { ok: true, text, to, cc, bcc };
}

function originOf(email: string, thread: Set<string>, userTyped: Set<string>): RecipientOrigin {
  const key = email.trim().toLowerCase();
  if (thread.has(key)) return "thread";
  if (userTyped.has(key)) return "user";
  return "assistant";
}

function withOrigin(address: Address, origin: RecipientOrigin): Address {
  const tagged: Address = { email: address.email, origin };
  if (address.name) tagged.name = address.name;
  return tagged;
}

export interface TaggedRecipients {
  to: Address[];
  cc: Address[];
  bcc: Address[];
  assistantAddedRecipients: string[];
}

/** Marks every address. An assistant-added one is kept and listed, never dropped. */
export function tagRecipients(input: {
  to: readonly Address[];
  cc: readonly Address[];
  bcc?: readonly Address[];
  threadParticipants: readonly string[];
  userTyped: readonly string[];
}): TaggedRecipients {
  const thread = new Set(input.threadParticipants.map((email) => email.trim().toLowerCase()).filter(Boolean));
  const typed = new Set(input.userTyped.map((email) => email.trim().toLowerCase()).filter(Boolean));
  const to = input.to.map((address) => withOrigin(address, originOf(address.email, thread, typed)));
  const cc = input.cc.map((address) => withOrigin(address, originOf(address.email, thread, typed)));
  const bcc = (input.bcc ?? []).map((address) => withOrigin(address, originOf(address.email, thread, typed)));
  return { to, cc, bcc, assistantAddedRecipients: addedFrom(to, cc, bcc) };
}

/**
 * Thread recipients stay. Recipients the model added are appended, then tagged.
 * `skip` drops the mailbox's own addresses the model tried to add back.
 */
export function mergeReplyRecipients(input: {
  threadTo: readonly Address[];
  threadCc: readonly Address[];
  threadBcc?: readonly Address[];
  modelTo: readonly string[];
  modelCc: readonly string[];
  modelBcc: readonly string[];
  threadParticipants: readonly string[];
  userTyped: readonly string[];
  skip?: readonly string[];
}): TaggedRecipients {
  const skip = new Set((input.skip ?? []).map((email) => email.trim().toLowerCase()).filter(Boolean));
  const seen = new Set<string>();
  const to: Address[] = [];
  const cc: Address[] = [];
  const bcc: Address[] = [];
  const push = (list: Address[], address: Address) => {
    const key = address.email.trim().toLowerCase();
    if (!key || skip.has(key) || seen.has(key)) return;
    seen.add(key);
    list.push(address.name ? { email: address.email, name: address.name } : { email: address.email });
  };
  for (const address of input.threadTo) push(to, address);
  for (const address of input.threadCc) push(cc, address);
  for (const address of input.threadBcc ?? []) push(bcc, address);
  for (const email of input.modelTo) {
    const kept = keepEmail(email);
    if (kept) push(to, { email: kept });
  }
  for (const email of input.modelCc) {
    const kept = keepEmail(email);
    if (kept) push(cc, { email: kept });
  }
  for (const email of input.modelBcc) {
    const kept = keepEmail(email);
    if (kept) push(bcc, { email: kept });
  }
  return tagRecipients({ to, cc, bcc, threadParticipants: input.threadParticipants, userTyped: input.userTyped });
}

/**
 * Keeps an origin already stored on a draft. A thread participant is always `thread`.
 * A new address is `user` when Jon typed it and `assistant` when an assistant did.
 */
export function retagRecipients(input: {
  previous: readonly Address[];
  to: readonly Address[];
  cc: readonly Address[];
  bcc?: readonly Address[];
  threadParticipants: readonly string[];
  userTyped: boolean;
}): TaggedRecipients {
  const thread = new Set(input.threadParticipants.map((email) => email.trim().toLowerCase()).filter(Boolean));
  const prior = new Map<string, RecipientOrigin | undefined>();
  for (const address of input.previous) prior.set(address.email.trim().toLowerCase(), address.origin);
  const tag = (address: Address): Address => {
    const key = address.email.trim().toLowerCase();
    const kept = prior.get(key);
    let origin: RecipientOrigin;
    if (thread.has(key)) origin = "thread";
    else if (kept === "user" || kept === "assistant") origin = kept;
    else origin = input.userTyped ? "user" : "assistant";
    return withOrigin(address, origin);
  };
  const to = input.to.map(tag);
  const cc = input.cc.map(tag);
  const bcc = (input.bcc ?? []).map(tag);
  return { to, cc, bcc, assistantAddedRecipients: addedFrom(to, cc, bcc) };
}

export function addedFrom(...lists: readonly (readonly Address[])[]): string[] {
  const out: string[] = [];
  const seen = new Set<string>();
  for (const list of lists) {
    for (const address of list) {
      if (address.origin !== "assistant") continue;
      const key = address.email.trim().toLowerCase();
      if (!key || seen.has(key)) continue;
      seen.add(key);
      out.push(address.email);
    }
  }
  return out;
}
