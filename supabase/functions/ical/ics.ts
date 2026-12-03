// Dựng file lịch .ics (RFC 5545) từ ngày bận của MỘT căn, cho Airbnb / Booking đọc.
// Cố ý chỉ nhận ngày: không có chỗ nào để đưa tên khách, SĐT, tiền, kênh hay ghi chú.

export type NgayBan = {
  uid: string;          // mã sự kiện ổn định, database băm sẵn
  tu: string;           // YYYY-MM-DD, ngày nhận phòng
  den: string;          // YYYY-MM-DD, ngày trả phòng (không tính đêm đó) — quy ước [tu, den)
  trang_thai: string;
  deleted_at?: string | null;
};

// Booking còn chiếm chỗ. Hủy (huy) và đã kết thúc (ket_thuc) thì trả lại ngày trống.
export const TRANG_THAI_CHAN = ["giu_cho", "da_coc", "dang_o"];
export const TIEU_DE = "Mô House – đã đặt";

const NGAY = /^\d{4}-\d{2}-\d{2}$/;
const UID = /^[0-9a-f]{8,64}$/;

export function chanLich(b: NgayBan): boolean {
  return UID.test(b.uid ?? "") && NGAY.test(b.tu ?? "") && NGAY.test(b.den ?? "")
    && b.den > b.tu && TRANG_THAI_CHAN.includes(b.trang_thai) && !b.deleted_at;
}

const ngayIcs = (d: string) => d.replaceAll("-", "");
// 2026-12-03T04:05:06.789Z → 20261203T040506Z
const mocUtc = (t: Date) => t.toISOString().replace(/[-:]/g, "").replace(/\.\d+/, "");

export function dungIcs(ds: NgayBan[], bayGio = new Date()): string {
  const dong = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//Mo Di Phe//Mo House Calendar//VI",
    "CALSCALE:GREGORIAN",
    "METHOD:PUBLISH",
    "X-WR-CALNAME:Mô House",
  ];
  const moc = mocUtc(bayGio);
  for (const b of ds) {
    if (!chanLich(b)) continue;
    dong.push(
      "BEGIN:VEVENT",
      `UID:${b.uid}@mo-house`,
      `DTSTAMP:${moc}`,
      `DTSTART;VALUE=DATE:${ngayIcs(b.tu)}`,
      `DTEND;VALUE=DATE:${ngayIcs(b.den)}`,
      `SUMMARY:${TIEU_DE}`,
      "TRANSP:OPAQUE",
      "END:VEVENT",
    );
  }
  dong.push("END:VCALENDAR");
  return dong.join("\r\n") + "\r\n";
}
