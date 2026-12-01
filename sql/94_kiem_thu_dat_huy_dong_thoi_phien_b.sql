/* =====================================================================
   94_kiem_thu_dat_huy_dong_thoi_phien_b.sql — T38: ĐẶT và HỦY đơn cùng lúc (phiên B, đặt đơn)
   Chạy trong lúc 93_kiem_thu_dat_huy_dong_thoi_phien_a.sql đang dừng (xem hướng dẫn ở file 93).
   Kỳ vọng: B bị chờ đến khi A xong rồi đặt được đơn (1, DEN-L) cho KH1, không lỗi 1205.
   B ROLLBACK ở cuối nên không để lại đơn mới.
   ===================================================================== */
SET NOCOUNT ON;
DECLARE @id INT, @BatDau DATETIME2(3) = SYSDATETIME();
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC dbo.sp_TaoDonHang
         @MaKhachHang = 1, @MaDiaChi = 1, @MaPhuongThucVC = 2, @MaPhuongThucTT = 1,
         @DanhSachMuc = N'[{"MaSanPham":1,"MaBienTheNoiBo":"DEN-L","SoLuong":1}]',
         @MaDonHang = @id OUTPUT;
    ROLLBACK TRANSACTION;
    PRINT CONCAT(N'PASS [B] Bị chờ ', DATEDIFF(SECOND, @BatDau, SYSDATETIME()),
                 N' giây rồi đặt được đơn ', @id, N', không bị deadlock; đã rollback.');
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT CONCAT(N'FAIL [B] ', ERROR_NUMBER(), N' — ', ERROR_MESSAGE());
END CATCH;
GO
