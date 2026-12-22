(() => {
  'use strict';
  const dates = document.querySelectorAll('[data-sunday]');
  const labels = document.querySelectorAll('[data-when]');
  const links = document.querySelectorAll('a[data-once]');
  if (!dates.length && !labels.length && !links.length) return;

  const eastern = new Intl.DateTimeFormat('en-US', {
    timeZone: 'America/New_York', year: 'numeric', month: 'numeric', day: 'numeric',
    hour: 'numeric', minute: 'numeric', hourCycle: 'h23'
  });
  const display = new Intl.DateTimeFormat('en-US', {
    timeZone: 'UTC', weekday: 'long', month: 'long', day: 'numeric'
  });
  // Represent Eastern clock fields as UTC fields for browser-zone-independent arithmetic.
  function wallClock(instant) {
    const parts = {};
    for (const { type, value } of eastern.formatToParts(instant)) parts[type] = Number(value);
    return Date.UTC(parts.year, parts.month - 1, parts.day, parts.hour, parts.minute);
  }

  function stamp(ms) {
    return new Date(ms).toISOString().replace(/[-:]/g, '').replace(/\.\d+Z$/, 'Z');
  }

  function calendar(day, start, end, now) {
    const lines = [
      'BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Trinity Assembly of God//Worship//EN',
      'BEGIN:VEVENT', 'UID:trinity-jc-worship-' + day + '@trinity-jc.local',
      'DTSTAMP:' + stamp(now), 'DTSTART:' + stamp(start), 'DTEND:' + stamp(end),
      'SUMMARY:Sunday Worship at Trinity Assembly of God',
      'LOCATION:617 University Parkway\\, Johnson City\\, TN 37604',
      'END:VEVENT', 'END:VCALENDAR', ''
    ];
    return new Blob([lines.join('\r\n')], { type: 'text/calendar;charset=utf-8' });
  }

  let timer, currentDay, download;
  function refresh() {
    const now = Date.now();
    const local = wallClock(now);
    const sunday = new Date(local);
    sunday.setUTCDate(sunday.getUTCDate() + (7 - sunday.getUTCDay()) % 7);
    sunday.setUTCHours(10, 30, 0, 0);
    const duration = 2 * 60 * 60 * 1000;
    if (local >= sunday.getTime() + duration) sunday.setUTCDate(sunday.getUTCDate() + 7);
    while (window.trinityUpdates?.cancel.includes(sunday.toISOString().slice(0,10))) sunday.setUTCDate(sunday.getUTCDate()+7);
    const status = local >= sunday.getTime() ? 'In progress' : 'Next service';
    labels.forEach(el => { if (el.textContent !== status) el.textContent = status; });

    const day = sunday.toISOString().slice(0, 10);
    if (day !== currentDay) {
      currentDay = day;
      dates.forEach(el => {
        el.dateTime = day;
        el.textContent = display.format(sunday);
      });
      if (links.length && URL.createObjectURL) {
        // At 10:30 UTC the Sunday DST transition has already happened in Tennessee.
        const offset = wallClock(sunday) - sunday.getTime();
        const start = sunday.getTime() - offset;
        if (download) URL.revokeObjectURL(download);
        download = URL.createObjectURL(calendar(day, start, start + duration, now));
        links.forEach(el => {
          el.href = download;
          el.download = 'trinity-worship-' + day + '.ics';
          el.hidden = false;
        });
      }
    }
    clearTimeout(timer);
    timer = setTimeout(refresh, 60000 - (Date.now() % 60000));
  }
  refresh();
  window.addEventListener('pageshow', refresh);
  document.addEventListener('visibilitychange', refresh);
})();

