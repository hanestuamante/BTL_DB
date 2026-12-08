/* =====================================================================
   26_khoa_du_lieu_don_hang.sql — Khưu Huỳnh Gia Hưng (sửa theo rà soát báo cáo BTL2, 07/12/2026)
   Dữ liệu chốt lúc đặt đơn không được sửa về sau. RB3, RB5, RB6, RB11, RB17 được kiểm khi đơn
   được tạo (sp_TaoDonHang, trg_ApDungKhuyenMai_KiemTra); nếu sau đó sửa được chi tiết đơn, voucher
   hay điểm sử dụng thì các ràng buộc này bị phá mà không ai kiểm lại. Ví dụ đã chạy thử trước khi
   có file này:
     - UPDATE CHI_TIET_DON_HANG giảm đơn giá của đơn 3 đã giao ⇒ điểm của khách 3 thành −115;
     - UPDATE DON_HANG SET DiemSuDung = 5000 ⇒ điểm của khách 6 thành −5000;
     - thêm dòng nhật ký DA_GIAO thứ hai cho đơn 1 ⇒ mốc giao (RB1) bị đẩy ra sau đánh giá đã có.

     trg_ChiTietDonHang_KhongSuaXoa   chặn UPDATE, DELETE CHI_TIET_DON_HANG (50260)
     trg_ApDungKhuyenMai_KhongSuaXoa  chặn UPDATE, DELETE AP_DUNG_KHUYEN_MAI (50261)
     trg_DonHang_KhongSuaDuLieuChot   chặn sửa DiemSuDung, MaKhachHang, MaChinhSachDiemChot,
                                      NgayDatHang của đơn đã tạo (50262)
     UX_NHAT_KY_MotMocGiao            mỗi đơn có tối đa một dòng nhật ký chuyển sang DA_GIAO

   Không chặn INSERT: sp_TaoDonHang và dữ liệu mẫu (file 40) đều ghi đơn bằng INSERT. Đơn mới chỉ
   được tạo qua sp_TaoDonHang; khi triển khai, tài khoản ứng dụng chỉ được EXECUTE các thủ tục.
   Đơn hàng không bao giờ bị xóa (nhật ký chỉ được thêm, khóa ngoại từ nhật ký chặn xóa đơn),
   nên chi tiết đơn và voucher áp dụng cũng không cần xóa.
   Trigger T25 (25_trigger_dan_xuat.sql) vẫn xử lý UPDATE, DELETE chi tiết đơn để đúng nếu sau này
   bỏ lớp chặn này; kiểm thử T25 tạm tắt trigger chặn trong giao dịch rồi ROLLBACK.
   Chạy SAU 13, 21, 25; TRƯỚC 40 (dữ liệu mẫu chỉ INSERT nên không bị chặn).
   Ghi vào NHAT_KY_XU_LY_DON (có index lọc) cần QUOTED_IDENTIFIER ON: chạy sqlcmd với cờ -I.
   ===================================================================== */
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
GO

CREATE OR ALTER TRIGGER dbo.trg_ChiTietDonHang_KhongSuaXoa
ON dbo.CHI_TIET_DON_HANG
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    DECLARE @Loi NVARCHAR(400);
    SELECT TOP (1) @Loi = CONCAT(N'Không được sửa hoặc xóa chi tiết đơn ', MaDonHang,
                                 N': số lượng, đơn giá và biến thể được chốt lúc đặt đơn (điểm, voucher và tồn kho đã tính theo các giá trị này).')
    FROM deleted
    ORDER BY MaDonHang, SoThuTuDong;
    SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
    THROW 50260, @Loi, 1;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_ApDungKhuyenMai_KhongSuaXoa
ON dbo.AP_DUNG_KHUYEN_MAI
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM deleted) RETURN;
    DECLARE @Loi NVARCHAR(400);
    SELECT TOP (1) @Loi = CONCAT(N'Không được sửa hoặc xóa voucher "', MaVoucher, N'" đã áp dụng cho đơn ', MaDonHang,
                                 N': tiền giảm được chốt lúc đặt đơn.')
    FROM deleted
    ORDER BY MaDonHang, MaVoucher;
    SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
    THROW 50261, @Loi, 1;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_DonHang_KhongSuaDuLieuChot
ON dbo.DON_HANG
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT (UPDATE(DiemSuDung) OR UPDATE(MaKhachHang) OR UPDATE(MaChinhSachDiemChot) OR UPDATE(NgayDatHang)) RETURN;
    DECLARE @Loi NVARCHAR(400);
    SELECT TOP (1) @Loi = CONCAT(N'Không được sửa đơn ', i.MaDonHang,
                                 N': điểm sử dụng, khách đặt, chính sách điểm và ngày đặt được chốt lúc đặt đơn.')
    FROM inserted i
    JOIN deleted d ON d.MaDonHang = i.MaDonHang
    WHERE i.DiemSuDung <> d.DiemSuDung
       OR i.MaKhachHang <> d.MaKhachHang
       OR i.MaChinhSachDiemChot <> d.MaChinhSachDiemChot
       OR i.NgayDatHang <> d.NgayDatHang
    ORDER BY i.MaDonHang;
    IF @Loi IS NOT NULL
    BEGIN
        SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
        THROW 50262, @Loi, 1;
    END;
END;
GO

/* RB1 lấy mốc giao = thời điểm của dòng nhật ký chuyển sang DA_GIAO. DA_GIAO là trạng thái cuối,
   nên mỗi đơn chỉ vào DA_GIAO một lần; dòng thứ hai là dữ liệu sai và sẽ đẩy mốc giao đi chỗ khác. */
DROP INDEX IF EXISTS UX_NHAT_KY_MotMocGiao ON dbo.NHAT_KY_XU_LY_DON;
CREATE UNIQUE INDEX UX_NHAT_KY_MotMocGiao ON dbo.NHAT_KY_XU_LY_DON (MaDonHang) WHERE TrangThaiSau = 'DA_GIAO';
GO
PRINT N'26: Đã tạo 3 trigger khóa dữ liệu chốt của đơn và chỉ mục một mốc giao mỗi đơn.';
GO
