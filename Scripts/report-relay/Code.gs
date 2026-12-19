// Hoverbird · the relay for Ask Hoverbird's Report button (a Google Apps Script web app).
//
// When Ask Hoverbird can't do something, the island offers Report. Clicking it sends the request and
// Hoverbird's and macOS's versions here, and this script mails them to the Google account that
// deployed it (Session.getEffectiveUser()), so no email address is written in the app or the repo.
//
// It only accepts Hoverbird's report format, cuts every field to a fixed length, sends plain text, and
// mails at most DAILY_LIMIT reports a day. How to deploy it: Scripts/report-relay/README.md.

const DAILY_LIMIT = 40;
const LONGEST_BODY = 4096;
// Each field Hoverbird sends, and the most characters kept from it.
const FIELDS = {
  request: 500,
  input: 5,
  understood: 200,
  reason: 300,
  version: 40,
  build: 20,
  macos: 20,
  date: 40,
};

function doPost(e) {
  try {
    if (!e || !e.postData || typeof e.postData.contents !== 'string') return answer(false, 'empty');
    if (e.postData.contents.length > LONGEST_BODY) return answer(false, 'too long');
    const sent = JSON.parse(e.postData.contents);
    if (!sent || sent.kind !== 'hoverbird-ask-cant-do' || sent.v !== '1') return answer(false, 'not a Hoverbird report');

    const report = {};
    for (const [name, longest] of Object.entries(FIELDS)) {
      if (typeof sent[name] !== 'string') return answer(false, 'missing ' + name);
      // One line each, no control characters.
      report[name] = sent[name].replace(/[\u0000-\u001f\u007f]+/g, ' ').trim().slice(0, longest);
    }
    if (!report.request) return answer(false, 'empty request');
    if (report.input !== 'voice' && report.input !== 'typed') return answer(false, 'input');

    if (!countToday()) return answer(false, 'daily limit');

    MailApp.sendEmail({
      to: Session.getEffectiveUser().getEmail(),
      subject: 'Hoverbird can\'t do: ' + report.request.slice(0, 80),
      body: [
        'Someone asked Ask Hoverbird for something it can\'t do yet, and clicked Report.',
        '',
        'Request:     ' + report.request,
        'Said/typed:  ' + report.input,
        'Understood:  ' + report.understood,
        'Why not:     ' + report.reason,
        '',
        'Hoverbird:   ' + report.version + ' (build ' + report.build + ')',
        'macOS:       ' + report.macos,
        'Asked at:    ' + report.date,
      ].join('\n'),
    });
    return answer(true);
  } catch (error) {
    return answer(false, 'could not read the report');
  }
}

function doGet() {
  return answer(false, 'reports are sent with POST');
}

// Counts one more report today (UTC); false once today's limit is reached.
function countToday() {
  const lock = LockService.getScriptLock();
  if (!lock.tryLock(5000)) return false;
  try {
    const store = PropertiesService.getScriptProperties();
    const today = 'sent-' + Utilities.formatDate(new Date(), 'UTC', 'yyyy-MM-dd');
    const count = Number(store.getProperty(today) || '0');
    if (count >= DAILY_LIMIT) return false;
    store.setProperty(today, String(count + 1));
    // Earlier days' counts aren't needed any more.
    for (const key of store.getKeys()) {
      if (key.indexOf('sent-') === 0 && key !== today) store.deleteProperty(key);
    }
    return true;
  } finally {
    lock.releaseLock();
  }
}

function answer(ok, why) {
  const body = ok ? { ok: true } : { ok: false, error: why };
  return ContentService.createTextOutput(JSON.stringify(body)).setMimeType(ContentService.MimeType.JSON);
}
