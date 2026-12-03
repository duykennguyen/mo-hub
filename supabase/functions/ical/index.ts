// Edge Function `ical`: lịch bận từng căn dạng .ics để Airbnb / Booking tự chặn ngày.
// Không cần đăng nhập — token trong link là chìa khóa. Deploy với --no-verify-jwt.
// Hồ sơ: MO-HOUSE-CALENDAR.md (repo tài liệu riêng).
import { createClient } from "npm:@supabase/supabase-js@2";
import { taoXuLy } from "./server.ts";
import type { NgayBan } from "./ics.ts";

const env = (k: string) => Deno.env.get(k) ?? "";
const KHONG_LUU = { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } };
// Service role CHỈ dùng để gọi ical_lich_ban: hàm tự giới hạn, chỉ trả ngày bận của căn khớp token.
const may = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), KHONG_LUU);

Deno.serve(taoXuLy(async (token) => {
  const { data, error } = await may.rpc("ical_lich_ban", { p_token: token });
  if (error) throw new Error(error.message);
  return data ? (data.su_kien as NgayBan[]) : null;
}));
