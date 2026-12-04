/**
 * Sistah-Friends Google Sheets backend — v3 (December 2026)
 *
 * What this script does
 *   • Saves every website form into its own tab: Members, Referrals, RSVPs,
 *     Suggestions, Events, Merch Orders, Other Submissions.
 *   • Emails designerdestinationsandevents@gmail.com about every submission.
 *   • Emails a confirmation to sistahs who submit an event or place a merch order.
 *   • Publishes APPROVED events to the website calendar (view=events).
 *   • Publishes the Sistah-Friends Spotlight list (view=community).
 *
 * HOW TO UPDATE (keeps the same website URL — do this once):
 *   1. Open the Sistah-Friends Google Sheet > Extensions > Apps Script.
 *   2. Select everything in the editor, delete it, paste this whole file, Save.
 *   3. In the function dropdown pick setupSistahFriendsDatabase and click Run
 *      (adds the Events and Merch Orders tabs; safe to run more than once).
 *   4. Deploy > Manage deployments > pencil (Edit) on the EXISTING Web App >
 *      Version: "New version" > Execute as: Me > Who has access: Anyone > Deploy.
 *      Do NOT create a "New deployment" — that would change the URL.
 *
 * HOW TO APPROVE A SISTAH'S EVENT
 *   Open the Events tab, find the row, change Status from "Pending" to "Approved".
 *   It appears on the website calendar within a minute. "Declined" hides it.
 *
 * HOW TO ADD AN OFFICIAL SISTAH-FRIENDS EVENT
 *   Submit it through "Share Your Event" on the website with Event Type
 *   "Official Sistah-Friends Gathering", then mark it Approved. Official
 *   gatherings are featured at the top of the website and get an RSVP button.
 */
const NOTIFICATION_EMAIL = 'designerdestinationsandevents@gmail.com';
const DATABASE_PROPERTY = 'SISTAH_FRIENDS_SPREADSHEET_ID';
const SITE_URL = 'https://www.optimaxproai.com/sistahfriends/';
const OFFICIAL_TYPE = 'Official Sistah-Friends Gathering';

// Keep in sync with SF_PRODUCTS in index.html. The server re-prices every
// order from this table, so a visitor cannot change prices in her browser.
const MERCH_PRICES = {
  'Sistah-Friends Tee': 30,
  'Sistah-Friends Hoodie': 55,
  'Sistah-Friends Tote': 25
};

const TABS = ['Members', 'Referrals', 'RSVPs', 'Suggestions', 'Events', 'Merch Orders', 'Other Submissions'];

function setupSistahFriendsDatabase() {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  if (!ss) throw new Error('Open this script from the Sistah-Friends Google Sheet, then run setup again.');

  PropertiesService.getScriptProperties().setProperty(DATABASE_PROPERTY, ss.getId());

  TABS.forEach(name => {
    let sheet = ss.getSheetByName(name);
    if (!sheet) sheet = ss.insertSheet(name);
    sheet.setFrozenRows(1);
  });

  ensureHeaders_(ss.getSheetByName('Events'), ['Status', 'Event Name', 'Event Type', 'Event Date',
    'Start Time', 'End Time', 'Venue', 'Address or City', 'Cost', 'Event Link', 'Flyer Link',
    'Description', 'Hosted By', 'Submitter Name', 'Email', 'Phone']);
  ensureHeaders_(ss.getSheetByName('Merch Orders'), ['Order Status', 'Order ID', 'Name', 'Email',
    'Phone', 'Order Summary', 'Verified Total', 'Fulfillment', 'Shipping Address', 'Order Notes']);

  addStatusDropdown_(ss.getSheetByName('Events'), 'Status', ['Pending', 'Approved', 'Declined']);
  addStatusDropdown_(ss.getSheetByName('Merch Orders'), 'Order Status',
    ['New - Awaiting Payment', 'Paid', 'Ready / Shipped', 'Complete', 'Cancelled']);

  try {
    SpreadsheetApp.getUi().alert('Sistah-Friends setup is complete. Now update the existing Web App deployment (Deploy > Manage deployments > Edit > New version).');
  } catch (e) { /* run from editor without UI */ }
}

/* ------------------------------------------------------------------ */
/* GET: public feeds                                                    */
/* ------------------------------------------------------------------ */
function doGet(e) {
  const p = (e && e.parameter) ? e.parameter : {};
  const view = String(p.view || '');

  if (view === 'community') return renderCommunitySpotlight_();
  if (view === 'events') return eventsFeed_(p.callback);

  return HtmlService
    .createHtmlOutput(
      '<!doctype html><html><body style="font-family:Arial,sans-serif;padding:28px">' +
      '<h2>Sistah-Friends form service is active.</h2>' +
      '<p>This endpoint receives website form submissions.</p>' +
      '</body></html>'
    )
    .setTitle('Sistah-Friends');
}

function eventsFeed_(callback) {
  let events = [];
  try {
    const ss = openDb_();
    const sheet = ss.getSheetByName('Events');
    if (sheet && sheet.getLastRow() > 1) {
      const values = sheet.getDataRange().getValues();
      const headers = values.shift().map(h => String(h).trim());
      const idx = {};
      headers.forEach((h, i) => idx[h] = i);
      const tz = Session.getScriptTimeZone();
      const get = (row, h) => idx[h] === undefined ? '' : row[idx[h]];

      events = values
        .map((row, n) => ({ row, n }))
        .filter(o => String(get(o.row, 'Status')).trim().toLowerCase() === 'approved')
        .map(o => {
          const r = o.row;
          const type = String(get(r, 'Event Type') || '').trim();
          return {
            id: 'sheet-' + (o.n + 2),
            title: String(get(r, 'Event Name') || '').trim(),
            category: type,
            official: type === OFFICIAL_TYPE,
            date: toIsoDate_(get(r, 'Event Date'), tz),
            start: toTime_(get(r, 'Start Time'), tz),
            end: toTime_(get(r, 'End Time'), tz),
            venue: String(get(r, 'Venue') || '').trim(),
            address: String(get(r, 'Address or City') || '').trim(),
            cost: String(get(r, 'Cost') || '').trim(),
            link: safePublicUrl_(get(r, 'Event Link')),
            flyer: safePublicUrl_(get(r, 'Flyer Link')),
            description: String(get(r, 'Description') || '').trim(),
            host: String(get(r, 'Hosted By') || get(r, 'Submitter Name') || '').trim()
          };
        })
        .filter(ev => ev.title && ev.date);
    }
  } catch (err) {
    events = [];
  }

  const json = JSON.stringify({ events: events, updated: new Date().toISOString() });
  const cb = String(callback || '');
  if (/^[A-Za-z_$][\w$.]{0,60}$/.test(cb)) {
    return ContentService.createTextOutput(cb + '(' + json + ');')
      .setMimeType(ContentService.MimeType.JAVASCRIPT);
  }
  return ContentService.createTextOutput(json).setMimeType(ContentService.MimeType.JSON);
}

/* ------------------------------------------------------------------ */
/* POST: form submissions                                               */
/* ------------------------------------------------------------------ */
function doPost(e) {
  try {
    const params = (e && e.parameter) ? e.parameter : {};
    const ss = openDb_();
    const subject = params._subject || 'Sistah-Friends Website Submission';
    const tabName = chooseTab_(subject);
    const sheet = ss.getSheetByName(tabName) || ss.insertSheet(tabName);

    const data = {};
    if (tabName === 'Events') data['Status'] = 'Pending';
    if (tabName === 'Merch Orders') {
      data['Order Status'] = 'New - Awaiting Payment';
      data['Order ID'] = 'SF-' + Utilities.formatDate(new Date(), Session.getScriptTimeZone(), 'MMdd') +
        '-' + Math.floor(1000 + Math.random() * 9000);
    }
    Object.assign(data, cleanData_(params));

    if (data['Spotlight URL']) data['Spotlight URL'] = normalizeUrl_(data['Spotlight URL']);
    if (data['Event Link']) data['Event Link'] = normalizeUrl_(data['Event Link']);
    if (data['Flyer Link']) data['Flyer Link'] = normalizeUrl_(data['Flyer Link']);

    if (tabName === 'Merch Orders') {
      const priced = priceOrder_(params['Order JSON']);
      data['Order Summary'] = priced.summary || data['Order Summary'] || '';
      data['Verified Total'] = priced.total ? '$' + priced.total.toFixed(2) : 'Check order';
      delete data['Order JSON'];
    }

    data['Submitted At'] = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm:ss');
    data['Source'] = 'Sistah-Friends Website';

    appendFlexibleRow_(sheet, data);
    sendNotification_(subject, data, tabName);
    sendConfirmation_(tabName, data);

    return redirectPage_(sanitizeRedirect_(params._next));
  } catch (err) {
    MailApp.sendEmail({
      to: NOTIFICATION_EMAIL,
      subject: 'Sistah-Friends form error',
      htmlBody: '<p>A website submission could not be saved.</p><p><strong>Error:</strong> ' +
        escapeHtml_(String(err)) + '</p>'
    });
    return HtmlService.createHtmlOutput(
      '<!doctype html><html><body style="font-family:Arial;padding:30px">' +
      '<h2>We received an error while saving your submission.</h2>' +
      '<p>Please email ' + NOTIFICATION_EMAIL + ' so we can assist.</p></body></html>'
    );
  }
}

function openDb_() {
  const ssId = PropertiesService.getScriptProperties().getProperty(DATABASE_PROPERTY);
  if (!ssId) throw new Error('Database is not configured. Run setupSistahFriendsDatabase() first.');
  return SpreadsheetApp.openById(ssId);
}

function chooseTab_(subject) {
  const s = String(subject).toLowerCase();
  if (s.includes('member profile')) return 'Members';
  if (s.includes('referral')) return 'Referrals';
  if (s.includes('rsvp')) return 'RSVPs';
  if (s.includes('suggestion')) return 'Suggestions';
  if (s.includes('event submission')) return 'Events';
  if (s.includes('merch order')) return 'Merch Orders';
  return 'Other Submissions';
}

function cleanData_(params) {
  const out = {};
  Object.keys(params).forEach(key => {
    if (key.startsWith('_')) return;
    // Prevent spreadsheet formula injection from public form fields.
    let v = String(params[key]);
    if (/^[=+@]/.test(v)) v = "'" + v;
    out[key] = v;
  });
  return out;
}

function priceOrder_(json) {
  let lines = [];
  try { lines = JSON.parse(json || '[]'); } catch (e) { lines = []; }
  let total = 0;
  const parts = [];
  lines.slice(0, 30).forEach(l => {
    const price = MERCH_PRICES[l.item];
    const qty = Math.max(0, Math.min(20, parseInt(l.qty, 10) || 0));
    if (!price || !qty) return;
    total += price * qty;
    parts.push(qty + ' × ' + l.item + ' (' + [l.color, l.size].filter(Boolean).join(', ') + ') @ $' + price);
  });
  return { total: total, summary: parts.join('\n') };
}

function ensureHeaders_(sheet, wanted) {
  if (!sheet) return;
  const lastCol = sheet.getLastColumn();
  let headers = lastCol ? sheet.getRange(1, 1, 1, lastCol).getValues()[0].filter(String) : [];
  const missing = wanted.filter(h => !headers.includes(h));
  if (!missing.length) return;
  headers = headers.concat(missing);
  sheet.getRange(1, 1, 1, headers.length).setValues([headers])
    .setFontWeight('bold').setBackground('#44006f').setFontColor('#ffffff');
}

function addStatusDropdown_(sheet, header, options) {
  if (!sheet) return;
  const headers = sheet.getRange(1, 1, 1, Math.max(sheet.getLastColumn(), 1)).getValues()[0];
  const col = headers.indexOf(header) + 1;
  if (!col) return;
  const rule = SpreadsheetApp.newDataValidation().requireValueInList(options, true).setAllowInvalid(true).build();
  sheet.getRange(2, col, Math.max(sheet.getMaxRows() - 1, 1), 1).setDataValidation(rule);
}

function appendFlexibleRow_(sheet, data) {
  const lastCol = Math.max(sheet.getLastColumn(), 0);
  let headers = lastCol ? sheet.getRange(1, 1, 1, lastCol).getValues()[0].filter(String) : [];
  const newHeaders = Object.keys(data).filter(key => !headers.includes(key));

  if (newHeaders.length) {
    headers = headers.concat(newHeaders);
    sheet.getRange(1, 1, 1, headers.length).setValues([headers]);
    sheet.getRange(1, 1, 1, headers.length)
      .setFontWeight('bold')
      .setBackground('#44006f')
      .setFontColor('#ffffff');
  }

  // Write as plain text so dates/times stay exactly as the sistah typed them.
  const row = headers.map(h => data[h] !== undefined ? data[h] : '');
  const r = sheet.getLastRow() + 1;
  const range = sheet.getRange(r, 1, 1, headers.length);
  range.setNumberFormat('@');
  range.setValues([row]);
  try { sheet.autoResizeColumns(1, Math.min(headers.length, 20)); } catch (e) {}
}

function sendNotification_(subject, data, tabName) {
  const rows = Object.keys(data).map(key =>
    '<tr><td style="padding:6px 10px;border:1px solid #ddd;font-weight:bold">' +
    escapeHtml_(key) + '</td><td style="padding:6px 10px;border:1px solid #ddd;white-space:pre-line">' +
    escapeHtml_(String(data[key] || '')) + '</td></tr>'
  ).join('');

  let action = '';
  if (tabName === 'Events') action = '<p><strong>Action needed:</strong> open the <em>Events</em> tab and change Status to <strong>Approved</strong> to publish it on the calendar.</p>';
  if (tabName === 'Merch Orders') action = '<p><strong>Action needed:</strong> email this sistah her Cash App / Zelle payment details for <strong>' + escapeHtml_(data['Verified Total'] || '') + '</strong>, then update Order Status in the <em>Merch Orders</em> tab.</p>';

  MailApp.sendEmail({
    to: NOTIFICATION_EMAIL,
    replyTo: isEmail_(data['Email']) ? data['Email'] : NOTIFICATION_EMAIL,
    subject: subject + (data['Order ID'] ? ' ' + data['Order ID'] : ''),
    htmlBody:
      '<div style="font-family:Arial,sans-serif">' +
      '<h2 style="color:#44006f">New Sistah-Friends Website Submission</h2>' + action +
      '<table style="border-collapse:collapse">' + rows + '</table>' +
      '<p style="color:#666">This submission was also saved to the Sistah-Friends Google Sheet (' + escapeHtml_(tabName) + ' tab).</p>' +
      '</div>'
  });
}

function sendConfirmation_(tabName, data) {
  const to = data['Email'];
  if (!isEmail_(to)) return;
  const first = escapeHtml_(String(data['Submitter Name'] || data['Name'] || 'Sistah').split(' ')[0]);
  let subject, body;

  if (tabName === 'Events') {
    subject = 'We received your event: ' + (data['Event Name'] || 'Sistah-Friends');
    body = '<p>Hi ' + first + ',</p><p>Thank you for sharing <strong>' + escapeHtml_(data['Event Name'] || 'your event') +
      '</strong> with the Sistah-Friends community. Our team reviews every submission, and once it is approved it will appear on the ' +
      '<a href="' + SITE_URL + '#calendar">Sistah-Friends calendar</a>.</p>';
  } else if (tabName === 'Merch Orders') {
    subject = 'Your Sistah-Friends order ' + data['Order ID'];
    body = '<p>Hi ' + first + ',</p><p>Thank you for repping the sisterhood! Here is your order:</p>' +
      '<p style="white-space:pre-line;background:#faf3ff;padding:12px 14px;border-radius:10px">' + escapeHtml_(data['Order Summary'] || '') +
      '\n<strong>Total: ' + escapeHtml_(data['Verified Total'] || '') + '</strong>' +
      (String(data['Fulfillment'] || '').toLowerCase().includes('ship') ? '\n(+ shipping, confirmed by email)' : '') + '</p>' +
      '<p><strong>Next step:</strong> we will email you Cash App and Zelle payment details shortly. Your order is reserved once payment is received.</p>' +
      '<p>Order ID: <strong>' + escapeHtml_(data['Order ID']) + '</strong></p>';
  } else {
    return;
  }

  MailApp.sendEmail({
    to: to,
    replyTo: NOTIFICATION_EMAIL,
    name: 'Sistah-Friends',
    subject: subject,
    htmlBody: '<div style="font-family:Arial,sans-serif;color:#28162d;max-width:560px">' +
      '<div style="height:8px;background:linear-gradient(90deg,#520074,#e31379,#ff7a3d,#ffc83d);border-radius:4px"></div>' +
      body + '<p>With love,<br>Sistah-Friends<br><span style="color:#6e6072">Hosted by Designer Destinations &amp; Events</span></p></div>'
  });
}

/* ------------------------------------------------------------------ */
/* Helpers                                                              */
/* ------------------------------------------------------------------ */
function toIsoDate_(v, tz) {
  if (v instanceof Date) return Utilities.formatDate(v, tz, 'yyyy-MM-dd');
  const s = String(v || '').trim();
  let m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})/);
  if (m) return m[1] + '-' + pad_(m[2]) + '-' + pad_(m[3]);
  m = s.match(/^(\d{1,2})\/(\d{1,2})\/(\d{2,4})/);
  if (m) return (m[3].length === 2 ? '20' + m[3] : m[3]) + '-' + pad_(m[1]) + '-' + pad_(m[2]);
  const d = new Date(s);
  return isNaN(d) ? '' : Utilities.formatDate(d, tz, 'yyyy-MM-dd');
}

function toTime_(v, tz) {
  if (v instanceof Date) return Utilities.formatDate(v, tz, 'HH:mm');
  const s = String(v || '').trim();
  let m = s.match(/^(\d{1,2}):(\d{2})\s*(am|pm)?/i);
  if (!m) return '';
  let h = parseInt(m[1], 10);
  if (m[3]) { const pm = m[3].toLowerCase() === 'pm'; if (pm && h < 12) h += 12; if (!pm && h === 12) h = 0; }
  return pad_(h) + ':' + m[2];
}

function pad_(n) { return ('0' + n).slice(-2); }

function isEmail_(v) { return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(String(v || '').trim()); }

function normalizeUrl_(value) {
  let url = String(value || '').trim().replace(/^'/, '');
  if (!url) return '';
  if (!/^https?:\/\//i.test(url)) url = 'https://' + url.replace(/^\/+/, '');
  return url;
}

function sanitizeRedirect_(url) {
  const fallback = SITE_URL + 'thank-you.html';
  if (!url) return fallback;
  const value = String(url);
  if (/^https:\/\/(www\.)?optimaxproai\.com\//i.test(value)) return value;
  return fallback;
}

function redirectPage_(url) {
  const safe = escapeHtml_(url);
  return HtmlService.createHtmlOutput(
    '<!doctype html><html><head><meta charset="utf-8">' +
    '<meta http-equiv="refresh" content="0;url=' + safe + '">' +
    '</head><body><p>Thank you. Redirecting…</p>' +
    '<script>window.top.location.href=' + JSON.stringify(url) + ';</script>' +
    '</body></html>'
  );
}

function renderCommunitySpotlight_() {
  const ss = openDb_();
  const sheet = ss.getSheetByName('Members');

  if (!sheet || sheet.getLastRow() < 2) {
    return HtmlService.createHtmlOutput(communityHtml_([]))
      .setXFrameOptionsMode(HtmlService.XFrameOptionsMode.ALLOWALL);
  }

  const values = sheet.getDataRange().getDisplayValues();
  const headers = values.shift();

  const idx = {};
  headers.forEach((h, i) => idx[String(h).trim()] = i);

  const rows = values.map(row => ({
    firstName: getCell_(row, idx, 'First Name'),
    lastName: getCell_(row, idx, 'Last Name'),
    spotlightName: getCell_(row, idx, 'Spotlight Name'),
    spotlightUrl: getCell_(row, idx, 'Spotlight URL'),
    permission: getCell_(row, idx, 'Show in Sistah-Friends Spotlight')
  }))
  .filter(item =>
    item.spotlightName &&
    item.spotlightUrl &&
    String(item.permission).toLowerCase() === 'yes'
  );

  rows.reverse();

  return HtmlService
    .createHtmlOutput(communityHtml_(rows))
    .setTitle('Sistah-Friends Spotlight')
    .setXFrameOptionsMode(HtmlService.XFrameOptionsMode.ALLOWALL);
}

function getCell_(row, idx, header) {
  return idx[header] !== undefined ? String(row[idx[header]] || '').trim() : '';
}

// Accepts "optimaxproai.com" as well as "https://optimaxproai.com".
function safePublicUrl_(value) {
  const url = normalizeUrl_(value);
  if (!/^https?:\/\/[^\s"'<>]+\.[^\s"'<>]+/i.test(url)) return '';
  return url;
}

function communityHtml_(items) {
  const safeItems = items
    .map(item => {
      const url = safePublicUrl_(item.spotlightUrl);
      if (!url) return '';

      const displayName = escapeHtml_(item.spotlightName);
      const memberName = escapeHtml_(
        [item.firstName, item.lastName].filter(Boolean).join(' ')
      );

      return '<a class="spotlight-row" href="' + escapeHtml_(url) + '" target="_blank" rel="noopener">' +
        '<span class="spotlight-name">' + displayName + '</span>' +
        (memberName ? '<span class="member-name">' + memberName + '</span>' : '') +
        '<span class="visit">Visit ↗</span>' +
      '</a>';
    })
    .filter(Boolean)
    .join('');

  const body = safeItems || (
    '<div class="empty">' +
      '<strong>Our Sistah-Friends Spotlight is growing.</strong>' +
      '<span>Sistahs can add a business, LinkedIn profile, app, project or other link when they complete their member profile.</span>' +
    '</div>'
  );

  return '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<style>' +
      '*{box-sizing:border-box}body{margin:0;font-family:Manrope,Arial,sans-serif;color:#28162d;background:#fff}' +
      '.list{padding:4px 18px}' +
      '.spotlight-row{display:grid;grid-template-columns:minmax(0,1.7fr) minmax(0,1fr) auto;gap:14px;align-items:center;padding:14px 4px;border-bottom:1px solid #eadfe9;text-decoration:none;color:inherit}' +
      '.spotlight-row:last-child{border-bottom:0}' +
      '.spotlight-row:hover .spotlight-name{color:#bc0d96}' +
      '.spotlight-name{font-weight:800;color:#520074}' +
      '.member-name{font-size:13px;color:#6e6072}' +
      '.visit{font-size:12px;font-weight:800;color:#e31379;white-space:nowrap}' +
      '.empty{padding:34px 12px;text-align:center;color:#6e6072;display:grid;gap:7px}' +
      '.empty strong{color:#520074}' +
      '@media(max-width:600px){.spotlight-row{grid-template-columns:1fr auto}.member-name{grid-column:1}.visit{grid-column:2;grid-row:1 / span 2}}' +
    '</style></head><body><div class="list">' + body + '</div></body></html>';
}

function escapeHtml_(value) {
  return String(value)
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&#039;');
}
