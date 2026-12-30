export function normalizeTimeZone(value: string | undefined | null): string {
  const candidate = (value ?? "").trim() || "UTC";
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: candidate }).format(new Date());
    return candidate;
  } catch {
    return "UTC";
  }
}

export function localDayKey(timeZone: string, now = new Date()): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: normalizeTimeZone(timeZone),
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}

export function timeZoneFromRequest(headers: Record<string, unknown>, query?: Record<string, unknown>): string {
  const header = headers["x-timezone"];
  const fromHeader = Array.isArray(header) ? header[0] : header;
  const fromQuery = query?.timezone;
  const raw = (typeof fromHeader === "string" && fromHeader) || (typeof fromQuery === "string" && fromQuery) || "UTC";
  return normalizeTimeZone(raw);
}
