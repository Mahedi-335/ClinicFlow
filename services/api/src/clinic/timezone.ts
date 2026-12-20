/**
 * Facility-timezone conversion helpers (no dependency).
 * Availability is published in facility-local wall time; appointments
 * are stored in UTC. Conversion uses Intl offset resolution and is
 * iterated twice so DST transitions settle on the right offset.
 */

function offsetMs(timeZone: string, at: Date): number {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    hour12: false,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  }).formatToParts(at);
  const get = (type: string): number => Number(parts.find((p) => p.type === type)?.value ?? 0);
  const asUtc = Date.UTC(
    get("year"),
    get("month") - 1,
    get("day"),
    get("hour") % 24,
    get("minute"),
    get("second"),
  );
  return asUtc - Math.floor(at.getTime() / 1000) * 1000;
}

/** Facility-local wall time (YYYY-MM-DD + HH:MM) to a UTC Date. */
export function zonedTimeToUtc(date: string, time: string, timeZone: string): Date {
  const [year, month, day] = date.split("-").map(Number);
  const [hour, minute] = time.split(":").map(Number);
  const naiveUtc = Date.UTC(year, month - 1, day, hour, minute);
  let utc = naiveUtc - offsetMs(timeZone, new Date(naiveUtc));
  utc = naiveUtc - offsetMs(timeZone, new Date(utc));
  return new Date(utc);
}

export interface LocalParts {
  date: string;
  time: string;
  dayOfWeek: number;
}

/** UTC instant to facility-local date/time parts. */
export function utcToZonedParts(at: Date, timeZone: string): LocalParts {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    hour12: false,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    weekday: "short",
  }).formatToParts(at);
  const get = (type: string): string => parts.find((p) => p.type === type)?.value ?? "";
  const date = `${get("year")}-${get("month")}-${get("day")}`;
  const time = `${String(Number(get("hour")) % 24).padStart(2, "0")}:${get("minute")}`;
  const dayOfWeek = new Date(`${date}T00:00:00Z`).getUTCDay();
  return { date, time, dayOfWeek };
}

export function addDays(date: string, days: number): string {
  const next = new Date(Date.parse(`${date}T00:00:00Z`) + days * 86_400_000);
  return next.toISOString().slice(0, 10);
}
