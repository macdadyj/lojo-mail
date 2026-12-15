import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { isBulk } from "./bulk.ts";
import { htmlToText } from "./html.ts";
import { parseMime } from "./parse.ts";
import { heuristicPhishing } from "./phishing.ts";
import { assignThreadIds } from "./thread.ts";

function fixture(name: string): Buffer {
  return readFileSync(new URL(`../../../../fixtures/emails/${name}`, import.meta.url));
}

test("keeps an inline image content id for cid: sources", async () => {
  const png = Buffer.from(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
    "base64",
  );
  const raw = [
    "From: Market <market@harbor.example>",
    "To: reader@example.com",
    "Subject: Harbor",
    "MIME-Version: 1.0",
    'Content-Type: multipart/related; boundary="bound"',
    "",
    "--bound",
    "Content-Type: text/html; charset=utf-8",
    "",
    '<p>Harbor</p><img src="cid:badge@fixture.example" alt="Market badge">',
    "--bound",
    "Content-Type: image/png",
    "Content-Transfer-Encoding: base64",
    'Content-Disposition: inline; filename="badge.png"',
    "Content-ID: <badge@fixture.example>",
    "",
    png.toString("base64"),
    "--bound--",
    "",
  ].join("\r\n");
  const message = await parseMime(raw);
  assert.equal(message.attachments.length, 1);
  assert.equal(message.attachments[0]?.contentId, "badge@fixture.example");
  assert.equal(message.attachments[0]?.contentType, "image/png");
  assert.match(message.html, /data:image\/png;base64,/);
});

test("parses a personal message, html, attachments, and armored pgp", async () => {
  const personal = await parseMime(fixture("personal.eml"));
  assert.equal(personal.rfcMessageId, "lease-1@example.com");
  assert.equal(personal.from.email, "mina@example.com");
  assert.match(personal.text, /CODEWORD-ZEBRA/);
  assert.equal(personal.pgpEncrypted, false);

  const html = await parseMime(fixture("html-only.eml"));
  assert.match(html.text, /4412/);
  assert.equal(html.text.includes("<b>"), false);

  const attachment = await parseMime(fixture("attachment.eml"));
  assert.equal(attachment.attachments.length, 1);
  assert.equal(attachment.attachments[0]?.filename, "note.txt");
  assert.equal(Buffer.from(attachment.attachments[0]?.bytes ?? []).toString("utf8").trim(), "hello attachment");

  const pgp = await parseMime(fixture("pgp.eml"));
  assert.equal(pgp.pgpEncrypted, true);
});

test("htmlToText drops tags and scripts", () => {
  const text = htmlToText("<style>p{}</style><script>alert(1)</script><p>Hello&nbsp;there</p>");
  assert.equal(text.includes("alert"), false);
  assert.match(text, /Hello there/);
});

test("htmlToText drops hidden elements before the mail handler stores parsed text", () => {
  assert.equal(htmlToText("<div style='display:none'>X</div>Y"), "Y");
  assert.equal(htmlToText("<div style='visibility:hidden'>X</div>Y"), "Y");
  assert.equal(htmlToText("<div style='visibility: hidden'>X</div>Y"), "Y");
  assert.equal(htmlToText("<span style='font-size:0'>X</span>Y"), "Y");
  assert.equal(htmlToText("<span style='font-size: 0px'>X</span>Y"), "Y");
  assert.equal(htmlToText("<div style='opacity:0'>X</div>Y"), "Y");
  assert.equal(htmlToText("<div style='max-height:0;overflow:hidden'>X</div>Y"), "Y");
  assert.equal(htmlToText("<div style='overflow: hidden; max-height: 0px'>X</div>Y"), "Y");
  assert.equal(htmlToText("<div hidden>X</div>Y"), "Y");
  assert.equal(htmlToText("<div aria-hidden='true'>X</div>Y"), "Y");
  assert.equal(htmlToText("<div class='preheader'>X</div>Y"), "Y");
  assert.equal(htmlToText("<div class='foo preview-text bar'>X</div>Y"), "Y");
  assert.equal(htmlToText("<div style='display:none'><span>X</span><div>Z</div></div>Y"), "Y");
  assert.equal(htmlToText("<DIV STYLE='DISPLAY:NONE'>X</DIV>Y"), "Y");
  assert.equal(htmlToText("<div style='display&#58;none'>X</div>Y"), "Y");
  assert.equal(htmlToText('<div bgcolor="white"><span style="color:#fff">X</span>Y</div>'), "Y");
  assert.equal(htmlToText('<p style="color:#ffffff;background-color:#ffffff">X</p>Y'), "Y");
  assert.equal(htmlToText('<p style="color:black;background:white">Hello</p>'), "Hello");
  assert.equal(htmlToText("<div style='font-size:16px'>Hello</div>"), "Hello");
  assert.equal(htmlToText("<div style='max-height:0'>Hello</div>"), "Hello");
  assert.equal(htmlToText("<p>See you Tuesday.</p>"), "See you Tuesday.");
  assert.equal(htmlToText("<div aria-hidden='false'>Keep</div>"), "Keep");
  assert.equal(htmlToText("<p>Hello <b>there</b></p>"), "Hello there");
});

test("html-only mail without hidden elements keeps mailparser's readable text", async () => {
  const parsed = await parseMime(fixture("html-only.eml"));
  assert.equal(parsed.text, "The gate code is 4412.\n\nIt changes Monday.");
});

test("html-only mail does not keep a hidden preheader in parsed text", async () => {
  const raw = [
    "From: Ada <ada@example.com>",
    "To: lojo@cyberphysical.us",
    "Subject: Hello",
    "Date: Tue, 01 Dec 2026 12:00:00 +0000",
    "Message-ID: <hidden-preheader@example.com>",
    "MIME-Version: 1.0",
    "Content-Type: text/html; charset=utf-8",
    "",
    "<html><body><div style='display:none'>SECRET</div><p>Visible line</p></body></html>",
    "",
  ].join("\r\n");
  const parsed = await parseMime(raw);
  assert.equal(parsed.text.includes("SECRET"), false);
  assert.match(parsed.text, /Visible line/);
});

test("bulk mail is detected from list headers", async () => {
  const newsletter = await parseMime(fixture("newsletter.eml"));
  assert.equal(isBulk(newsletter), true);
  const personal = await parseMime(fixture("personal.eml"));
  assert.equal(isBulk(personal), false);
});

test("phishing heuristics flag mismatched reply-to and urgent language", async () => {
  const phish = await parseMime(fixture("phish.eml"));
  const signal = heuristicPhishing(phish);
  assert.ok(signal.score >= 50);
  assert.ok(signal.reasons.some((reason) => /Reply-To/.test(reason)));
  assert.ok(signal.reasons.some((reason) => /Urgent/.test(reason)));
});

test("thread assignment joins a reply to its parent", async () => {
  const personal = await parseMime(fixture("personal.eml"));
  const reply = await parseMime(fixture("reply.eml"));
  const ids = assignThreadIds([
    { rfcMessageId: personal.rfcMessageId, references: personal.references, inReplyTo: personal.inReplyTo },
    { rfcMessageId: reply.rfcMessageId, references: reply.references, inReplyTo: reply.inReplyTo },
  ]);
  assert.equal(ids.get(personal.rfcMessageId), ids.get(reply.rfcMessageId));
});

test("List-Id and List-Unsubscribe are read even though mailparser folds them into one `list` value", async () => {
  const parsed = await parseMime(fixture("newsletter.eml"));
  assert.equal(parsed.listId, "<notes.northwind.example>");
  assert.equal(parsed.listUnsubscribe, "<https://northwind.example/unsub>");
  const withoutPrecedence = await parseMime(fixture("newsletter.eml").toString().replace("Precedence: bulk\n", ""));
  assert.equal(isBulk(withoutPrecedence), true);
});
