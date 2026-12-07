const NAMED_COLORS: Readonly<Record<string, string>> = {
  black: "000000",
  silver: "c0c0c0",
  gray: "808080",
  grey: "808080",
  white: "ffffff",
  maroon: "800000",
  red: "ff0000",
  purple: "800080",
  fuchsia: "ff00ff",
  magenta: "ff00ff",
  green: "008000",
  lime: "00ff00",
  olive: "808000",
  yellow: "ffff00",
  navy: "000080",
  blue: "0000ff",
  teal: "008080",
  aqua: "00ffff",
  cyan: "00ffff",
  orange: "ffa500",
};

const VOID_TAGS = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]);
const ZERO_LENGTH = /^[+-]?(?:0+(?:\.0+)?|\.0+)(?:vmax|vmin|rem|em|ex|ch|vh|vw|px|pt|pc|in|cm|mm|%)?$/;

interface Frame {
  name: string;
  hidden: boolean;
  color?: string;
  background?: string;
}

interface Tag {
  name: string;
  closing: boolean;
  selfClosing: boolean;
  passthrough: boolean;
  attrs: Map<string, string>;
  raw: string;
  end: number;
}

/** Removes hidden elements and same-color text so a preheader cannot reach a model. Visible markup stays. */
export function stripHiddenHtml(html: string): string {
  const out: string[] = [];
  const stack: Frame[] = [{ name: "", hidden: false }];
  let i = 0;
  while (i < html.length) {
    const lt = html.indexOf("<", i);
    if (lt < 0) {
      appendText(out, stack, html.slice(i));
      break;
    }
    if (lt > i) appendText(out, stack, html.slice(i, lt));
    const tag = readTag(html, lt);
    if (!tag) {
      appendText(out, stack, "<");
      i = lt + 1;
      continue;
    }
    i = tag.end;
    if (tag.passthrough) {
      if (!top(stack).hidden) out.push(tag.raw);
      continue;
    }
    if (tag.closing) {
      const idx = lastFrame(stack, tag.name);
      if (idx > 0) {
        const closing = stack[idx];
        stack.length = idx;
        if (closing && !closing.hidden) out.push(tag.raw);
      } else if (!top(stack).hidden) {
        out.push(tag.raw);
      }
      continue;
    }
    const parent = top(stack);
    const decls = styleDecls(tag.attrs.get("style") ?? "");
    const hidden = parent.hidden || elementHidden(tag.attrs, decls);
    if (!hidden) out.push(tag.raw);
    if (!tag.selfClosing && !VOID_TAGS.has(tag.name)) {
      stack.push({
        name: tag.name,
        hidden,
        color: colorOf(tag.attrs, decls) ?? parent.color,
        background: backgroundOf(tag.attrs, decls) ?? parent.background,
      });
    }
  }
  return out.join("");
}

export function htmlToText(html: string): string {
  const withoutEmbedded = html.replace(/<style[\s\S]*?<\/style>/gi, " ").replace(/<script[\s\S]*?<\/script>/gi, " ");
  return stripHiddenHtml(withoutEmbedded)
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/<\/p>/gi, "\n")
    .replace(/<\/div>/gi, "\n")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/&quot;/gi, '"')
    .replace(/[ \t]+\n/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .replace(/[ \t]{2,}/g, " ")
    .trim();
}

export function snippetFrom(text: string, max = 160): string {
  const flat = text.replace(/\s+/g, " ").trim();
  if (flat.length <= max) return flat;
  return `${flat.slice(0, max - 1).trimEnd()}…`;
}

function appendText(out: string[], stack: Frame[], text: string): void {
  if (!text) return;
  const frame = top(stack);
  if (frame.hidden) return;
  if (frame.color && frame.background && frame.color === frame.background) return;
  out.push(text);
}

function top(stack: Frame[]): Frame {
  return stack[stack.length - 1] ?? { name: "", hidden: false };
}

function lastFrame(stack: Frame[], name: string): number {
  for (let i = stack.length - 1; i >= 1; i -= 1) {
    if (stack[i]?.name === name) return i;
  }
  return -1;
}

function elementHidden(attrs: Map<string, string>, decls: Map<string, string>): boolean {
  if (attrs.has("hidden")) return true;
  if (isAriaHidden(attrs.get("aria-hidden"))) return true;
  const cls = attrs.get("class");
  if (cls && isPreheaderClass(cls)) return true;
  return styleHides(decls);
}

function isAriaHidden(value: string | undefined): boolean {
  if (value === undefined) return false;
  const normalized = value.trim().toLowerCase();
  return normalized === "" || normalized === "true" || normalized === "hidden";
}

function isPreheaderClass(value: string): boolean {
  for (const token of value.split(/\s+/)) {
    const name = token.toLowerCase();
    if (!name) continue;
    if (name.includes("preheader") || name.includes("preview-text") || name.includes("preview_text") || name === "previewtext" || name === "email-preview") {
      return true;
    }
  }
  return false;
}

function styleHides(decls: Map<string, string>): boolean {
  if (decls.get("display") === "none") return true;
  if (decls.get("visibility") === "hidden") return true;
  const opacity = decls.get("opacity");
  if (opacity !== undefined && isZero(opacity)) return true;
  const fontSize = decls.get("font-size");
  if (fontSize !== undefined && isZero(fontSize)) return true;
  const maxHeight = decls.get("max-height");
  return maxHeight !== undefined && isZero(maxHeight) && decls.get("overflow") === "hidden";
}

function isZero(value: string): boolean {
  return ZERO_LENGTH.test(value);
}

function styleDecls(style: string): Map<string, string> {
  const map = new Map<string, string>();
  for (const part of style.split(";")) {
    const colon = part.indexOf(":");
    if (colon <= 0) continue;
    const key = part.slice(0, colon).trim().toLowerCase();
    if (!key) continue;
    map.set(key, cssValue(part.slice(colon + 1)));
  }
  return map;
}

function cssValue(raw: string): string {
  return raw.replace(/!important\s*$/i, "").trim().toLowerCase();
}

function colorOf(attrs: Map<string, string>, decls: Map<string, string>): string | undefined {
  const styled = decls.get("color");
  if (styled) {
    const color = parseColor(styled);
    if (color) return color;
  }
  const attr = attrs.get("color");
  return attr ? parseColor(attr) : undefined;
}

function backgroundOf(attrs: Map<string, string>, decls: Map<string, string>): string | undefined {
  for (const key of ["background-color", "background"]) {
    const raw = decls.get(key);
    if (!raw) continue;
    const color = parseColor(raw);
    if (color) return color;
  }
  const bgcolor = attrs.get("bgcolor");
  return bgcolor ? parseColor(bgcolor) : undefined;
}

function parseColor(raw: string): string | undefined {
  const value = cssValue(raw);
  if (!value || value === "transparent") return undefined;
  const named = NAMED_COLORS[value];
  if (named) return named;
  const hex = /^#([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})$/.exec(value);
  if (hex) {
    const h = hex[1] ?? "";
    if (h.length === 3 || h.length === 4) {
      if (h.length === 4 && h[3] !== "f") return undefined;
      return `${h[0] ?? ""}${h[0] ?? ""}${h[1] ?? ""}${h[1] ?? ""}${h[2] ?? ""}${h[2] ?? ""}`;
    }
    if (h.length === 8 && !h.endsWith("ff")) return undefined;
    return h.slice(0, 6);
  }
  const rgb = /^rgba?\(\s*([0-9.]+%?)\s*,\s*([0-9.]+%?)\s*,\s*([0-9.]+%?)\s*(?:,\s*([0-9.]+%?)\s*)?\)$/.exec(value);
  if (!rgb) return undefined;
  const alpha = rgb[4];
  if (alpha !== undefined && !isOpaque(alpha)) return undefined;
  const channels = [channel(rgb[1]), channel(rgb[2]), channel(rgb[3])];
  if (channels.some((part) => part === undefined)) return undefined;
  return channels.map((part) => (part ?? 0).toString(16).padStart(2, "0")).join("");
}

function channel(raw: string | undefined): number | undefined {
  if (!raw) return undefined;
  if (raw.endsWith("%")) {
    const n = Number(raw.slice(0, -1));
    if (!Number.isFinite(n)) return undefined;
    return clamp(Math.round((n / 100) * 255));
  }
  const n = Number(raw);
  if (!Number.isFinite(n)) return undefined;
  return clamp(Math.round(n));
}

function clamp(n: number): number {
  if (n < 0) return 0;
  if (n > 255) return 255;
  return n;
}

function isOpaque(alpha: string): boolean {
  if (alpha.endsWith("%")) {
    const n = Number(alpha.slice(0, -1));
    return Number.isFinite(n) && n >= 100;
  }
  const n = Number(alpha);
  return Number.isFinite(n) && n >= 1;
}

function readTag(html: string, start: number): Tag | null {
  if (html[start] !== "<") return null;
  if (html.startsWith("<!--", start)) {
    const close = html.indexOf("-->", start + 4);
    const end = close < 0 ? html.length : close + 3;
    return passThrough(html.slice(start, end), end);
  }
  const mark = html[start + 1];
  if (mark === "!" || mark === "?") {
    const close = html.indexOf(">", start + 2);
    if (close < 0) return null;
    return passThrough(html.slice(start, close + 1), close + 1);
  }
  let j = start + 1;
  let closing = false;
  if (html[j] === "/") {
    closing = true;
    j += 1;
  }
  const nameStart = j;
  while (j < html.length && isTagNameChar(html[j] ?? "")) j += 1;
  if (j === nameStart) return null;
  const name = html.slice(nameStart, j).toLowerCase();
  const boundary = html[j];
  if (boundary !== ">" && boundary !== "/" && !isSpace(boundary)) return null;

  const attrs = new Map<string, string>();
  let selfClosing = false;
  while (j < html.length) {
    while (j < html.length && isSpace(html[j])) j += 1;
    if (j >= html.length) return null;
    const c = html[j];
    if (c === ">") {
      j += 1;
      break;
    }
    if (c === "/") {
      if (html[j + 1] === ">") {
        selfClosing = true;
        j += 2;
        break;
      }
      return null;
    }
    const attrStart = j;
    while (j < html.length && isAttrNameChar(html[j] ?? "")) j += 1;
    if (j === attrStart) return null;
    const attrName = html.slice(attrStart, j).toLowerCase();
    while (j < html.length && isSpace(html[j])) j += 1;
    let value = "";
    if (html[j] === "=") {
      j += 1;
      while (j < html.length && isSpace(html[j])) j += 1;
      const quote = html[j];
      if (quote === '"' || quote === "'") {
        j += 1;
        const valueStart = j;
        while (j < html.length && html[j] !== quote) j += 1;
        value = html.slice(valueStart, j);
        if (html[j] === quote) j += 1;
      } else {
        const valueStart = j;
        while (j < html.length && !isSpace(html[j]) && html[j] !== ">") j += 1;
        value = html.slice(valueStart, j);
      }
    }
    if (!attrs.has(attrName)) attrs.set(attrName, decodeAttr(value));
  }
  if (j <= start) return null;
  return { name, closing, selfClosing, passthrough: false, attrs, raw: html.slice(start, j), end: j };
}

function passThrough(raw: string, end: number): Tag {
  return { name: "", closing: false, selfClosing: false, passthrough: true, attrs: new Map(), raw, end };
}

function decodeAttr(value: string): string {
  return value.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z][a-zA-Z0-9]*);/g, (entity, body: string) => {
    const lower = body.toLowerCase();
    if (lower === "amp") return "&";
    if (lower === "lt") return "<";
    if (lower === "gt") return ">";
    if (lower === "quot") return '"';
    if (lower === "apos") return "'";
    const hex = lower.startsWith("#x");
    if (!lower.startsWith("#")) return entity;
    const code = Number.parseInt(lower.slice(hex ? 2 : 1), hex ? 16 : 10);
    if (!Number.isInteger(code) || code <= 0 || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff)) return entity;
    return String.fromCodePoint(code);
  });
}

function isSpace(ch: string | undefined): boolean {
  return ch === " " || ch === "\n" || ch === "\r" || ch === "\t" || ch === "\f";
}

function isTagNameChar(ch: string): boolean {
  return (ch >= "A" && ch <= "Z") || (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9");
}

function isAttrNameChar(ch: string): boolean {
  return isTagNameChar(ch) || ch === "-" || ch === ":" || ch === "_";
}
