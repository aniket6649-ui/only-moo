/*
  only.moo Google Sheets bridge.

  Setup:
  1. Open your Google Sheet.
  2. Extensions > Apps Script.
  3. Paste this file and save.
  4. Project Settings > Script Properties:
     add OMOO_SECRET = the same value as GOOGLE_SHEETS_SECRET in your environment.
  5. Deploy > New deployment > Web app.
     Execute as: Me
     Who has access: Anyone
  6. Copy the Web app URL into GOOGLE_SHEETS_WEBAPP_URL.

  The backend sends JSON with a secret field and an x-omoo-secret header.
  The secret is validated against Script Properties.
*/

const SHEET_NAME = "Enquiries";
const SECRET_PROPERTY = "OMOO_SECRET";
const DEFAULT_HEADERS = ["Name", "Email", "Service", "Service Name", "Message", "Submitted At"];

function doPost(e) {
  try {
    // Parse the request body.
    let data = {};
    if (e && e.postData && e.postData.contents) {
      data = JSON.parse(e.postData.contents);
    } else {
      throw new Error("No JSON body received.");
    }

    // Validate secret: from body.secret or x-omoo-secret header.
    const expected = PropertiesService.getScriptProperties().getProperty(SECRET_PROPERTY);
    const provided = data.secret || (e.headers && e.headers["x-omoo-secret"]);
    if (!expected || provided !== expected) {
      return respond({ ok: false, error: "Unauthorized" });
    }

    // Get or create the sheet, creating headers if the sheet is empty.
    const sheet = getOrCreateSheet();

    // Build the row from the incoming enquiry fields.
    const name = data.name || "";
    const email = data.email || "";
    const service = data.service || "";
    const serviceName = data.serviceName || "";
    const details = data.details || "";
    const submittedAt = data.submittedAt || new Date().toISOString();

    // Append the row.
    sheet.appendRow([
      quoteSheetText(name),
      quoteSheetText(email),
      quoteSheetText(service),
      quoteSheetText(serviceName),
      quoteSheetText(details),
      quoteSheetText(submittedAt)
    ]);

    return respond({ ok: true });
  } catch (error) {
    return respond({ ok: false, error: String(error && error.message ? error.message : error) });
  }
}

function quoteSheetText(value) {
  const text = String(value == null ? "" : value);
  // Prevent visitor text from being evaluated as a spreadsheet formula.
  return /^[=+\-@\t\r]/.test(text) ? "'" + text : text;
}

function getOrCreateSheet() {
  const book = SpreadsheetApp.getActiveSpreadsheet();
  let sheet = book.getSheetByName(SHEET_NAME);
  if (!sheet) {
    sheet = book.insertSheet(SHEET_NAME);
  }
  // If the sheet is empty, create headers.
  if (sheet.getLastRow() === 0) {
    sheet.appendRow(DEFAULT_HEADERS);
  }
  return sheet;
}

function respond(payload) {
  return ContentService
    .createTextOutput(JSON.stringify(payload))
    .setMimeType(ContentService.MimeType.JSON);
}
