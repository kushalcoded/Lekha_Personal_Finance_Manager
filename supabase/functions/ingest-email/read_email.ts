// Reading a "you spent money" email from any bank, anywhere.
//
// No bank or country is named here. The rules settle the plain English wording
// most alerts use, in any currency and either way of writing numbers. Anything
// else that mentions money — another language, an unusual phrase — comes back as
// "unsure", and the caller has a model read it. So a bank nobody has seen before
// works on its first email; the rules only make the common case free and instant.
//
// Pure: text in, verdict out. Tested by read_email_test.ts.

export interface Sent {
  at: Date;
  /** Minutes east of UTC the sender's clock showed; null when it said only UTC,
   * which says nothing about where the bank is. */
  offset: number | null;
  /** The sender's domain. Its country settles what "$" or "Rs" means. */
  domain: string;
}

export type Reading =
  | {
    kind: "payment";
    amount: number;
    /** ISO 4217, e.g. "INR". */
    currency: string;
    merchant: string | null;
    /** The bank's own transaction number, when it prints one. */
    reference: string | null;
    occurredAt: Date;
    channel: string | null;
  }
  | { kind: "not-a-payment" }
  | { kind: "unsure" };

// ------------------------------------------------------------------- money

/** Every currency code there is, from the runtime's own list. */
const CODES = new Set(Intl.supportedValuesOf("currency"));

/** Symbols that mean one currency wherever they appear. */
const SYMBOLS: Record<string, string> = {
  "₹": "INR",
  "€": "EUR",
  "£": "GBP",
  "₩": "KRW",
  "₽": "RUB",
  "₺": "TRY",
  "₫": "VND",
  "₱": "PHP",
  "฿": "THB",
  "₦": "NGN",
  "₪": "ILS",
  "₴": "UAH",
  "₸": "KZT",
  "₵": "GHS",
  "৳": "BDT",
  "₡": "CRC",
  "₲": "PYG",
  "₼": "AZN",
  "₾": "GEL",
  "US$": "USD",
  "U$S": "USD",
  "R$": "BRL",
  "A$": "AUD",
  "AU$": "AUD",
  "C$": "CAD",
  "CA$": "CAD",
  "S$": "SGD",
  "HK$": "HKD",
  "NZ$": "NZD",
  "NT$": "TWD",
  "MX$": "MXN",
  "RMB": "CNY",
  "S/": "PEN",
  "zł": "PLN",
  "Kč": "CZK",
  "Ft": "HUF",
  "lei": "RON",
  "Rp": "IDR",
  "RM": "MYR",
  "KSh": "KES",
  "Ksh": "KES",
  "KShs": "KES",
  "Dhs": "AED",
  "Dh": "AED",
  "د.إ": "AED",
  "Inr": "INR",
};

/** Symbols several countries share: what they mean by the sender's country, and
 * what they most likely mean otherwise. */
const SHARED: Record<string, [string, Record<string, string>]> = {
  "$": ["USD", {
    au: "AUD",
    ca: "CAD",
    sg: "SGD",
    nz: "NZD",
    hk: "HKD",
    mx: "MXN",
    cl: "CLP",
    co: "COP",
    ar: "ARS",
    tw: "TWD",
  }],
  "¥": ["JPY", { cn: "CNY" }],
  "￥": ["JPY", { cn: "CNY" }],
  "kr": ["SEK", { no: "NOK", dk: "DKK", is: "ISK" }],
  "Rs": ["INR", { pk: "PKR", lk: "LKR", np: "NPR", mu: "MUR" }],
};
for (const same of ["RS", "rs"]) SHARED[same] = SHARED["Rs"];

const NUMBER = [
  // 1,00,000.00
  "\\d{1,3}(?:,\\d{2})+,\\d{3}(?!\\d)(?:\\.\\d{1,2}(?!\\d))?",
  // 1,234.56 · 1.234,56 · 1 234,56 · 1'234.56
  "\\d{1,3}(?:[.,'’ \\u00a0\\u202f]\\d{3}(?!\\d))+(?:[.,]\\d{1,2}(?!\\d))?",
  "\\d+(?:[.,]\\d{1,3}(?!\\d))?",
].join("|");

const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\\/]/g, "\\$&");

function moneyPatterns(domain: string): [RegExp, RegExp] {
  const marks = [...Object.keys(SYMBOLS), ...Object.keys(SHARED)];
  // "R250" is rand in South Africa and nothing anywhere else.
  if (domain.endsWith(".za")) marks.push("R");
  const mark = `(?<![A-Za-z])(${
    marks.sort((a, b) => b.length - a.length).map(escape).join("|")
  }|[A-Z]{3})`;
  return [
    new RegExp(`${mark}[.:]?[ \\u00a0\\u202f]{0,2}(${NUMBER})`, "gu"),
    new RegExp(
      `(?<![\\d.,])(${NUMBER})[ \\u00a0\\u202f]?${mark}(?![A-Za-z])`,
      "gu",
    ),
  ];
}

function currencyOf(mark: string, domain: string): string | null {
  if (SYMBOLS[mark]) return SYMBOLS[mark];
  if (SHARED[mark]) {
    const [usual, byCountry] = SHARED[mark];
    return byCountry[domain.split(".").pop() ?? ""] ?? usual;
  }
  if (mark === "R") return "ZAR";
  return CODES.has(mark) ? mark : null;
}

/** Which separator is the decimal point depends on where you are. When both are
 * there the last one is; alone, three digits after it means thousands — except
 * for the few currencies that really do have three decimals. */
export function parseNumber(written: string, currency: string): number {
  let s = written.replace(/['’\s  ]/g, "");
  const dot = s.lastIndexOf("."), comma = s.lastIndexOf(",");
  if (dot >= 0 && comma >= 0) {
    const thousands = dot > comma ? "," : ".";
    s = s.replaceAll(thousands, "");
  } else if (dot >= 0 || comma >= 0) {
    const mark = dot >= 0 ? "." : ",";
    const parts = s.split(mark);
    const threeDecimals = /^(KWD|BHD|OMR|JOD|TND|IQD|LYD)$/.test(currency);
    if (
      parts.length > 2 ||
      (parts[1].length === 3 && !(threeDecimals && mark === "."))
    ) {
      s = parts.join("");
    }
  }
  return Number(s.replace(",", "."));
}

interface Money {
  amount: number;
  currency: string;
  start: number;
  end: number;
}

export function findMoney(text: string, domain: string): Money[] {
  const found: Money[] = [];
  const add = (mark: string, number: string, start: number, length: number) => {
    const currency = currencyOf(mark, domain);
    if (!currency) return;
    const end = start + length;
    if (found.some((f) => start < f.end && end > f.start)) return;
    const amount = parseNumber(number, currency);
    if (amount > 0) found.push({ amount, currency, start, end });
  };
  const [before, after] = moneyPatterns(domain);
  // "INR 500" is settled before "500 INR", or the 1203 in "account 1203 INR 500"
  // would be taken for the amount.
  for (const m of text.matchAll(before)) add(m[1], m[2], m.index, m[0].length);
  for (const m of text.matchAll(after)) add(m[2], m[1], m.index, m[0].length);
  return found.sort((a, b) => a.start - b.start);
}

// ----------------------------------------------------------------- wording

const SPENT =
  /\b(debited|spent|withdrawn|deducted|paid|sent|purchased?|transferred|charged)\b/gi;
const CAME_IN =
  /\b(credited|received|refund(?:ed)?|reversed|reversal|cashback|deposit(?:ed)?)\b/gi;
const NOT_THE_PAYMENT =
  /\b(bal(?:ance)?|limit|lmt|minimum|total (?:amount )?due|outstanding|reward|worth|up ?to|fee of|credit available|over|above|more than)\b[^.\n]{0,24}$/i;
const NOT_YET =
  /\b(will be|to be|shall be|would be|scheduled|upcoming|due (?:on|date))\b/i;
const DID_NOT_HAPPEN =
  /\b(declined|failed|unsuccessful|not (?:been )?processed|could not be|rejected|cancell?ed)\b/i;
const PASSWORD = /\b(one[- ]time (?:password|passcode|code)|otp)\b/i;

/** Readable text from an HTML email. These alerts often have no plain part. */
export function htmlToText(html: string): string {
  const entities: Record<string, string> = {
    amp: "&",
    lt: "<",
    gt: ">",
    quot: '"',
    apos: "'",
    nbsp: " ",
    rsquo: "'",
    lsquo: "'",
    ldquo: '"',
    rdquo: '"',
    ndash: "-",
    mdash: "-",
    copy: "(c)",
    euro: "€",
    pound: "£",
    yen: "¥",
    eacute: "é",
    egrave: "è",
    agrave: "à",
    aacute: "á",
    iacute: "í",
    oacute: "ó",
    uacute: "ú",
    ntilde: "ñ",
    ccedil: "ç",
    atilde: "ã",
    otilde: "õ",
    ouml: "ö",
    uuml: "ü",
    auml: "ä",
    szlig: "ß",
  };
  return html
    .replace(/<!--[\s\S]*?-->/g, " ")
    .replace(/<(style|script|head|title)\b[\s\S]*?<\/\1>/gi, " ")
    .replace(/\s+/g, " ")
    .replace(/<(?:br|\/p|\/div|\/td|\/tr|\/li|\/h\d)\b[^>]*>/gi, "\n")
    .replace(/<[^>]+>/g, " ")
    .replace(/&(#x?[0-9a-f]+|[a-z]+);/gi, (all, name: string) => {
      if (name[0] !== "#") {
        return entities[name] ?? entities[name.toLowerCase()] ?? all;
      }
      const code = /^#x/i.test(name)
        ? parseInt(name.slice(2), 16)
        : parseInt(name.slice(1), 10);
      return code > 0 && code < 0x110000 ? String.fromCodePoint(code) : " ";
    })
    .replace(/[ \t ]+/g, " ")
    .replace(/ ?\n ?/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

/** Characters between [at]..[end] and the closest match of [words]. */
function nearest(words: RegExp, around: string, at: number, end: number) {
  let best = Infinity;
  for (const m of around.matchAll(words)) {
    const gap = m.index >= end ? m.index - end : at - (m.index + m[0].length);
    best = Math.min(best, Math.abs(gap));
  }
  return best;
}

/** ٥٠ and ５０ are 50. */
function plainDigits(text: string): string {
  return text.replace(/[^\x00-\x7f]/gu, (c) => {
    if (!/\p{Nd}/u.test(c)) return c;
    // Every script's digits are ten in a row, starting at its zero.
    let zero = c.codePointAt(0)!;
    while (
      /\p{Nd}/u.test(String.fromCodePoint(zero - 1)) &&
      c.codePointAt(0)! - zero < 9
    ) {
      zero--;
    }
    return String(c.codePointAt(0)! - zero);
  });
}

export function readPayment(original: string, sent: Sent): Reading {
  const text = plainDigits(original);
  if (PASSWORD.test(text)) return { kind: "not-a-payment" };

  let sawAmount = false;
  for (const { amount, currency, start, end } of findMoney(text, sent.domain)) {
    // "Avl bal Rs.12,000" is an amount too, just never the one that was spent.
    if (NOT_THE_PAYMENT.test(text.slice(Math.max(0, start - 60), start))) {
      continue;
    }
    sawAmount = true;

    const from = Math.max(0, start - 80);
    const around = text.slice(from, end + 110);
    const spent = nearest(SPENT, around, start - from, end - from);
    const cameIn = nearest(CAME_IN, around, start - from, end - from);
    if (spent === Infinity && cameIn === Infinity) continue;
    if (cameIn < spent) return { kind: "not-a-payment" };
    if (DID_NOT_HAPPEN.test(around) || NOT_YET.test(around)) {
      return { kind: "not-a-payment" };
    }
    return {
      kind: "payment",
      amount,
      currency,
      merchant: findMerchant(text.slice(end, end + 220)),
      reference: findReference(text),
      occurredAt: whenItHappened(text.slice(from, end + 220), sent),
      channel: findChannel(text),
    };
  }
  // Money can be spelled in ways no list of symbols covers: 円, درهم, руб. In a
  // script the rules cannot read at all, any number is reason enough to ask.
  const unreadable = /[^\p{Script=Latin}\p{Script=Common}\p{Script=Inherited}]/u
    .test(text) && /\d/.test(text);
  return { kind: sawAmount || unreadable ? "unsure" : "not-a-payment" };
}

function findMerchant(after: string): string | null {
  const patterns = [
    // "towards VPA abc@ybl (Om Tea Stall) on 12-12-26"
    /\bVPA\s+\S+\s*\(([^)\n]{2,60})\)/i,
    // "to VPA abc@ybl OM TEA STALL on 12-12-26"
    /\bVPA\s+\S+@\S+\s+([A-Za-z][^\n]{1,50}?)\s+(?:on|dated)\b/i,
    // "at SWIGGY on 12 Dec", "to Ramesh Kumar via UPI", "with STARBUCKS."
    /\b(?:at|to|towards|with)\s+(?!your\b|a\/c|account|vpa\b|the\b|card\b)([\p{L}0-9][^\n,;()]{1,50}?)(?:\s+(?:on|dated|via|using|through|for|from|has|was|is|ending)\b|\.(?:\s|$)|[,\n]|$)/iu,
    // Nothing but the UPI id itself. A masked one tells nobody anything.
    /\bVPA\s+([^\s*(),;]+@[^\s(),;]+?)[.,]?(?:\s|$)/i,
  ];
  for (const pattern of patterns) {
    const name = after.match(pattern)?.[1]?.replace(/\s+/g, " ").trim();
    if (name && /\p{L}{2}/u.test(name)) return name.slice(0, 40).trim();
  }
  return null;
}

function findReference(text: string): string | null {
  return text.match(
    /\b(?:ref(?:erence)?|rrn|utr|txn|transaction)\b[^\d\n]{0,40}(\d{9,16})\b/i,
  )?.[1] ?? null;
}

function findChannel(text: string): string | null {
  if (
    /\b(e-?mandate|auto-?pay|standing (?:instruction|order)|direct debit)\b/i
      .test(text)
  ) {
    return "Autopay";
  }
  if (/\b(upi|vpa)\b/i.test(text)) return "UPI";
  if (/\b(atm|cash withdrawal)\b/i.test(text)) return "ATM";
  if (/\bimps\b/i.test(text)) return "IMPS";
  if (/\bneft\b/i.test(text)) return "NEFT";
  if (
    /\b(credit|debit|visa|mastercard|amex|rupay)\b.{0,12}\bcard\b|\bcard (?:ending|no|number)\b/i
      .test(text)
  ) {
    return "Card";
  }
  return null;
}

// -------------------------------------------------------------------- time

const MONTHS = "jan feb mar apr may jun jul aug sep oct nov dec".split(" ");
const DAY = 86_400_000;

/** The date the email states, with the clock time it was sent at when that is
 * the same day. Banks mostly print only a date, and the alert follows within
 * seconds, so the sending time beats a made-up midnight.
 *
 * 03/04 is April in India and March in America. Both are tried, and the one
 * that fits when the email was sent wins. */
export function whenItHappened(text: string, sent: Sent): Date {
  const dates: [number, number, number][] = [];
  const year = (y: string) => Number(y.length === 2 ? `20${y}` : y);
  const month = (m: string) => MONTHS.indexOf(m.slice(0, 3).toLowerCase()) + 1;
  for (const m of text.matchAll(/\b(\d{4})[-\/.](\d{1,2})[-\/.](\d{1,2})\b/g)) {
    dates.push([+m[1], +m[2], +m[3]]);
  }
  for (
    const m of text.matchAll(/\b(\d{1,2})[-\/.](\d{1,2})[-\/.](\d{4}|\d{2})\b/g)
  ) {
    dates.push([year(m[3]), +m[2], +m[1]], [year(m[3]), +m[1], +m[2]]);
  }
  for (
    const m of text.matchAll(
      /\b(\d{1,2})(?:st|nd|rd|th)?[-\/ ]([A-Za-z]{3,9})[-\/ ,.]+(\d{4}|\d{2})\b/g,
    )
  ) {
    dates.push([year(m[3]), month(m[2]), +m[1]]);
  }
  for (
    const m of text.matchAll(
      /\b([A-Za-z]{3,9})\.? (\d{1,2})(?:st|nd|rd|th)?,? (\d{4})\b/g,
    )
  ) {
    dates.push([+m[3], month(m[1]), +m[2]]);
  }

  // With no idea of the bank's time zone, "today" is wherever it is today.
  const slack = sent.offset === null ? 14 * 3_600_000 : 0;
  const local = sent.at.getTime() + (sent.offset ?? 0) * 60_000;
  let best: Date | null = null;
  for (const [y, m, d] of dates) {
    if (m < 1 || m > 12 || d < 1 || d > 31) continue;
    const starts = Date.UTC(y, m - 1, d);
    if (local >= starts - slack && local < starts + DAY + slack) return sent.at;
    // An older payment told late: midday, so no time zone can move it a day.
    const midday = new Date(starts + DAY / 2 - (sent.offset ?? 0) * 60_000);
    const late = sent.at.getTime() - midday.getTime();
    // Further out than this and it is some other date in the email.
    if (late < 0 || late > 45 * DAY) continue;
    if (!best || midday > best) best = midday;
  }
  return best ?? sent.at;
}

/** "Sat, 12 Dec 2026 14:15:32 +0530" → 330. */
export function offsetOf(dateHeader: string): number | null {
  const m = dateHeader.match(/([+-])(\d{2}):?(\d{2})\b(?!.*[+-]\d{4})/);
  if (!m) return null;
  const minutes = (Number(m[2]) * 60 + Number(m[3])) * (m[1] === "-" ? -1 : 1);
  return minutes === 0 ? null : minutes;
}

// -------------------------------------------------------------------- bank

/** "HDFC Bank" from "HDFC Bank InstaAlerts" <alerts@hdfcbank.bank.in>. */
export function bankName(fromName: string, fromAddress: string): string {
  const name = fromName
    .replace(
      /\b(insta ?alerts?|alerts?|notifications?|no-?reply|do not reply|customer (?:care|service)|e?-?statements?|transactions?|updates?)\b/gi,
      " ",
    )
    // The app's "Bank · UPI" label uses these as separators.
    .replace(/[:\-–—_"<>|·]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  if (/\p{L}{2}/u.test(name) && !name.includes("@")) {
    return name.slice(0, 30).trim();
  }
  // "alerts@info.monzo.com" → monzo, "x@hdfcbank.bank.in" → hdfcbank.
  const labels = (fromAddress.split("@")[1] ?? "").toLowerCase().split(".");
  labels.pop();
  if (
    /^(com?|bank|org|net|gov)$/.test(labels.at(-1) ?? "") && labels.length > 1
  ) {
    labels.pop();
  }
  return labels.pop()?.slice(0, 30) || "Bank email";
}
