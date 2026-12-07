/* =====================================================================
   90_kiem_thu_crud_q1.sql — T36 (Hoàng Đình Vĩnh Khanh)
   Kiểm thử độc lập 3 thủ tục CRUD biến thể (sp_ThemBienThe, sp_SuaBienThe, sp_XoaBienThe)
   và Q1 sp_TimBienThe trên dữ liệu mẫu.
   Mọi ca thay đổi dữ liệu chạy trong giao dịch rồi ROLLBACK: file này không để lại thay đổi
   (file chạy trước 90_kiem_thu_dan_xuat_nghiep_vu.sql và 90_kiem_thu_don_hang_diem.sql).
   Có ca FAIL thì THROW 50799.
   ===================================================================== */
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
GO

DROP TABLE IF EXISTS #KQ;
CREATE TABLE #KQ (STT INT IDENTITY(1,1), Ma VARCHAR(10), Dat BIT, MoTa NVARCHAR(200), ChiTiet NVARCHAR(2000));
DROP TABLE IF EXISTS #Q1;
CREATE TABLE #Q1 (STT INT IDENTITY(1,1), MaSanPham INT, MaBienTheNoiBo VARCHAR(20), TenSanPham NVARCHAR(200),
                  TenDanhMuc NVARCHAR(100), TenThuongHieu NVARCHAR(100), MauSac NVARCHAR(50), KichCo NVARCHAR(20),
                  GiaBanRieng DECIMAL(14,2), TonKhoRieng INT);
-- Mốc để ca Z01 kiểm tra file không để lại thay đổi trên bảng biến thể
DROP TABLE IF EXISTS #Moc;
SELECT COUNT(*) AS SoDong, CHECKSUM_AGG(CHECKSUM(*)) AS TongKiem INTO #Moc FROM dbo.BIEN_THE_SAN_PHAM;
GO
DROP PROCEDURE IF EXISTS #Ghi;
GO
CREATE PROCEDURE #Ghi @Ma VARCHAR(10), @MoTa NVARCHAR(200), @Dat BIT, @ChiTiet NVARCHAR(2000)
AS
BEGIN
    SET NOCOUNT ON;
    INSERT #KQ (Ma, Dat, MoTa, ChiTiet) VALUES (@Ma, ISNULL(@Dat, 0), @MoTa, @ChiTiet);
    PRINT CONCAT(CASE WHEN @Dat = 1 THEN N'PASS' ELSE N'FAIL' END, N' [', @Ma, N'] ', @MoTa, N' — ', @ChiTiet);
END;
GO
/* Ca lỗi: chạy @Sql trong giao dịch rồi ROLLBACK; đạt khi đúng mã lỗi và thông báo không rỗng. */
DROP PROCEDURE IF EXISTS #CaLoi;
GO
CREATE PROCEDURE #CaLoi @Ma VARCHAR(10), @MoTa NVARCHAR(200), @MaLoiKyVong INT, @Sql NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @So INT = 0, @ThongBao NVARCHAR(2000) = NULL;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC sys.sp_executesql @Sql;
        ROLLBACK TRANSACTION;
    END TRY
    BEGIN CATCH
        SELECT @So = ERROR_NUMBER(), @ThongBao = ERROR_MESSAGE();
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;   -- sp_XoaBienThe có thể đã tự ROLLBACK
    END CATCH;
    DECLARE @Dat BIT = IIF(@So = @MaLoiKyVong AND LEN(@ThongBao) > 0, 1, 0);
    DECLARE @ChiTiet NVARCHAR(2000) = CONCAT(N'Kỳ vọng lỗi ', @MaLoiKyVong, N', thực tế: ',
                                             IIF(@So = 0, N'không lỗi', CONCAT(@So, N' — ', @ThongBao)));
    EXEC #Ghi @Ma, @MoTa, @Dat, @ChiTiet;
END;
GO

/* =====================================================================
   A. Q1 — sp_TimBienThe
   Số kỳ vọng tính bằng truy vấn độc lập trên dữ liệu hiện có, để file vẫn đúng khi dữ liệu mẫu mở rộng.
   ===================================================================== */
DECLARE @Dat BIT, @ThucTe INT, @KyVong INT, @ChiTiet NVARCHAR(2000);

-- Q01: tên cột của result set đúng hợp đồng với ứng dụng (app/README.md)
SELECT @ThucTe = COUNT(*)
FROM sys.dm_exec_describe_first_result_set_for_object(OBJECT_ID('dbo.sp_TimBienThe'), 0) AS c
JOIN (VALUES (1,'MaSanPham'),(2,'MaBienTheNoiBo'),(3,'TenSanPham'),(4,'TenDanhMuc'),(5,'TenThuongHieu'),
             (6,'MauSac'),(7,'KichCo'),(8,'GiaBanRieng'),(9,'TonKhoRieng')) AS k(ThuTu, Ten)
  ON k.ThuTu = c.column_ordinal AND k.Ten = c.name;
SELECT @KyVong = COUNT(*) FROM sys.dm_exec_describe_first_result_set_for_object(OBJECT_ID('dbo.sp_TimBienThe'), 0);
SET @Dat = IIF(@ThucTe = 9 AND @KyVong = 9, 1, 0);
SET @ChiTiet = CONCAT(N'Số cột khớp tên và thứ tự: ', @ThucTe, N'/9, tổng số cột: ', @KyVong);
EXEC #Ghi 'Q01', N'Result set đúng 9 cột theo hợp đồng', @Dat, @ChiTiet;

-- Q02: không lọc → mọi biến thể
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe;
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM;
SET @Dat = IIF(@ThucTe = @KyVong AND @KyVong > 0, 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng, thực tế ', @ThucTe);
EXEC #Ghi 'Q02', N'Không truyền tham số trả về mọi biến thể', @Dat, @ChiTiet;

-- Q03: từ khóa chữ thường khớp tên sản phẩm có chữ hoa (collation CI)
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @TuKhoa = N'áo';
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM b JOIN dbo.SAN_PHAM s ON s.MaSanPham = b.MaSanPham
WHERE s.TenSanPham LIKE N'%áo%' OR b.MaBienTheNoiBo LIKE N'%áo%';
SET @Dat = IIF(@ThucTe = @KyVong AND @KyVong >= 4
               AND NOT EXISTS (SELECT 1 FROM #Q1 WHERE CHARINDEX(N'áo', TenSanPham) = 0), 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng (Áo thun, Áo khoác), thực tế ', @ThucTe);
EXEC #Ghi 'Q03', N'Từ khóa "áo" tìm theo tên sản phẩm', @Dat, @ChiTiet;

-- Q04: từ khóa khớp mã biến thể
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @TuKhoa = N'xam';
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM b JOIN dbo.SAN_PHAM s ON s.MaSanPham = b.MaSanPham
WHERE s.TenSanPham LIKE N'%xam%' OR b.MaBienTheNoiBo LIKE N'%xam%';
SET @Dat = IIF(@ThucTe = @KyVong AND @KyVong >= 3, 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng (XAM-40, XAM-41, XAM-75), thực tế ', @ThucTe);
EXEC #Ghi 'Q04', N'Từ khóa "xam" tìm theo mã biến thể', @Dat, @ChiTiet;

-- Q05: ký tự % trong từ khóa được tìm theo nghĩa đen, không thành ký tự đại diện
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @TuKhoa = N'%';
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM b JOIN dbo.SAN_PHAM s ON s.MaSanPham = b.MaSanPham
WHERE CHARINDEX(N'%', s.TenSanPham) > 0 OR CHARINDEX('%', b.MaBienTheNoiBo) > 0;
SET @Dat = IIF(@ThucTe = @KyVong, 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng, thực tế ', @ThucTe);
EXEC #Ghi 'Q05', N'Từ khóa "%" không trả về toàn bộ bảng', @Dat, @ChiTiet;

-- Q06: từ khóa toàn khoảng trắng coi như không lọc
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @TuKhoa = N'   ';
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM;
SET @Dat = IIF(@ThucTe = @KyVong, 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng, thực tế ', @ThucTe);
EXEC #Ghi 'Q06', N'Từ khóa chỉ có khoảng trắng bị bỏ qua', @Dat, @ChiTiet;

-- Q07, Q08: lọc danh mục gồm cả danh mục con (1 Thời trang ⊃ 2, 3, 7; 4 Điện tử ⊃ 5, 6, 8)
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @MaDanhMuc = 1;
SELECT @ThucTe = COUNT(*) FROM #Q1;
WITH Cay AS (SELECT MaDanhMuc FROM dbo.DANH_MUC WHERE MaDanhMuc = 1
             UNION ALL SELECT d.MaDanhMuc FROM dbo.DANH_MUC d JOIN Cay c ON d.MaDanhMucCha = c.MaDanhMuc)
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM b JOIN dbo.SAN_PHAM s ON s.MaSanPham = b.MaSanPham
WHERE s.MaDanhMuc IN (SELECT MaDanhMuc FROM Cay);
SET @Dat = IIF(@ThucTe = @KyVong AND @KyVong > 0
               AND NOT EXISTS (SELECT 1 FROM #Q1 WHERE TenDanhMuc = N'Thời trang'), 1, 0);  -- danh mục 1 không có sản phẩm trực tiếp
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng thuộc Áo, Giày dép, Phụ kiện thời trang; thực tế ', @ThucTe);
EXEC #Ghi 'Q07', N'Danh mục gốc "Thời trang" lấy cả danh mục con', @Dat, @ChiTiet;

TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @MaDanhMuc = 5;
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM b JOIN dbo.SAN_PHAM s ON s.MaSanPham = b.MaSanPham
WHERE s.MaDanhMuc = 5;
SET @Dat = IIF(@ThucTe = @KyVong AND @KyVong > 0, 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng, thực tế ', @ThucTe);
EXEC #Ghi 'Q08', N'Danh mục lá "Phụ kiện điện thoại"', @Dat, @ChiTiet;

-- Q09: thương hiệu + khoảng giá (Baseus 100.000–200.000đ: cáp 1m, cáp 2m; ốp lưng 80.000đ bị loại)
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @MaThuongHieu = 5, @GiaMin = 100000, @GiaMax = 200000;
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM b JOIN dbo.SAN_PHAM s ON s.MaSanPham = b.MaSanPham
WHERE s.MaThuongHieu = 5 AND b.GiaBanRieng BETWEEN 100000 AND 200000;
SET @Dat = IIF(@ThucTe = @KyVong AND @KyVong = 2, 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng, thực tế ', @ThucTe);
EXEC #Ghi 'Q09', N'Lọc thương hiệu kết hợp khoảng giá', @Dat, @ChiTiet;

-- Q10: khoảng giá gồm hai đầu mút
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @GiaMin = 199000, @GiaMax = 199000;
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM WHERE GiaBanRieng = 199000;
SET @Dat = IIF(@ThucTe = @KyVong AND @KyVong >= 1, 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng giá đúng 199.000đ, thực tế ', @ThucTe);
EXEC #Ghi 'Q10', N'GiaMin = GiaMax lấy đúng giá biên', @Dat, @ChiTiet;

-- Q11: chỉ còn hàng loại biến thể tồn kho 0; ChiConHang = 0 lấy cả hết hàng
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @ChiConHang = 1;
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM WHERE TonKhoRieng > 0;
SET @Dat = IIF(@ThucTe = @KyVong AND NOT EXISTS (SELECT 1 FROM #Q1 WHERE TonKhoRieng = 0)
               AND EXISTS (SELECT 1 FROM dbo.BIEN_THE_SAN_PHAM WHERE TonKhoRieng = 0), 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng còn hàng, thực tế ', @ThucTe);
EXEC #Ghi 'Q11', N'ChiConHang = 1 bỏ biến thể hết hàng', @Dat, @ChiTiet;

TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @ChiConHang = 0;
SELECT @ThucTe = COUNT(*) FROM #Q1;
SELECT @KyVong = COUNT(*) FROM dbo.BIEN_THE_SAN_PHAM;
SET @Dat = IIF(@ThucTe = @KyVong, 1, 0);
SET @ChiTiet = CONCAT(N'Kỳ vọng ', @KyVong, N' dòng, thực tế ', @ThucTe);
EXEC #Ghi 'Q12', N'ChiConHang = 0 lấy mọi mức tồn kho', @Dat, @ChiTiet;

-- Q13–Q17: thứ tự sắp xếp (không có cặp dòng liền kề nào bị ngược thứ tự)
TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @SapXep = 'GIA_TANG';
SELECT @ThucTe = COUNT(*) FROM #Q1 a JOIN #Q1 b ON b.STT = a.STT + 1 WHERE b.GiaBanRieng < a.GiaBanRieng;
SET @Dat = IIF(@ThucTe = 0 AND EXISTS (SELECT 1 FROM #Q1), 1, 0);
SET @ChiTiet = CONCAT(N'Số cặp sai thứ tự: ', @ThucTe);
EXEC #Ghi 'Q13', N'Sắp xếp giá tăng dần', @Dat, @ChiTiet;

TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @SapXep = 'gia_giam';   -- chữ thường vẫn nhận
SELECT @ThucTe = COUNT(*) FROM #Q1 a JOIN #Q1 b ON b.STT = a.STT + 1 WHERE b.GiaBanRieng > a.GiaBanRieng;
SET @Dat = IIF(@ThucTe = 0 AND EXISTS (SELECT 1 FROM #Q1), 1, 0);
SET @ChiTiet = CONCAT(N'Số cặp sai thứ tự: ', @ThucTe);
EXEC #Ghi 'Q14', N'Sắp xếp giá giảm dần (tham số chữ thường)', @Dat, @ChiTiet;

TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @SapXep = 'TON_KHO_GIAM';
SELECT @ThucTe = COUNT(*) FROM #Q1 a JOIN #Q1 b ON b.STT = a.STT + 1 WHERE b.TonKhoRieng > a.TonKhoRieng;
SET @Dat = IIF(@ThucTe = 0 AND EXISTS (SELECT 1 FROM #Q1), 1, 0);
SET @ChiTiet = CONCAT(N'Số cặp sai thứ tự: ', @ThucTe);
EXEC #Ghi 'Q15', N'Sắp xếp tồn kho giảm dần', @Dat, @ChiTiet;

TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @SapXep = 'TON_KHO_TANG';
SELECT @ThucTe = COUNT(*) FROM #Q1 a JOIN #Q1 b ON b.STT = a.STT + 1 WHERE b.TonKhoRieng < a.TonKhoRieng;
SET @Dat = IIF(@ThucTe = 0 AND EXISTS (SELECT 1 FROM #Q1), 1, 0);
SET @ChiTiet = CONCAT(N'Số cặp sai thứ tự: ', @ThucTe);
EXEC #Ghi 'Q16', N'Sắp xếp tồn kho tăng dần', @Dat, @ChiTiet;

TRUNCATE TABLE #Q1;
INSERT #Q1 EXEC dbo.sp_TimBienThe @SapXep = NULL;
SELECT @ThucTe = COUNT(*) FROM #Q1 a JOIN #Q1 b ON b.STT = a.STT + 1 WHERE b.TenSanPham < a.TenSanPham;
SET @Dat = IIF(@ThucTe = 0 AND EXISTS (SELECT 1 FROM #Q1), 1, 0);
SET @ChiTiet = CONCAT(N'Số cặp sai thứ tự: ', @ThucTe);
EXEC #Ghi 'Q17', N'Mặc định sắp xếp theo tên sản phẩm', @Dat, @ChiTiet;
GO

-- Q18–Q23: tham số không hợp lệ
EXEC #CaLoi 'Q18', N'Giá tối thiểu âm', 50601, N'EXEC dbo.sp_TimBienThe @GiaMin = -1';
EXEC #CaLoi 'Q19', N'Giá tối thiểu lớn hơn giá tối đa', 50602, N'EXEC dbo.sp_TimBienThe @GiaMin = 500000, @GiaMax = 100000';
EXEC #CaLoi 'Q20', N'Kiểu sắp xếp lạ', 50603, N'EXEC dbo.sp_TimBienThe @SapXep = ''GIA''';
EXEC #CaLoi 'Q21', N'Danh mục không tồn tại', 50604, N'EXEC dbo.sp_TimBienThe @MaDanhMuc = 2147483647';
EXEC #CaLoi 'Q22', N'Thương hiệu không tồn tại', 50605, N'EXEC dbo.sp_TimBienThe @MaThuongHieu = 2147483647';
DECLARE @Sql NVARCHAR(MAX) = CONCAT(N'EXEC dbo.sp_TimBienThe @TuKhoa = N''', REPLICATE(N'a', 101), N'''');
EXEC #CaLoi 'Q23', N'Từ khóa quá 100 ký tự', 50606, @Sql;
GO

/* =====================================================================
   B. sp_ThemBienThe
   ===================================================================== */
DECLARE @Dat BIT, @ChiTiet NVARCHAR(2000);
BEGIN TRANSACTION;
    EXEC dbo.sp_ThemBienThe 12, ' den-75 ', N' Đen ', N'75 phím', 10, 700000;   -- mã chữ thường, có khoảng trắng
    SELECT @Dat = IIF(COUNT(*) = 1, 1, 0) FROM dbo.BIEN_THE_SAN_PHAM
    WHERE MaSanPham = 12 AND MaBienTheNoiBo = 'DEN-75' AND MauSac = N'Đen' AND TonKhoRieng = 10 AND GiaBanRieng = 700000;
ROLLBACK TRANSACTION;
SET @ChiTiet = N'Dòng (12, DEN-75) được thêm, mã chuẩn hóa thành chữ hoa, cắt khoảng trắng';
EXEC #Ghi 'T01', N'Thêm biến thể hợp lệ', @Dat, @ChiTiet;
GO
EXEC #CaLoi 'T02', N'Thêm: thiếu mã sản phẩm',        50001, N'EXEC dbo.sp_ThemBienThe NULL, ''DEN-75'', N''Đen'', N''75'', 10, 700000';
EXEC #CaLoi 'T03', N'Thêm: sản phẩm không tồn tại',    50002, N'EXEC dbo.sp_ThemBienThe 2147483647, ''DEN-75'', N''Đen'', N''75'', 10, 700000';
EXEC #CaLoi 'T04', N'Thêm: mã biến thể rỗng',          50003, N'EXEC dbo.sp_ThemBienThe 12, ''  '', N''Đen'', N''75'', 10, 700000';
EXEC #CaLoi 'T05', N'Thêm: mã biến thể có khoảng trắng giữa', 50004, N'EXEC dbo.sp_ThemBienThe 12, ''DEN 75'', N''Đen'', N''75'', 10, 700000';
EXEC #CaLoi 'T06', N'Thêm: mã biến thể quá 20 ký tự', 50004, N'EXEC dbo.sp_ThemBienThe 12, ''ABCDEFGHIJKLMNOPQRSTU'', N''Đen'', N''75'', 10, 700000';
EXEC #CaLoi 'T07', N'Thêm: màu sắc rỗng',              50005, N'EXEC dbo.sp_ThemBienThe 12, ''DEN-75'', N''  '', N''75'', 10, 700000';
EXEC #CaLoi 'T08', N'Thêm: kích cỡ NULL',              50007, N'EXEC dbo.sp_ThemBienThe 12, ''DEN-75'', N''Đen'', NULL, 10, 700000';
EXEC #CaLoi 'T09', N'Thêm: tồn kho âm',                50009, N'EXEC dbo.sp_ThemBienThe 12, ''DEN-75'', N''Đen'', N''75'', -1, 700000';
EXEC #CaLoi 'T10', N'Thêm: giá bằng 0',                50010, N'EXEC dbo.sp_ThemBienThe 12, ''DEN-75'', N''Đen'', N''75'', 10, 0';
EXEC #CaLoi 'T11', N'Thêm: giá ngoài 50%–200% niêm yết', 50011, N'EXEC dbo.sp_ThemBienThe 12, ''DEN-75'', N''Đen'', N''75'', 10, 2000000';
EXEC #CaLoi 'T12', N'Thêm: trùng khóa (1, DEN-M)',     50012, N'EXEC dbo.sp_ThemBienThe 1, ''den-m'', N''Hồng'', N''XL'', 10, 199000';
EXEC #CaLoi 'T13', N'Thêm: trùng phân loại Đen/M của sản phẩm 1', 50013, N'EXEC dbo.sp_ThemBienThe 1, ''DEN-M2'', N''Đen'', N''M'', 10, 199000';
GO

/* =====================================================================
   C. sp_SuaBienThe
   ===================================================================== */
DECLARE @Dat BIT, @ChiTiet NVARCHAR(2000);
BEGIN TRANSACTION;
    EXEC dbo.sp_SuaBienThe 1, 'DEN-M', N'Đen', N'M', 0, 209000;   -- đổi giá, tồn kho của biến thể đã có trong đơn: được
    SELECT @Dat = IIF(COUNT(*) = 1, 1, 0) FROM dbo.BIEN_THE_SAN_PHAM
    WHERE MaSanPham = 1 AND MaBienTheNoiBo = 'DEN-M' AND TonKhoRieng = 0 AND GiaBanRieng = 209000;
ROLLBACK TRANSACTION;
SET @ChiTiet = N'(1, DEN-M) đổi giá 209.000đ, tồn kho 0; đơn cũ giữ đơn giá đã chốt';
EXEC #Ghi 'S01', N'Sửa giá và tồn kho biến thể đã có trong đơn', @Dat, @ChiTiet;

BEGIN TRANSACTION;
    EXEC dbo.sp_SuaBienThe 12, 'XAM-75', N'Xám đậm', N'75 phím', 18, 690000;   -- chưa có trong đơn: đổi màu được
    SELECT @Dat = IIF(COUNT(*) = 1, 1, 0) FROM dbo.BIEN_THE_SAN_PHAM
    WHERE MaSanPham = 12 AND MaBienTheNoiBo = 'XAM-75' AND MauSac = N'Xám đậm';
ROLLBACK TRANSACTION;
SET @ChiTiet = N'(12, XAM-75) chưa có trong đơn nên đổi được màu';
EXEC #Ghi 'S02', N'Sửa màu biến thể chưa phát sinh đơn', @Dat, @ChiTiet;
GO
EXEC #CaLoi 'S03', N'Sửa: thiếu mã biến thể',          50020, N'EXEC dbo.sp_SuaBienThe 1, NULL, N''Đen'', N''M'', 10, 199000';
EXEC #CaLoi 'S04', N'Sửa: biến thể không tồn tại',     50021, N'EXEC dbo.sp_SuaBienThe 1, ''KHONG-CO'', N''Đen'', N''M'', 10, 199000';
EXEC #CaLoi 'S05', N'Sửa: giá ngoài 50%–200% niêm yết', 50011, N'EXEC dbo.sp_SuaBienThe 1, ''DEN-M'', N''Đen'', N''M'', 10, 50000';
EXEC #CaLoi 'S06', N'Sửa: đổi sang phân loại của biến thể khác', 50013, N'EXEC dbo.sp_SuaBienThe 1, ''DEN-L'', N''Đen'', N''M'', 10, 199000';
EXEC #CaLoi 'S07', N'Sửa: đổi màu biến thể đã có trong đơn', 50022, N'EXEC dbo.sp_SuaBienThe 1, ''DEN-M'', N''Đỏ'', N''M'', 10, 199000';
GO

/* =====================================================================
   D. sp_XoaBienThe
   ===================================================================== */
DECLARE @Dat BIT, @ChiTiet NVARCHAR(2000);
BEGIN TRANSACTION;
    EXEC dbo.sp_XoaBienThe 12, 'trang-75';   -- mã chữ thường vẫn nhận
    SELECT @Dat = IIF(COUNT(*) = 0, 1, 0) FROM dbo.BIEN_THE_SAN_PHAM WHERE MaSanPham = 12 AND MaBienTheNoiBo = 'TRANG-75';
ROLLBACK TRANSACTION;
SET @ChiTiet = N'(12, TRANG-75) chưa có trong đơn, giỏ và sản phẩm còn biến thể khác';
EXEC #Ghi 'X01', N'Xóa biến thể tạo nhầm', @Dat, @ChiTiet;
GO
EXEC #CaLoi 'X02', N'Xóa: thiếu khóa',                 50030, N'EXEC dbo.sp_XoaBienThe NULL, ''DEN-M''';
EXEC #CaLoi 'X03', N'Xóa: biến thể không tồn tại',     50030, N'EXEC dbo.sp_XoaBienThe 1, ''KHONG-CO''';
EXEC #CaLoi 'X04', N'Xóa: biến thể đã có trong đơn',   50031, N'EXEC dbo.sp_XoaBienThe 1, ''DEN-M''';
EXEC #CaLoi 'X05', N'Xóa: biến thể đang trong giỏ hàng', 50032, N'EXEC dbo.sp_XoaBienThe 10, ''KEM-S''';
EXEC #CaLoi 'X06', N'Xóa: biến thể cuối cùng của sản phẩm', 50033,
     N'EXEC dbo.sp_XoaBienThe 12, ''TRANG-75''; EXEC dbo.sp_XoaBienThe 12, ''XAM-75''';
GO

/* Dữ liệu mẫu còn nguyên sau file này */
DECLARE @Dat BIT, @ChiTiet NVARCHAR(2000), @SoDong INT, @TongKiem INT;
SELECT @SoDong = COUNT(*), @TongKiem = CHECKSUM_AGG(CHECKSUM(*)) FROM dbo.BIEN_THE_SAN_PHAM;
SELECT @Dat = IIF(m.SoDong = @SoDong AND m.TongKiem = @TongKiem AND @@TRANCOUNT = 0, 1, 0) FROM #Moc AS m;
SET @ChiTiet = CONCAT(N'Còn ', @SoDong, N' biến thể, tổng kiểm bảng biến thể như trước khi chạy, không còn giao dịch mở');
EXEC #Ghi 'Z01', N'Không để lại thay đổi dữ liệu', @Dat, @ChiTiet;
GO

SELECT COUNT(*) AS TongSoCa, SUM(CONVERT(INT, Dat)) AS SoPass,
       COUNT(*) - SUM(CONVERT(INT, Dat)) AS SoFail
FROM #KQ;
SELECT Ma, MoTa, ChiTiet FROM #KQ WHERE Dat = 0 ORDER BY STT;
IF EXISTS (SELECT 1 FROM #KQ WHERE Dat = 0)
    THROW 50799, N'Kiểm thử CRUD biến thể hoặc Q1 có ca thất bại.', 1;
GO
