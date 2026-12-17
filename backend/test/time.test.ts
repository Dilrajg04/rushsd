import { describe, expect, it } from "vitest";
import { addDays, serviceDayStart, weekday } from "../src/time";

describe("time helpers", () => {
  it("service day starts at midnight PST on a normal day", () => {
    expect(serviceDayStart("20261216")).toBe(Date.UTC(2026, 11, 16, 8) / 1000);
  });

  it("fall-back day: noon minus 12 h is 11 pm the previous evening, not midnight", () => {
    const noonPst = Date.UTC(2026, 10, 1, 20) / 1000; // 12:00 PST = 20:00 UTC
    expect(serviceDayStart("20261101")).toBe(noonPst - 12 * 3600);
    expect(serviceDayStart("20261101")).not.toBe(Date.UTC(2026, 10, 1, 7) / 1000); // local midnight (PDT)
  });

  it("spring-forward day: noon minus 12 h is 1 am local", () => {
    const noonPdt = Date.UTC(2027, 2, 14, 19) / 1000; // 12:00 PDT = 19:00 UTC
    expect(serviceDayStart("20270314")).toBe(noonPdt - 12 * 3600);
  });

  it("adds days across month and year boundaries", () => {
    expect(addDays("20261231", 1)).toBe("20270101");
    expect(addDays("20270301", -1)).toBe("20270228");
  });

  it("weekday is Monday = 0", () => {
    expect(weekday("20261214")).toBe(0); // Monday
    expect(weekday("20261220")).toBe(6); // Sunday
  });
});
