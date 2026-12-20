-- =====================================================================
-- Đính kèm file ngay trên form booking (20/12/2026)
-- Kho riêng tư 'chung-tu-khach' nhận thêm Word, Excel và ảnh HEIF.
-- Quyền xem / thêm / xóa, giới hạn 10 MB và luật tự xóa giữ nguyên.
-- =====================================================================
update storage.buckets
   set allowed_mime_types = array[
     'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif', 'application/pdf',
     'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
     'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet']
 where id = 'chung-tu-khach';
