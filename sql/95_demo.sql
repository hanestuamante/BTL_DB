/* =====================================================================
   95_demo.sql — T39 (Hoàng Đình Vĩnh Khanh)
   Kịch bản demo khi báo cáo BTL2, xếp theo mục chấm điểm (1.1 → 2.4).
   Cách dùng: dựng DB sạch (file 11 → 40, KHÔNG chạy file 90), mở file này trong
   SSMS / VS Code MSSQL, bôi đen từng đoạn rồi chạy.
   - Đoạn có thay đổi dữ liệu đều bọc BEGIN TRAN … ROLLBACK: chạy lại bao nhiêu lần cũng ra cùng kết quả.
   - Ca lỗi bọc TRY/CATCH, kết quả hiện thành bảng (MaLoi, ThongBao).
   Số liệu trong chú thích là trên DB sạch.
   ===================================================================== */
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
GO

/* =====================================================================
   1.1 – 1.2  BẢNG, RÀNG BUỘC, DỮ LIỆU MẪU
   ===================================================================== */
-- 22 bảng, số dòng mỗi bảng (đều ≥ 5)
SELECT t.name AS Bang, SUM(p.rows) AS SoDong
FROM sys.tables t
JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
GROUP BY t.name
ORDER BY t.name;
GO
-- Ràng buộc CHECK khai báo trong bảng (không dùng trigger): tồn kho không âm (RB3)
BEGIN TRY
    UPDATE dbo.BIEN_THE_SAN_PHAM SET TonKhoRieng = -1 WHERE MaSanPham = 1 AND MaBienTheNoiBo = 'DEN-M';
END TRY
BEGIN CATCH
    SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao;   -- 547: vi phạm CK_BIEN_THE_TonKho
END CATCH;
GO
-- Total specialization: không chèn thẳng người dùng mà không có vai trò (Hưng, 50223)
BEGIN TRY
    INSERT dbo.NGUOI_DUNG (MaNguoiDung, TenDangNhap, MatKhauBam, Ho, Ten, Email, NgaySinh)
    VALUES (999, 'demo', 'x', N'Thử', N'Demo', 'demo@example.com', '2000-01-01');
END TRY
BEGIN CATCH
    SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao;
END CATCH;
GO

/* =====================================================================
   2.1  THỦ TỤC THÊM / SỬA / XÓA trên BIEN_THE_SAN_PHAM (Đại)
   ===================================================================== */
-- Thêm thành công: mã nhập chữ thường được chuẩn hóa thành DEN-75
BEGIN TRAN;
    EXEC dbo.sp_ThemBienThe @MaSanPham = 12, @MaBienTheNoiBo = 'den-75', @MauSac = N'Đen',
         @KichCo = N'75 phím', @TonKhoRieng = 10, @GiaBanRieng = 700000;
ROLLBACK;
GO
-- Thêm lỗi: trùng khóa (1, DEN-M) → 50012
BEGIN TRY
    EXEC dbo.sp_ThemBienThe 1, 'DEN-M', N'Hồng', N'XL', 10, 199000;
END TRY
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
GO
-- Thêm lỗi: giá ngoài 50%–200% giá niêm yết → 50011
BEGIN TRY
    EXEC dbo.sp_ThemBienThe 12, 'DEN-75', N'Đen', N'75 phím', 10, 2000000;
END TRY
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
GO
-- Thêm lỗi: mã sai định dạng → 50004
BEGIN TRY
    EXEC dbo.sp_ThemBienThe 12, 'DEN 75', N'Đen', N'75 phím', 10, 700000;   -- có khoảng trắng
END TRY
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
GO
-- Sửa thành công: đổi giá, tồn kho của biến thể đã có trong đơn (đơn cũ giữ đơn giá đã chốt)
BEGIN TRAN;
    EXEC dbo.sp_SuaBienThe 1, 'DEN-M', N'Đen', N'M', 45, 209000;
ROLLBACK;
GO
-- Sửa lỗi: đổi màu biến thể đã có trong đơn → 50022 (bảo toàn lịch sử)
BEGIN TRY
    EXEC dbo.sp_SuaBienThe 1, 'DEN-M', N'Đỏ', N'M', 50, 199000;
END TRY
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
GO
-- Xóa thành công: biến thể chưa có trong đơn / giỏ, sản phẩm còn biến thể khác
BEGIN TRAN;
    EXEC dbo.sp_XoaBienThe 12, 'TRANG-75';
    SELECT MaSanPham, MaBienTheNoiBo FROM dbo.BIEN_THE_SAN_PHAM WHERE MaSanPham = 12;   -- còn XAM-75
ROLLBACK;
GO
-- Xóa lỗi: đã có trong đơn (50031) / đang trong giỏ (50032)
BEGIN TRY EXEC dbo.sp_XoaBienThe 1, 'DEN-M'; END TRY
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
BEGIN TRY EXEC dbo.sp_XoaBienThe 10, 'KEM-S'; END TRY
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
GO
-- Xóa lỗi: biến thể cuối cùng của sản phẩm → 50033
BEGIN TRAN;
    EXEC dbo.sp_XoaBienThe 12, 'TRANG-75';
    BEGIN TRY EXEC dbo.sp_XoaBienThe 12, 'XAM-75'; END TRY
    BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;   -- sp_XoaBienThe đã tự ROLLBACK khi lỗi
GO

/* =====================================================================
   2.2.1  TRIGGER RÀNG BUỘC NGHIỆP VỤ: trg_DanhGia_KiemTraQuyen (Đại)
   RB1: chỉ đánh giá được dòng của đơn ĐÃ GIAO, sau thời điểm giao.
   DML có thể vi phạm: INSERT / UPDATE DANH_GIA.
   ===================================================================== */
-- Đơn 5 đang DANG_GIAO → đánh giá bị chặn (50160)
SELECT MaDonHang, TrangThaiDon FROM dbo.DON_HANG WHERE MaDonHang = 5;
BEGIN TRY
    INSERT dbo.DANH_GIA (SoSao, NoiDungBinhLuan, MaDonHang, SoThuTuDong) VALUES (5, N'Áo đẹp', 5, 1);
END TRY
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
GO
-- Giao đơn 5 xong thì đánh giá được
BEGIN TRAN;
    EXEC dbo.sp_CapNhatTrangThaiDon @MaDonHang = 5, @TrangThaiMoi = 'DA_GIAO',
         @NguonThaoTac = 'NhanVien', @MaNhanVien = 'NV01', @GhiChu = N'Demo giao hàng';
    INSERT dbo.DANH_GIA (SoSao, NoiDungBinhLuan, ThoiGianDanhGia, MaDonHang, SoThuTuDong)
    VALUES (5, N'Áo đẹp', DATEADD(MINUTE, 1, dbo.fn_ThoiDiemVN()), 5, 1);
    SELECT MaDanhGia, SoSao, NoiDungBinhLuan, MaDonHang, SoThuTuDong FROM dbo.DANH_GIA WHERE MaDonHang = 5;   -- MaDanhGia tăng mỗi lần chạy: ROLLBACK không trả lại số IDENTITY
ROLLBACK;
GO

/* =====================================================================
   2.2.2  TRIGGER THUỘC TÍNH DẪN XUẤT: SAN_PHAM.TongSoLuongDaBan (Hưng)
   = Σ SoLuongMua của các dòng thuộc đơn DA_GIAO.
   DML làm thay đổi: UPDATE DON_HANG.TrangThaiDon (vào / ra DA_GIAO),
   INSERT / UPDATE / DELETE CHI_TIET_DON_HANG.
   ===================================================================== */
-- Đơn 5 (1 × áo khoác, sản phẩm 4) chuyển sang DA_GIAO: TongSoLuongDaBan 0 → 1
BEGIN TRAN;
    SELECT N'Trước' AS Luc, MaSanPham, TenSanPham, TongSoLuongDaBan FROM dbo.SAN_PHAM WHERE MaSanPham = 4;
    EXEC dbo.sp_CapNhatTrangThaiDon 5, 'DA_GIAO', 'NhanVien', 'NV01', N'Demo trigger dẫn xuất';
    SELECT N'Sau' AS Luc, MaSanPham, TenSanPham, TongSoLuongDaBan FROM dbo.SAN_PHAM WHERE MaSanPham = 4;
ROLLBACK;
GO
-- Giá trị lưu luôn bằng giá trị tính lại từ đơn đã giao
SELECT sp.MaSanPham, sp.TongSoLuongDaBan AS GiaTriLuu,
       ISNULL(SUM(CASE WHEN d.TrangThaiDon = 'DA_GIAO' THEN ct.SoLuongMua END), 0) AS GiaTriTinhLai
FROM dbo.SAN_PHAM sp
LEFT JOIN dbo.CHI_TIET_DON_HANG ct ON ct.MaSanPham = sp.MaSanPham
LEFT JOIN dbo.DON_HANG d ON d.MaDonHang = ct.MaDonHang
GROUP BY sp.MaSanPham, sp.TongSoLuongDaBan
ORDER BY sp.MaSanPham;
GO
-- Ghi tay giá trị sai bị chặn (50250)
BEGIN TRY
    UPDATE dbo.SAN_PHAM SET TongSoLuongDaBan = 999 WHERE MaSanPham = 1;
END TRY
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
GO

/* =====================================================================
   2.3  THỦ TỤC TRUY VẤN
   ===================================================================== */
-- Q1 sp_TimBienThe (Khanh): ≥ 2 bảng, WHERE + ORDER BY, lấy từ bảng của câu 2.1
EXEC dbo.sp_TimBienThe @TuKhoa = N'áo', @SapXep = 'GIA_GIAM';                     -- 4 dòng
EXEC dbo.sp_TimBienThe @MaDanhMuc = 1, @ChiConHang = 1, @SapXep = 'TON_KHO_GIAM';       -- Thời trang + danh mục con
EXEC dbo.sp_TimBienThe @MaThuongHieu = 5, @GiaMin = 100000, @GiaMax = 200000;      -- 2 dòng cáp sạc
GO
BEGIN TRY EXEC dbo.sp_TimBienThe @GiaMin = 500000, @GiaMax = 100000; END TRY        -- 50602
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
GO
-- Q2 sp_ThongKeBanTheoSanPham (Bằng): aggregate, GROUP BY, HAVING, WHERE, ORDER BY
EXEC dbo.sp_ThongKeBanTheoSanPham @TuNgay = '2026-01-01', @DenNgay = '2026-11-18'; -- 4 sản phẩm, 3.094.000đ
EXEC dbo.sp_ThongKeBanTheoSanPham @SoLuongToiThieu = 2;                            -- HAVING bỏ SP3, SP5 (bán 1)
GO
BEGIN TRY EXEC dbo.sp_ThongKeBanTheoSanPham @TuNgay = '2026-12-31', @DenNgay = '2026-01-01'; END TRY -- 50401
BEGIN CATCH SELECT ERROR_NUMBER() AS MaLoi, ERROR_MESSAGE() AS ThongBao; END CATCH;
GO

/* =====================================================================
   2.4  HÀM (có IF, LOOP, CURSOR, truy vấn dữ liệu, kiểm tra tham số)
   ===================================================================== */
-- F1 fn_TinhDiemKhaDung (Đại): khớp view vw_DiemKhaDung
SELECT kh.MaNguoiDung AS MaKhachHang, dbo.fn_TinhDiemKhaDung(kh.MaNguoiDung) AS TuHam, v.DiemKhaDung AS TuView
FROM dbo.KHACH_HANG kh
JOIN dbo.vw_DiemKhaDung v ON v.MaKhachHang = kh.MaNguoiDung;                       -- KH1 = 1073
SELECT dbo.fn_TinhDiemKhaDung(NULL) AS ThamSoNull,                                 -- -1
       dbo.fn_TinhDiemKhaDung(5)    AS KhongPhaiKhachHang;                         -- -2 (người dùng 5 là nhân viên)
GO
-- F1 thay đổi theo nghiệp vụ: giao đơn 5 thì khách 3 được cộng điểm mua hàng
BEGIN TRAN;
    SELECT N'Trước' AS Luc, dbo.fn_TinhDiemKhaDung(3) AS DiemKH3;
    EXEC dbo.sp_CapNhatTrangThaiDon 5, 'DA_GIAO', 'NhanVien', 'NV01', N'Demo F1';
    SELECT N'Sau' AS Luc, dbo.fn_TinhDiemKhaDung(3) AS DiemKH3;
ROLLBACK;
GO
-- F2 fn_TinhTongThanhToan (Bằng): T = H − V − U×v + F, khớp vw_TienDonHang
SELECT v.MaDonHang, v.TongTienHang AS H, v.GiamVoucher AS V, v.GiamBangDiem AS [U×v], v.PhiVanChuyen AS F,
       dbo.fn_TinhTongThanhToan(v.MaDonHang) AS TuHam, v.TongThanhToan AS TuView
FROM dbo.vw_TienDonHang v
ORDER BY v.MaDonHang;                                                              -- đơn 4 = 370.000đ
SELECT dbo.fn_TinhTongThanhToan(NULL) AS ThamSoNull,                               -- -1
       dbo.fn_TinhTongThanhToan(9999) AS DonKhongTonTai;                           -- -2
GO
