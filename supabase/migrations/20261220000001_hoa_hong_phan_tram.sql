-- =====================================================================
-- Hoa hồng ghi theo phần trăm (20/12/2026)
-- Form booking cho ghi hoa hồng bằng số tiền hoặc bằng % tổng tiền phòng.
-- `commission_amount` vẫn là số tiền thật, mọi báo cáo chỉ đọc cột đó;
-- cột mới chỉ để nhớ mức % đã chọn. null = ghi bằng số tiền.
-- =====================================================================
alter table public.bookings
  add column commission_percent numeric(5,2)
  constraint bookings_hoa_hong_phan_tram check (commission_percent between 0 and 100);

comment on column public.bookings.commission_percent is
  'Mức hoa hồng % tính trên tổng tiền phòng; số tiền đã tính nằm ở commission_amount. null = nhập thẳng số tiền.';
