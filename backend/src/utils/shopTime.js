const env = require('../config/env');

// The shop's calendar, not the server's: containers run in UTC, where a sale
// at 2 am in Pakistan would still count as the previous day.
const formatter = new Intl.DateTimeFormat('en-US', {
  timeZone: env.shopTimezone,
  hourCycle: 'h23',
  year: 'numeric',
  month: 'numeric',
  day: 'numeric',
  hour: 'numeric',
  minute: 'numeric',
  second: 'numeric',
});

/** The instant at which the shop's current calendar day began. */
function startOfShopDay(now = new Date()) {
  const p = Object.fromEntries(formatter.formatToParts(now).map(({ type, value }) => [type, Number(value)]));
  const wallClock = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
  const offset = wallClock - Math.floor(now.getTime() / 1000) * 1000;
  return new Date(Date.UTC(p.year, p.month - 1, p.day) - offset);
}

module.exports = { startOfShopDay };
