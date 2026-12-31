// Shared currency metadata for receipts that aren't in Rupees. No conversion
// is ever done here -- amounts are stored and shown exactly as entered, each
// tagged with its own currency code, so a real INR conversion can be added
// later if the Trust wants one.
//
// To support an additional currency later: add an entry below, AND widen the
// `currency` CHECK constraint on the `receipts` table in Supabase to match.
const CURRENCIES = {
  INR: { symbol: "₹", code: "INR", word: "Rupees", locale: "en-IN" },
  USD: { symbol: "$",      code: "USD", word: "Dollars", locale: "en-US" },
  GBP: { symbol: "£", code: "GBP", word: "Pounds",  locale: "en-GB" },
  EUR: { symbol: "€", code: "EUR", word: "Euros",   locale: "de-DE" }
};

function currencyInfo(code) {
  return CURRENCIES[code] || CURRENCIES.INR;
}

function currencyOptionsHtml(selected) {
  const sel = selected || "INR";
  return Object.keys(CURRENCIES).map((code) => {
    const c = CURRENCIES[code];
    return `<option value="${code}"${code === sel ? " selected" : ""}>${c.symbol} ${code}</option>`;
  }).join("");
}
