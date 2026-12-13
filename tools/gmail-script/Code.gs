/**
 * Lekha: send my bank's payment emails to my Lekha account.
 *
 * This runs inside YOUR Google account and nobody else can open it. It can read
 * your mail but not change, send or delete any. Every 5 minutes it looks for new
 * emails from the SENDERS below and sends only those to Lekha, which keeps the
 * amount, date, shop and bank, and not the email.
 *
 * Setup: paste your code below, choose "setup" at the top, press Run.
 * To stop: choose "stop" and press Run.
 */
const LEKHA_CODE = 'PASTE_YOUR_CODE_HERE';

/**
 * Whose emails to send. Gmail looks for these words in the sender's name and
 * address, so "bank" alone finds most banks in the world: HDFC Bank, Bank of
 * America, alerts@hdfcbank.bank.in. The rest are banks, cards and payment apps
 * without that word in their name.
 *
 * Yours is missing? Add a word from its name or address, such as 'mybank.com'.
 * Want fewer? Delete everything but your own.
 */
const SENDERS = [
  // "Bank" in other languages
  'bank', 'banco', 'banca', 'banque', 'banka', 'bankasi', 'banken', 'bankas',
  'sparkasse', 'raiffeisen', 'caixa', 'bancolombia', 'pankki',
  // Cards and payment apps
  'americanexpress', 'amex', 'visa', 'mastercard', 'discover', 'sbicard',
  'rupay', 'paypal', 'wise', 'revolut', 'monzo', 'n26', 'nubank', 'venmo',
  'paytm', 'phonepe', 'cred',
  // Banks without "bank" as a separate word in their name
  'chase', 'citi', 'wellsfargo', 'capitalone', 'usbank', 'hsbc', 'barclays',
  'lloyds', 'natwest', 'santander', 'halifax', 'starlingbank', 'bbva', 'ing',
  'bnpparibas', 'unicredit', 'nordea', 'swedbank', 'dnb', 'abnamro', 'rabobank',
  'scotiabank', 'cibc', 'bmo', 'rbc', 'anz', 'westpac', 'nab', 'commbank', 'dbs',
  'ocbc', 'uob', 'maybank', 'cimb', 'bca', 'bdo', 'emiratesnbd', 'adcb', 'nbk',
  'absa', 'fnb', 'gtbank', 'equitybank', 'itau', 'bradesco', 'smbc', 'mufg',
];

// Statements come as attachments, and offers land in Promotions.
const SEARCH =
  '{' + SENDERS.map((s) => 'from:' + s).join(' ') + '}' +
  ' -has:attachment -category:promotions';

const LEKHA_URL =
  'https://fakourjihbbpbjrcvuqw.supabase.co/functions/v1/ingest-email';

function setup() {
  if (!/^[0-9a-f]{32}$/.test(LEKHA_CODE)) {
    throw new Error('Paste your Lekha code between the quotes on line 12 first.');
  }
  stop();
  ScriptApp.newTrigger('sendNewPayments').timeBased().everyMinutes(5).create();
  console.log(sendNewPayments());
}

function stop() {
  ScriptApp.getProjectTriggers().forEach((t) => ScriptApp.deleteTrigger(t));
}

function sendNewPayments() {
  // Two runs at once would send the same emails twice.
  const lock = LockService.getScriptLock();
  if (!lock.tryLock(1000)) return 'Already running.';
  const store = PropertiesService.getScriptProperties();
  const done = JSON.parse(store.getProperty('done') || '[]');
  const tries = JSON.parse(store.getProperty('tries') || '{}');
  let sent = 0, waiting = 0;
  try {
    const found = Gmail.Users.Messages.list('me', {
      q: SEARCH + ' newer_than:2d',
      maxResults: 50,
    }).messages || [];
    // Oldest first, so a long wait is worked through in order.
    for (const { id } of found.reverse()) {
      if (done.includes(id)) continue;
      const raw = Gmail.Users.Messages.get('me', id, { format: 'raw' }).raw;
      const reply = UrlFetchApp.fetch(LEKHA_URL, {
        method: 'post',
        contentType: 'application/json',
        muteHttpExceptions: true,
        payload: JSON.stringify({
          code: LEKHA_CODE,
          // Apps Script hands this over as bytes.
          raw: Array.isArray(raw) ? Utilities.base64EncodeWebSafe(raw) : raw,
        }),
      });
      const status = reply.getResponseCode();
      if (status === 401) {
        throw new Error('Lekha does not know this code. Copy it again from the app.');
      }
      // 400 is an email Lekha can never read; asking again would not help.
      if (status === 200 || status === 400) {
        done.push(id);
        delete tries[id];
        sent++;
        continue;
      }
      waiting++;
      // 429 is Lekha asking for patience. Anything else that keeps failing is
      // dropped after a while, so one odd email cannot use up the day's AI.
      if (status !== 429) tries[id] = (tries[id] || 0) + 1;
      if (tries[id] >= 5) {
        done.push(id);
        delete tries[id];
        console.log('Gave up on one email after 5 tries.');
      }
    }
  } finally {
    store.setProperty('done', JSON.stringify(done.slice(-300)));
    store.setProperty('tries', JSON.stringify(tries));
    lock.releaseLock();
  }
  return `Sent ${sent} email(s) to Lekha.` +
    (waiting ? ` ${waiting} will be tried again in 5 minutes.` : '');
}
