import { assertEquals } from "jsr:@std/assert";
import { canKhoaCung, loiTrungLich, phanLoaiTrong } from "./trung-lich.ts";

const GUNG = { id: "g", name: "Gừng" };
const THOM = { id: "t", name: "Thơm" };
const LAE = { id: "l", name: "Lá É", parent_unit_id: "t" };
const HQ = { id: "h", name: "Húng Quế", parent_unit_id: "t" };
const DS = [GUNG, THOM, LAE, HQ];
const ten = (ds: { name: string }[]) => ds.map((c) => c.name);

Deno.test("căn khóa chung: Thơm ↔ 2 phòng, 2 phòng không khóa nhau, căn độc lập không dính", () => {
  assertEquals(ten(canKhoaCung(THOM, DS)), ["Lá É", "Húng Quế"]);
  assertEquals(ten(canKhoaCung(LAE, DS)), ["Thơm"]);
  assertEquals(ten(canKhoaCung(HQ, DS)), ["Thơm"]);
  assertEquals(canKhoaCung(GUNG, DS), []);
});

Deno.test("/trong: Thơm có khách → Lá É, Húng Quế bị khóa, Gừng vẫn trống", () => {
  const kq = phanLoaiTrong(DS, new Map([["t", [{}]]]));
  assertEquals(ten(kq.trong), ["Gừng"]);
  assertEquals(ten(kq.kin), ["Thơm"]);
  assertEquals(kq.khoa.map((k) => [k.can.name, ten(k.vi)]), [["Lá É", ["Thơm"]], ["Húng Quế", ["Thơm"]]]);
});

Deno.test("/trong: Lá É có khách → Thơm khóa, Húng Quế vẫn trống", () => {
  const kq = phanLoaiTrong(DS, new Map([["l", [{}]]]));
  assertEquals(ten(kq.trong), ["Gừng", "Húng Quế"]);
  assertEquals(ten(kq.kin), ["Lá É"]);
  assertEquals(kq.khoa.map((k) => [k.can.name, ten(k.vi)]), [["Thơm", ["Lá É"]]]);
});

Deno.test("/trong: cả 2 phòng có khách → Thơm khóa vì cả hai", () => {
  const kq = phanLoaiTrong(DS, new Map([["l", [{}]], ["h", [{}]]]));
  assertEquals(ten(kq.kin), ["Lá É", "Húng Quế"]);
  assertEquals(kq.khoa.map((k) => [k.can.name, ten(k.vi)]), [["Thơm", ["Lá É", "Húng Quế"]]]);
});

Deno.test("lời báo trùng lịch: dùng lời database khi trùng căn liên quan, còn lại lời mặc định", () => {
  assertEquals(
    loiTrungLich({ message: "Trùng lịch: Thơm đã có khách 17/12/2026 → 28/12/2026 (Lá É nằm trong Thơm)." }, "mặc định"),
    "❌ Trùng lịch: Thơm đã có khách 17/12/2026 → 28/12/2026 (Lá É nằm trong Thơm).",
  );
  assertEquals(loiTrungLich({ message: 'conflicting key value violates exclusion constraint "bookings_khong_trung_lich"' }, "mặc định"), "mặc định");
  assertEquals(loiTrungLich({}, "mặc định"), "mặc định");
});
