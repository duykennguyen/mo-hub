// Test link iCal theo căn. Chạy: deno test supabase/functions/ical/
import { assert, assertEquals, assertFalse, assertStringIncludes } from "jsr:@std/assert@1";
import { chanLich, dungIcs, TIEU_DE, type NgayBan } from "./ics.ts";
import { layToken, taoXuLy } from "./server.ts";

const BAY_GIO = new Date("2026-12-03T04:05:06.789Z");
const TOKEN = "a".repeat(64);
const nb = (tu: string, den: string, trang_thai = "da_coc", uid = "0123456789abcdef"): NgayBan =>
  ({ uid, tu, den, trang_thai });
const suKien = (ics: string) => ics.split("BEGIN:VEVENT").length - 1;

Deno.test("khoảng ngày: DTSTART = ngày nhận, DTEND = ngày trả phòng, sự kiện cả ngày", () => {
  const ics = dungIcs([nb("2026-12-10", "2026-12-15")], BAY_GIO);
  assertStringIncludes(ics, "DTSTART;VALUE=DATE:20261210\r\n");
  assertStringIncludes(ics, "DTEND;VALUE=DATE:20261215\r\n");
  assertStringIncludes(ics, "DTSTAMP:20261203T040506Z\r\n");
  assertStringIncludes(ics, "UID:0123456789abcdef@mo-house\r\n");
  assertStringIncludes(ics, `SUMMARY:${TIEU_DE}\r\n`);
  assertEquals(suKien(ics), 1);
});

Deno.test("khoảng ngày: booking qua tháng/năm và hai khách nối đuôi nhau giữ đúng ngày", () => {
  const ics = dungIcs([
    nb("2026-12-28", "2027-01-03", "dang_o", "11111111"),
    nb("2027-01-03", "2027-03-03", "giu_cho", "22222222"),
  ], BAY_GIO);
  assertEquals(suKien(ics), 2);
  assertStringIncludes(ics, "DTSTART;VALUE=DATE:20261228\r\nDTEND;VALUE=DATE:20270103\r\n");
  assertStringIncludes(ics, "DTSTART;VALUE=DATE:20270103\r\nDTEND;VALUE=DATE:20270303\r\n");
});

Deno.test("bỏ booking hủy, đã kết thúc, đã xóa và dữ liệu hỏng", () => {
  const ics = dungIcs([
    nb("2026-12-01", "2026-12-05", "huy"),
    nb("2026-12-01", "2026-12-05", "ket_thuc"),
    { ...nb("2026-12-01", "2026-12-05"), deleted_at: "2026-12-02T00:00:00Z" },
    nb("2026-12-05", "2026-12-05"),                     // 0 đêm
    nb("2026-12-09", "2026-12-05"),                     // ngày trả trước ngày nhận
    nb("05/12/2026", "2026-12-09"),                     // sai định dạng ngày
    nb("2026-12-01", "2026-12-05", "da_coc", "Anna\r\nSUMMARY:x"),  // uid lạ, chèn dòng
  ], BAY_GIO);
  assertEquals(suKien(ics), 0);
  assertFalse(ics.includes("Anna"));
  for (const s of ["giu_cho", "da_coc", "dang_o"]) assert(chanLich(nb("2026-12-01", "2026-12-02", s)), s);
});

Deno.test("không lộ dữ liệu khách dù dòng đầu vào có thừa trường", () => {
  const dong = {
    ...nb("2026-12-10", "2026-12-15"),
    guest_name: "Nguyễn Thị Lan", phone: "0905123456", email: "lan@example.com",
    rent_amount: 20000000, deposit_amount: 5000000, channel: "airbnb", broker_name: "chị Hoa",
    note: "Khách hút thuốc, đón sân bay", id: 98765, unit_id: "dd000000-0000-4000-8000-0000000000b1",
  } as unknown as NgayBan;
  const ics = dungIcs([dong], BAY_GIO);
  for (const lo of ["Lan", "0905", "lan@", "20000000", "5000000", "airbnb", "Hoa", "hút thuốc", "98765", "dd000000"]) {
    assertFalse(ics.includes(lo), `lộ "${lo}"`);
  }
  // Chỉ có đúng các dòng cho phép
  const choPhep = /^(BEGIN|END|VERSION|PRODID|CALSCALE|METHOD|X-WR-CALNAME|UID|DTSTAMP|DTSTART;VALUE=DATE|DTEND;VALUE=DATE|SUMMARY|TRANSP):/;
  for (const d of ics.trimEnd().split("\r\n")) assert(choPhep.test(d), `dòng lạ: ${d}`);
});

Deno.test("định dạng: CRLF, mở/đóng VCALENDAR, mỗi dòng ≤ 75 byte, lịch trống vẫn hợp lệ", () => {
  const ics = dungIcs([], BAY_GIO);
  assert(ics.startsWith("BEGIN:VCALENDAR\r\nVERSION:2.0\r\n"));
  assert(ics.endsWith("END:VCALENDAR\r\n"));
  assertEquals(suKien(ics), 0);
  const day = dungIcs([nb("2026-12-10", "2026-12-15")], BAY_GIO);
  assertFalse(/[^\r]\n/.test(day), "có xuống dòng không phải CRLF");
  for (const d of day.split("\r\n")) assert(new TextEncoder().encode(d).length <= 75, d);
});

Deno.test("đọc token từ link: ?t= và /<token>.ics; token sai dạng thì không nhận", () => {
  const goc = "https://x.supabase.co/functions/v1/ical";
  assertEquals(layToken(new URL(`${goc}?t=${TOKEN}`)), TOKEN);
  assertEquals(layToken(new URL(`${goc}/${TOKEN}.ics`)), TOKEN);
  assertEquals(layToken(new URL(`/ical/${TOKEN}`, goc)), TOKEN);
  assertEquals(layToken(new URL(goc)), null);
  assertEquals(layToken(new URL(`${goc}?t=abc`)), null);
  assertEquals(layToken(new URL(`${goc}?t=${"A".repeat(64)}`)), null);
  assertEquals(layToken(new URL(`${goc}/${TOKEN}x.ics`)), null);
});

Deno.test("HTTP: token đúng → 200 text/calendar; thiếu/sai → 404; lỗi database → 500", async () => {
  const goi: string[] = [];
  const xuLy = taoXuLy(async (t) => {
    goi.push(t);
    if (t === "f".repeat(64)) throw new Error("db sập");
    return t === TOKEN ? [nb("2026-12-10", "2026-12-15")] : null;
  }, () => BAY_GIO);
  const goc = "https://x.supabase.co/functions/v1/ical";

  const ok = await xuLy(new Request(`${goc}/${TOKEN}.ics`));
  assertEquals(ok.status, 200);
  assertEquals(ok.headers.get("content-type"), "text/calendar; charset=utf-8");
  assertStringIncludes(await ok.text(), "DTSTART;VALUE=DATE:20261210");

  const thieu = await xuLy(new Request(goc));
  assertEquals(thieu.status, 404);
  await thieu.body?.cancel();
  const sai = await xuLy(new Request(`${goc}?t=${"b".repeat(64)}`));
  assertEquals(sai.status, 404);
  await sai.body?.cancel();
  const sap = await xuLy(new Request(`${goc}?t=${"f".repeat(64)}`));
  assertEquals(sap.status, 500);
  await sap.body?.cancel();
  const post = await xuLy(new Request(`${goc}?t=${TOKEN}`, { method: "POST" }));
  assertEquals(post.status, 405);
  await post.body?.cancel();

  // Link thiếu token không chạm tới database
  assertEquals(goi, [TOKEN, "b".repeat(64), "f".repeat(64)]);
});
