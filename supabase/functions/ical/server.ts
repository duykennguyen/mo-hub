// Xử lý request GET link iCal. Tách khỏi index.ts để test được mà không cần database.
import { dungIcs, type NgayBan } from "./ics.ts";

// Trả null khi token không khớp căn nào.
export type TimLich = (token: string) => Promise<NgayBan[] | null>;

const TOKEN = /^[0-9a-f]{64}$/;

// Nhận cả .../ical?t=<token> lẫn .../ical/<token>.ics (một số sàn đòi link kết thúc bằng .ics)
export function layToken(url: URL): string | null {
  const q = url.searchParams.get("t");
  if (q !== null) return TOKEN.test(q) ? q : null;
  const m = url.pathname.match(/\/([0-9a-f]{64})(?:\.ics)?$/);
  return m ? m[1] : null;
}

const chu = (noiDung: string, status: number) =>
  new Response(noiDung, {
    status,
    headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
  });

export function taoXuLy(timLich: TimLich, bayGio = () => new Date()) {
  return async (req: Request): Promise<Response> => {
    if (req.method !== "GET" && req.method !== "HEAD") return chu("Sai phương thức", 405);

    const token = layToken(new URL(req.url));
    if (!token) return chu("Không tìm thấy lịch", 404);

    let ds: NgayBan[] | null;
    try {
      ds = await timLich(token);
    } catch (e) {
      // Không ghi token ra nhật ký: token chính là chìa khóa của link
      console.error("ical: lỗi đọc lịch", (e as Error).message);
      return chu("Lỗi máy chủ, thử lại sau", 500);
    }
    if (!ds) return chu("Không tìm thấy lịch", 404);

    return new Response(req.method === "HEAD" ? null : dungIcs(ds, bayGio()), {
      status: 200,
      headers: {
        "Content-Type": "text/calendar; charset=utf-8",
        "Content-Disposition": 'inline; filename="mo-house.ics"',
        "Cache-Control": "no-cache",
        "X-Robots-Tag": "noindex",
      },
    });
  };
}
