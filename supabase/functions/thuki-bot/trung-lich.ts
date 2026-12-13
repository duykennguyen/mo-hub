// Phòng nằm trong căn (Lá É, Húng Quế nằm trong Thơm) — khóa lịch chéo.
// Căn chứa có khách thì các phòng khóa; một phòng có khách thì căn chứa khóa;
// các phòng cùng căn KHÔNG khóa nhau. Database chặn thật (trigger, mã 23P01,
// migration 20261213000001); ở đây chỉ để /trong trả lời đúng và lời báo rõ ràng.

export type CanLienQuan = { id: string; name: string; parent_unit_id?: string | null };

/** Các căn khóa chung với căn này: căn chứa nó, và các phòng nằm trong nó. */
export function canKhoaCung<T extends CanLienQuan>(can: T, ds: T[]): T[] {
  return ds.filter((x) =>
    x.id !== can.id &&
    (x.id === can.parent_unit_id || (!!x.parent_unit_id && x.parent_unit_id === can.id))
  );
}

/** Chia căn cho /trong: còn trống · có khách · bị khóa vì căn liên quan có khách. */
export function phanLoaiTrong<T extends CanLienQuan>(cans: T[], banTheoCan: Map<string, unknown[]>) {
  const trong: T[] = [], kin: T[] = [];
  const khoa: { can: T; vi: T[] }[] = [];
  for (const c of cans) {
    if (banTheoCan.has(c.id)) { kin.push(c); continue; }
    const vi = canKhoaCung(c, cans).filter((x) => banTheoCan.has(x.id));
    if (vi.length) khoa.push({ can: c, vi });
    else trong.push(c);
  }
  return { trong, kin, khoa };
}

/** Lời báo khi database trả 23P01. Trùng với căn liên quan thì database đã nói rõ căn nào, ngày nào. */
export function loiTrungLich(error: { message?: string }, macDinh: string): string {
  return error.message?.startsWith("Trùng lịch") ? `❌ ${error.message}` : macDinh;
}
