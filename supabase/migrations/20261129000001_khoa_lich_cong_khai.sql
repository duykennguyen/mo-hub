-- =====================================================================
-- TẠM KHÓA LỊCH CÔNG KHAI
--
-- Chủ dự án quyết định 29/11/2026: không cho khách hay sale xem lịch trống
-- qua link Mô House Calendar nữa. Chỉ thành viên đã được duyệt mới xem lịch
-- (họ đọc bảng gốc qua RLS, không dùng view này).
--
-- Khóa ở database chứ không chỉ ẩn trên giao diện (quyết định D6): khóa
-- publishable nằm công khai trong config.js, nên chỉ ẩn màn hình thì ai cũng
-- gọi thẳng API đọc được tên khách và ngày bận.
--
-- Chỉ khóa public_availability (ngày bận + tên khách). public_properties và
-- public_units không có dữ liệu đặt phòng, để nguyên cho web Mô House sau này.
--
-- MỞ LẠI: tạo migration mới với dòng
--   grant select on public.public_availability to anon, authenticated;
-- rồi đặt LICH_CONG_KHAI: true trong mo-house-calendar/web/config.js.
-- =====================================================================

revoke select on public.public_availability from anon, authenticated;
