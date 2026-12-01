/* =====================================================================
   93_kiem_thu_dat_huy_dong_thoi_phien_a.sql — T38: ĐẶT và HỦY đơn cùng lúc (phiên A, hủy đơn)
   Bổ sung theo review T21 của Hưng (P1, docs/review-t21.md).
   Mục tiêu: phiên hủy đơn và phiên đặt đơn có chung biến thể không còn deadlock 1205.

   Chuẩn bị: nạp lại DB từ 11 → 40 như cặp 91/92 (đơn 8 của KH2 đang CHO_LAY_HANG, có biến thể (1, DEN-L)).
   Mở HAI cửa sổ truy vấn cùng kết nối tới DB:
     1. Chạy file này ở cửa sổ 1: phiên A hủy đơn 8; một trigger tạm dừng 15 giây NGAY SAU câu UPDATE
        DON_HANG, tức là lúc A đang giữ khóa đơn 8.
     2. Trong 15 giây đó, chạy 94_kiem_thu_dat_huy_dong_thoi_phien_b.sql ở cửa sổ 2: phiên B (KH1, khách
        KHÁC) đặt (1, DEN-L).
   Kỳ vọng: B chờ A rồi đặt được; A hủy xong; không phiên nào nhận lỗi 1205.
   (Trước khi sửa: A giữ khóa đơn rồi xin khóa biến thể, B giữ khóa biến thể rồi đọc DON_HANG để tính
    điểm ⇒ vòng chờ, SQL Server hủy một phiên với lỗi 1205 — kể cả khi hai phiên là hai khách khác nhau.)
   Cả hai phiên đều ROLLBACK ở cuối nên dữ liệu không đổi; trigger tạm được xóa ở cuối file này.
   ===================================================================== */
SET NOCOUNT ON;
GO
CREATE OR ALTER TRIGGER dbo.trg_KiemThu93_DungSauKhiKhoaDon ON dbo.DON_HANG AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    -- Chỉ dừng trong phiên của file 93 (cờ SESSION_CONTEXT), các phiên khác không bị ảnh hưởng.
    IF SESSION_CONTEXT(N'kiem_thu_93') = 1
        WAITFOR DELAY '00:00:15';
END;
GO
EXEC sys.sp_set_session_context @key = N'kiem_thu_93', @value = 1;
DECLARE @BatDau DATETIME2(3) = SYSDATETIME();
PRINT N'[A] Bắt đầu hủy đơn 8, sẽ giữ khóa 15 giây. Hãy chạy phiên B (file 94) ngay bây giờ...';
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_CapNhatTrangThaiDon 8, 'DA_HUY', 'KhachHang', NULL, N'Kiểm thử 93 — sẽ rollback';
    ROLLBACK TRANSACTION;
    PRINT CONCAT(N'PASS [A] Hủy đơn 8 chạy hết (', DATEDIFF(SECOND, @BatDau, SYSDATETIME()),
                 N' giây), không bị deadlock; đã rollback.');
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT(N'FAIL [A] ', ERROR_NUMBER(), N' — ', ERROR_MESSAGE());
END CATCH;
EXEC sys.sp_set_session_context @key = N'kiem_thu_93', @value = NULL;
GO
DROP TRIGGER IF EXISTS dbo.trg_KiemThu93_DungSauKhiKhoaDon;
DECLARE @TrangThai8 VARCHAR(20) = (SELECT TrangThaiDon FROM dbo.DON_HANG WHERE MaDonHang = 8);
PRINT CONCAT(N'[A] Đơn 8 sau kiểm thử: ', @TrangThai8, N' (kỳ vọng CHO_LAY_HANG)');
GO
