// deno test supabase/functions/ingest-email/
//
// The HDFC UPI wording is a real alert with the person, account, shop and
// numbers changed. The others follow wordings banks are known to use but are
// written by hand: replace them with real ones as they turn up.
import { assertEquals } from "jsr:@std/assert@1";
import {
  bankName,
  findMoney,
  htmlToText,
  offsetOf,
  readPayment,
  type Sent,
  whenItHappened,
} from "./read_email.ts";

const at = new Date("2026-12-12T14:15:32+05:30");
const india: Sent = { at, offset: 330, domain: "hdfcbank.bank.in" };
const from = (domain: string, offset: number | null = null): Sent => ({
  at,
  offset,
  domain,
});

const HDFC_HTML = `<!doctype html><html><head><title>HDFC BANK</title>
<style>.td{padding:0 25px}</style></head><body><table><tr><td class="td">Dear
Customer,<br><br>Greetings from HDFC Bank!<br><br>Rs.70.00 is debited from your
account ending 0000 towards VPA ******0000@ybl (Asha tea stall) on 12-12-26.<br><br>UPI
transaction reference no.: 100000000001.<br><br>If you did not authorize this
transaction, please report it immediately at: <br>a. When in India (Toll free):
1800 000 0000 <br>c. Or SMS 'BLOCK UPI' to 7000000000.<br><br>We&#39;re here to
support you.</td></tr></table>For more details on Service charges and Fees,
<a href="https://x.example/?a=Rs.999">click here.</a></body></html>`;

Deno.test("HDFC UPI alert, HTML only", () => {
  assertEquals(readPayment(htmlToText(HDFC_HTML), india), {
    kind: "payment",
    amount: 70,
    currency: "INR",
    merchant: "Asha tea stall",
    reference: "100000000001",
    occurredAt: at,
    channel: "UPI",
  });
});

const payments: [string, Sent, string, number, string, string | null][] = [
  [
    "Indian card",
    india,
    "Rs.1,249.50 spent on your Credit Card ending 0000 at SWIGGY on 12-12-2026. Avl Lmt: Rs.98,000",
    1249.5,
    "INR",
    "SWIGGY",
  ],
  [
    "amount after the verb",
    india,
    "Your A/c XX0000 has been debited for INR 2,00,000.00 on 12-Dec-26 towards ATM cash withdrawal.",
    200000,
    "INR",
    "ATM cash withdrawal",
  ],
  [
    "balance first",
    india,
    "Available balance: Rs.5,000.00. Rs.320 paid to Ramesh Kumar via UPI on 12/12/26.",
    320,
    "INR",
    "Ramesh Kumar",
  ],
  [
    "debited here, credited there",
    india,
    "A/c XX0000 debited by Rs 500.00 and credited to VPA shop@okaxis on 12-12-26. Ref 100000000002",
    500,
    "INR",
    "shop@okaxis",
  ],
  [
    "code after the amount",
    india,
    "70.00 INR was debited from account 1203 on 12-12-26.",
    70,
    "INR",
    null,
  ],
  [
    "United States",
    from("chase.com"),
    "Alerts over $1.00 are on. Your card was charged $1,023.45 at STARBUCKS STORE on Dec 12, 2026.",
    1023.45,
    "USD",
    "STARBUCKS STORE",
  ],
  [
    "Australia, plain $",
    from("commbank.com.au", 660),
    "You paid $12.50 to Corner Cafe.",
    12.5,
    "AUD",
    "Corner Cafe",
  ],
  [
    "Britain",
    from("monzo.com"),
    "£4.20 spent at Pret A Manger on 12/12/2026",
    4.2,
    "GBP",
    "Pret A Manger",
  ],
  [
    "Emirates",
    from("emiratesnbd.com", 240),
    "AED 250.00 was debited from your account ending 0000 at CARREFOUR on 12/12/2026.",
    250,
    "AED",
    "CARREFOUR",
  ],
  [
    "Pakistan, Rs",
    from("hbl.com.pk"),
    "Rs. 1,500 sent to Ali Traders on 12-12-2026.",
    1500,
    "PKR",
    "Ali Traders",
  ],
  [
    "Kuwait, three decimals",
    from("nbk.com"),
    "KWD 12.500 charged to your card at Lulu on 12/12/2026.",
    12.5,
    "KWD",
    "Lulu",
  ],
  [
    "Indonesia, dots for thousands",
    from("bca.co.id"),
    "Rp 50.000 paid to Warung Ibu on 12/12/2026.",
    50000,
    "IDR",
    "Warung Ibu",
  ],
  [
    "Germany, in English",
    from("n26.com"),
    "You spent 1.234,56 € at IKEA.",
    1234.56,
    "EUR",
    "IKEA",
  ],
];
for (const [name, sent, text, amount, currency, merchant] of payments) {
  Deno.test(`payment: ${name}`, () => {
    const r = readPayment(text, sent);
    assertEquals(r.kind, "payment");
    if (r.kind !== "payment") return;
    assertEquals([r.amount, r.currency, r.merchant], [
      amount,
      currency,
      merchant,
    ]);
  });
}

const others: [string, string][] = [
  [
    "money coming in",
    "Rs.5,000.00 is credited to your account ending 0000 by VPA a@ybl on 12-12-26.",
  ],
  [
    "a refund",
    "A refund of $30 from AMAZON has been credited to your card. You had paid on 1-12-26.",
  ],
  ["a code", "123456 is the OTP for your transaction of Rs.900 at AMAZON."],
  [
    "not yet",
    "£9.99 will be debited from your account on 15-12-26 for Netflix autopay.",
  ],
  [
    "declined",
    "Your transaction of Rs.4,000 spent at FLIPKART was declined due to insufficient funds.",
  ],
  ["no amount", "Your statement is ready. Please log in to view it."],
];
for (const [name, text] of others) {
  Deno.test(`not a payment: ${name}`, () => {
    assertEquals(readPayment(text, india).kind, "not-a-payment");
  });
}

// The rules only know English. Anything else with money in it goes to the model
// rather than being guessed at, or dropped.
const unsure: [string, string][] = [
  ["no clear verb", "Transaction alert: Rs.450, card 0000, ZEPTO"],
  ["Spanish", "Compra aprobada por 25,30 EUR en MERCADONA el 12/12/2026."],
  ["German", "Kartenzahlung über 18,90 € bei REWE am 12.12.2026"],
  ["Portuguese", "Compra de R$ 1.250,00 aprovada em PADARIA SOL"],
  ["Japanese", "ご利用金額：1,200円 ご利用先：ローソン"],
  ["Arabic", "تم خصم ٥٠٫٠٠ درهم من حسابك"],
];
for (const [name, text] of unsure) {
  Deno.test(`left to the model: ${name}`, () => {
    assertEquals(readPayment(text, from("bank.example")).kind, "unsure");
  });
}

Deno.test("amounts are read the way each place writes them", () => {
  const read = (text: string, domain = "x.com") =>
    findMoney(text, domain).map((m) => `${m.amount} ${m.currency}`);
  assertEquals(read("1 234,56 €"), ["1234.56 EUR"]);
  assertEquals(read("CHF 1'250.50"), ["1250.5 CHF"]);
  assertEquals(read("R$ 1.250,00"), ["1250 BRL"]);
  assertEquals(read("S$12.80 and US$3"), ["12.8 SGD", "3 USD"]);
  assertEquals(read("kr 99,50", "dnb.no"), ["99.5 NOK"]);
  assertEquals(read("R250.00", "fnb.co.za"), ["250 ZAR"]);
  assertEquals(read("account 1203 INR 500"), ["500 INR"]);
  // Three capitals are not a currency just for standing next to a number.
  assertEquals(read("CALL 1800 or PIN 1234"), []);
});

Deno.test("dates: same day keeps the time, an older one is midday", () => {
  assertEquals(whenItHappened("on 12-12-26.", india), at);
  assertEquals(whenItHappened("on 12 Dec 2026", india), at);
  assertEquals(
    whenItHappened("on 10-12-26", india).toISOString(),
    "2026-12-10T06:30:00.000Z",
  );
  // A card expiry is not when you paid.
  assertEquals(whenItHappened("valid till 31-12-2030", india), at);
  // Just after midnight in India is still the day before in UTC.
  const late = { ...india, at: new Date("2026-12-12T00:10:00+05:30") };
  assertEquals(whenItHappened("on 12-12-26", late), late.at);
});

Deno.test("dates: the day and month order is worked out, not assumed", () => {
  const march = new Date("2026-03-05T20:00:00Z");
  const us = { at: march, offset: -300, domain: "chase.com" };
  const uk = { at: march, offset: null, domain: "monzo.com" };
  assertEquals(whenItHappened("on 03/05/2026", us), march);
  assertEquals(whenItHappened("on 05/03/2026", uk), march);
  assertEquals(whenItHappened("on 2026-03-05", uk), march);
  assertEquals(whenItHappened("on Mar 5, 2026", us), march);
});

Deno.test("the sender's clock is used only when it says something", () => {
  assertEquals(offsetOf("Sat, 12 Dec 2026 14:15:32 +0530"), 330);
  assertEquals(offsetOf("Sat, 12 Dec 2026 03:45:32 -0500"), -300);
  assertEquals(offsetOf("Sat, 12 Dec 2026 08:45:32 +0000 (UTC)"), null);
  assertEquals(offsetOf("Sat, 12 Dec 2026 08:45:32 GMT"), null);
});

Deno.test("bank names come from the sender, not a list", () => {
  assertEquals(
    bankName("HDFC Bank InstaAlerts", "a@hdfcbank.bank.in"),
    "HDFC Bank",
  );
  assertEquals(
    bankName("Indian Bank - Alerts", "a@indianbank.bank.in"),
    "Indian Bank",
  );
  assertEquals(bankName("", "alerts@indianbank.bank.in"), "indianbank");
  assertEquals(bankName("no-reply", "no-reply@info.monzo.com"), "monzo");
  assertEquals(bankName("Alerts", "x@mail.commbank.com.au"), "commbank");
  assertEquals(bankName("三菱UFJ銀行", "x@mufg.jp"), "三菱UFJ銀行");
});
