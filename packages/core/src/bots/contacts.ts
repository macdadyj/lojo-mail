import { MailError } from "../errors.ts";
import { utcDay } from "../ids.ts";
import { cleanHeaderValue } from "../mime/compose.ts";
import type { MailStore } from "../store/types.ts";
import type { Contact, LojoConfig } from "../types.ts";

/**
 * How many contacts one assistant may add. Defaults are 10 an hour and 30 a
 * day. Override on the API process with LOJO_ASSISTANT_CONTACT_PER_HOUR and
 * LOJO_ASSISTANT_CONTACT_PER_DAY (whole numbers, hour not above day). Those
 * variables are not in Terraform; unset means these defaults, and setting
 * them on the Lambda by hand shows up as drift on the next apply.
 */
export interface AssistantContactLimits {
  perHour: number;
  perDay: number;
}

export const DEFAULT_ASSISTANT_CONTACT_LIMITS: AssistantContactLimits = { perHour: 10, perDay: 30 };
const MAX_ASSISTANT_CONTACT_LIMITS: AssistantContactLimits = { perHour: 100, perDay: 500 };

const NAME_MAX = 120;
const NOTE_MAX = 200;

/**
 * Local parts an assistant may not add. Role, bulk, and no-reply mailboxes,
 * including plus-tags and dotted suffixes (`noreply+x`, `admin.team`).
 * Documented in docs/BOT.md. Deliberately a fixed list, not a model judgment.
 */
const BLOCKED_LOCAL =
  /^(no-?reply|do-?not-?reply|donotreply|mailer-daemon|postmaster|hostmaster|webmaster|abuse|security|admin|administrator|root|info|support|sales|marketing|billing|newsletter|news|notify|notifications?|alerts?|bounce|bounces|list|listserv|majordomo|announce|daemon|robot|nobody|null|unsubscribe|unsub)([+._-].*)?$/i;

const EMAIL = /^[a-z0-9._%+-]+@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/;

export type ContactBlockReason = "role-or-bulk-address" | "own-domain" | "lookalike-domain";

/** What list_contacts and add_contact return. No OpenPGP key. */
export interface ContactView {
  email: string;
  name?: string;
  /** `assistant` was added by a bot and is unverified. `existing` is one Jon already had. */
  source: "assistant" | "existing";
  verified: boolean;
  addedBy?: string;
  addedAt?: string;
  note?: string;
  /** Present only for assistant-added contacts, for a contacts list to badge. */
  badge?: "added by assistant";
}

export interface AddContactResult {
  result: "added" | "duplicate";
  contact: ContactView;
}

function limitEnv(env: NodeJS.ProcessEnv, key: string, fallback: number, max: number): number {
  const raw = env[key];
  if (!raw) return fallback;
  const value = Number(raw);
  if (!Number.isInteger(value) || value < 1 || value > max) throw new Error(`${key} must be a whole number from 1 to ${max}`);
  return value;
}

export function assistantContactLimitsFromEnv(env: NodeJS.ProcessEnv = process.env): AssistantContactLimits {
  const limits = {
    perHour: limitEnv(env, "LOJO_ASSISTANT_CONTACT_PER_HOUR", DEFAULT_ASSISTANT_CONTACT_LIMITS.perHour, MAX_ASSISTANT_CONTACT_LIMITS.perHour),
    perDay: limitEnv(env, "LOJO_ASSISTANT_CONTACT_PER_DAY", DEFAULT_ASSISTANT_CONTACT_LIMITS.perDay, MAX_ASSISTANT_CONTACT_LIMITS.perDay),
  };
  if (limits.perHour > limits.perDay) throw new Error("LOJO_ASSISTANT_CONTACT_PER_HOUR cannot be more than LOJO_ASSISTANT_CONTACT_PER_DAY");
  return limits;
}

/** Collapse confusables so `cyberphys1cal` and `cyberphysical` compare as the same label. */
function foldLabel(label: string): string {
  return label
    .toLowerCase()
    .replace(/[^a-z0-9]/g, "")
    .replace(/0/g, "o")
    .replace(/1/g, "l")
    .replace(/3/g, "e")
    .replace(/5/g, "s")
    .replace(/i/g, "l");
}

function levenshtein(a: string, b: string): number {
  if (a === b) return 0;
  if (a.length === 0) return b.length;
  if (b.length === 0) return a.length;
  let prev = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i += 1) {
    const next = [i];
    for (let j = 1; j <= b.length; j += 1) {
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      next[j] = Math.min((prev[j] ?? 0) + 1, (next[j - 1] ?? 0) + 1, (prev[j - 1] ?? 0) + cost);
    }
    prev = next;
  }
  return prev[b.length] ?? 0;
}

/**
 * Own domain, or a lookalike of its first label: same label on another TLD
 * (`cyberphysical.com`), one edit (`cyberphysica1.us`, `cycberphysical.us`),
 * or a label of 8+ characters that contains the other (`cyberphysical-mail.com`).
 * Shorter accidental overlaps (`cyber.us`) are left alone.
 */
export function contactBlockReason(email: string, ownDomains: readonly string[]): ContactBlockReason | null {
  const at = email.lastIndexOf("@");
  const local = email.slice(0, at);
  const domain = email.slice(at + 1);
  if (BLOCKED_LOCAL.test(local)) return "role-or-bulk-address";
  const theirs = foldLabel(domain.split(".")[0] ?? "");
  for (const own of ownDomains) {
    if (domain === own) return "own-domain";
    const mine = foldLabel(own.split(".")[0] ?? "");
    if (!theirs || !mine) continue;
    if (theirs === mine || levenshtein(theirs, mine) <= 1) return "lookalike-domain";
    const shorter = Math.min(theirs.length, mine.length);
    if (shorter >= 8 && (theirs.includes(mine) || mine.includes(theirs))) return "lookalike-domain";
  }
  return null;
}

export function ownDomainsOf(config: Pick<LojoConfig, "domain" | "mailbox" | "sendFrom">): string[] {
  const domains = new Set<string>([config.domain.toLowerCase()]);
  for (const address of [config.mailbox, ...config.sendFrom]) {
    const domain = address.toLowerCase().split("@")[1];
    if (domain) domains.add(domain);
  }
  return [...domains];
}

export function presentContact(contact: Contact): ContactView {
  if (contact.source === "assistant") {
    return {
      email: contact.email,
      ...(contact.name ? { name: contact.name } : {}),
      source: "assistant",
      verified: false,
      ...(contact.addedBy ? { addedBy: contact.addedBy } : {}),
      ...(contact.addedAt ? { addedAt: contact.addedAt } : {}),
      ...(contact.note ? { note: contact.note } : {}),
      badge: "added by assistant",
    };
  }
  return {
    email: contact.email,
    ...(contact.name ? { name: contact.name } : {}),
    source: "existing",
    verified: true,
  };
}

export function isAssistantContact(contact: Contact | null | undefined): boolean {
  return contact?.source === "assistant";
}

/** Addresses among `emails` that an assistant added. Order follows `emails`. */
export async function assistantAddedRecipients(store: MailStore, emails: readonly string[]): Promise<string[]> {
  const out: string[] = [];
  for (const email of emails) {
    const contact = await store.getContact(email);
    if (isAssistantContact(contact) && contact) out.push(contact.email);
  }
  return out;
}

export function normalizeContactEmail(value: unknown): string {
  if (typeof value !== "string") throw new MailError("email is required", "invalid");
  const email = value.trim().toLowerCase();
  if (email.length > 254 || !EMAIL.test(email)) throw new MailError("email is not a valid address", "invalid");
  return email;
}

function optionalText(value: unknown, field: string, max: number): string | undefined {
  if (value === undefined || value === null || value === "") return undefined;
  if (typeof value !== "string") throw new MailError(`${field} must be text`, "invalid");
  const clean = cleanHeaderValue(value);
  if (!clean) return undefined;
  if (clean.length > max) throw new MailError(`${field} is over ${max} characters`, "invalid");
  return clean;
}

function auditDetail(email: string, extra?: string): string {
  const line = extra ? `email:${email} ${extra}` : `email:${email}`;
  return line.slice(0, 300);
}

export interface AssistantContactDeps {
  store: MailStore;
  config: Pick<LojoConfig, "domain" | "mailbox" | "sendFrom">;
  actor: string;
  now: Date;
  limits: AssistantContactLimits;
  audit: (action: string, outcome: string, detail: string) => Promise<void>;
}

function requireBot(actor: string): void {
  if (!actor.startsWith("bot:")) throw new MailError("Only an assistant can add or remove a contact this way", "forbidden");
}

/**
 * Add a contact for drafting. Does not send. A duplicate, including one Jon
 * already had, is returned unchanged. Refused attempts still count toward the
 * rate limit. The note is stored on the contact and is not written to the audit log.
 */
export async function addAssistantContact(deps: AssistantContactDeps, input: { email: unknown; name?: unknown; note?: unknown }): Promise<AddContactResult> {
  requireBot(deps.actor);
  let email: string;
  try {
    email = normalizeContactEmail(input.email);
  } catch (error) {
    const shown = typeof input.email === "string" ? cleanHeaderValue(input.email).toLowerCase().slice(0, 80) : "";
    await deps.audit("contact.add", "invalid", auditDetail(shown || "(unreadable)"));
    throw error;
  }
  const name = optionalText(input.name, "name", NAME_MAX);
  const note = optionalText(input.note, "note", NOTE_MAX);

  const hour = Math.floor(deps.now.getTime() / 3_600_000);
  const day = utcDay(deps.now);
  const perHour = await deps.store.bumpCounter(`contactadd:${deps.actor}:h${hour}`, new Date((hour + 2) * 3_600_000));
  const perDay = await deps.store.bumpCounter(`contactadd:${deps.actor}:${day}`, new Date(Date.parse(`${day}T00:00:00Z`) + 2 * 86_400_000));
  if (perHour > deps.limits.perHour || perDay > deps.limits.perDay) {
    const which = perHour > deps.limits.perHour ? `${deps.limits.perHour} an hour` : `${deps.limits.perDay} a day`;
    await deps.audit("contact.add", "rate_limited", auditDetail(email, `limit:${which}`));
    throw new MailError(`At most ${deps.limits.perHour} contacts an hour and ${deps.limits.perDay} a day`, "rate_limited");
  }

  const block = contactBlockReason(email, ownDomainsOf(deps.config));
  if (block) {
    await deps.audit("contact.add", "blocked", auditDetail(email, `reason:${block}`));
    throw new MailError(blockMessage(block, email), "forbidden");
  }

  const existing = await deps.store.getContact(email);
  if (existing) {
    await deps.audit("contact.add", "duplicate", auditDetail(email, `source:${existing.source === "assistant" ? "assistant" : "existing"}`));
    return { result: "duplicate", contact: presentContact(existing) };
  }

  const contact: Contact = {
    email,
    ...(name ? { name } : {}),
    ...(note ? { note } : {}),
    source: "assistant",
    verified: false,
    addedBy: deps.actor,
    addedAt: deps.now.toISOString(),
  };
  const wrote = await deps.store.putContact(contact, { ifAbsent: true });
  if (!wrote) {
    const winner = await deps.store.getContact(email);
    await deps.audit("contact.add", "duplicate", auditDetail(email, "source:race"));
    if (!winner) throw new MailError("Could not store that contact", "conflict");
    return { result: "duplicate", contact: presentContact(winner) };
  }
  await deps.audit("contact.add", "added", auditDetail(email));
  return { result: "added", contact: presentContact(contact) };
}

function blockMessage(reason: ContactBlockReason, email: string): string {
  switch (reason) {
    case "role-or-bulk-address":
      return `${email} looks like a role, no-reply, or bulk address. Assistants cannot add those.`;
    case "own-domain":
      return `${email} is on Jon's own domain. Assistants cannot add those.`;
    case "lookalike-domain":
      return `${email} looks like Jon's own domain. Assistants cannot add those.`;
    default: {
      const unexpected: never = reason;
      throw new Error(`Unknown contact block ${String(unexpected)}`);
    }
  }
}

/** Remove a contact an assistant added. Jon's contacts are refused and left in place. */
export async function removeAssistantContact(deps: AssistantContactDeps, emailInput: unknown): Promise<{ result: "removed"; email: string }> {
  requireBot(deps.actor);
  const email = normalizeContactEmail(emailInput);
  const existing = await deps.store.getContact(email);
  if (!existing) {
    await deps.audit("contact.remove", "missing", auditDetail(email));
    throw new MailError(`No contact ${email}`, "not_found");
  }
  if (existing.source !== "assistant") {
    await deps.audit("contact.remove", "refused", auditDetail(email, "reason:not-assistant"));
    throw new MailError(`${email} was not added by an assistant. Assistants cannot remove Jon's contacts.`, "forbidden");
  }
  const removed = await deps.store.deleteAssistantContact(email);
  if (!removed) {
    await deps.audit("contact.remove", "refused", auditDetail(email, "reason:changed"));
    throw new MailError(`${email} changed before it could be removed`, "conflict");
  }
  await deps.audit("contact.remove", "removed", auditDetail(email, `by:${existing.addedBy ?? deps.actor}`));
  return { result: "removed", email };
}
