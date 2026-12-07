/* =====================================================================
   30_sp_thong_ke_ban.sql — T30 (Lê Viễn Bằng)
   Q2: doanh thu gộp = Σ số lượng × đơn giá lúc đặt, trước mọi giảm giá.
   Chỉ tính đơn đã giao; giá bán trung bình tính theo số lượng.
   Ngày kết thúc được tính trọn ngày: [Từ ngày, Đến ngày + 1).
   Lọc khoảng ngày theo NgayDatHang (ngày đặt) của đơn đã giao.
   Kiểm tra tham số trước khi truy vấn (bổ sung theo rà soát báo cáo, 07/12/2026):
     50401 Từ ngày sau Đến ngày          50402 Ngưỡng số lượng / doanh thu âm
     50403 Danh mục không tồn tại        50404 Thương hiệu không tồn tại
   ===================================================================== */
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE OR ALTER PROCEDURE dbo.sp_ThongKeBanTheoSanPham
    @MaDanhMuc          INT = NULL,
    @MaThuongHieu       INT = NULL,
    @TuNgay             DATE = NULL,
    @DenNgay            DATE = NULL,
    @SoLuongToiThieu    INT = NULL,
    @DoanhThuToiThieu   DECIMAL(18,2) = NULL
AS
BEGIN
SET NOCOUNT ON;
DECLARE @Loi NVARCHAR(400);

IF @TuNgay > @DenNgay
BEGIN
    SET @Loi = CONCAT(N'Từ ngày (', CONVERT(VARCHAR(10), @TuNgay, 103), N') không được sau đến ngày (',
                      CONVERT(VARCHAR(10), @DenNgay, 103), N').');
    SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
    THROW 50401, @Loi, 1;
END;

IF @SoLuongToiThieu < 0 OR @DoanhThuToiThieu < 0
    THROW 50402, N'Số lượng bán tối thiểu và doanh thu tối thiểu không được âm.', 1;

IF @MaDanhMuc IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.DANH_MUC WHERE MaDanhMuc = @MaDanhMuc)
BEGIN
    SET @Loi = CONCAT(N'Danh mục có mã ', @MaDanhMuc, N' không tồn tại.');
    SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
    THROW 50403, @Loi, 1;
END;

IF @MaThuongHieu IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.THUONG_HIEU WHERE MaThuongHieu = @MaThuongHieu)
BEGIN
    SET @Loi = CONCAT(N'Thương hiệu có mã ', @MaThuongHieu, N' không tồn tại.');
    SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
    THROW 50404, @Loi, 1;
END;

WITH DanhMucLoc AS (
    SELECT MaDanhMuc
    FROM dbo.DANH_MUC
    WHERE MaDanhMuc = @MaDanhMuc

    UNION ALL

    SELECT dm.MaDanhMuc
    FROM dbo.DANH_MUC AS dm
    JOIN DanhMucLoc AS cha ON cha.MaDanhMuc = dm.MaDanhMucCha
)
SELECT sp.MaSanPham, sp.TenSanPham, dm.TenDanhMuc, th.TenThuongHieu,
       COUNT(DISTINCT bt.MaBienTheNoiBo) AS SoBienTheDaBan,
       COUNT(DISTINCT d.MaDonHang) AS SoDonHang,
       SUM(CONVERT(BIGINT, ct.SoLuongMua)) AS TongSoLuongBan,
       SUM(ct.SoLuongMua * ct.DonGiaLucDat) AS DoanhThu,
       CAST(SUM(ct.SoLuongMua * ct.DonGiaLucDat)
            / SUM(CONVERT(BIGINT, ct.SoLuongMua)) AS DECIMAL(14,2)) AS GiaBanTrungBinh
FROM dbo.CHI_TIET_DON_HANG AS ct
JOIN dbo.DON_HANG AS d ON d.MaDonHang = ct.MaDonHang
JOIN dbo.BIEN_THE_SAN_PHAM AS bt ON bt.MaSanPham = ct.MaSanPham
                               AND bt.MaBienTheNoiBo = ct.MaBienTheNoiBo
JOIN dbo.SAN_PHAM AS sp ON sp.MaSanPham = bt.MaSanPham
JOIN dbo.DANH_MUC AS dm ON dm.MaDanhMuc = sp.MaDanhMuc
JOIN dbo.THUONG_HIEU AS th ON th.MaThuongHieu = sp.MaThuongHieu
WHERE d.TrangThaiDon = 'DA_GIAO'
  AND (@MaDanhMuc IS NULL OR dm.MaDanhMuc IN (SELECT MaDanhMuc FROM DanhMucLoc))
  AND (@MaThuongHieu IS NULL OR th.MaThuongHieu = @MaThuongHieu)
  AND (@TuNgay IS NULL OR d.NgayDatHang >= @TuNgay)
  AND (@DenNgay IS NULL OR @DenNgay = '99991231'
       OR d.NgayDatHang < DATEADD(DAY, 1, NULLIF(@DenNgay, '99991231')))
GROUP BY sp.MaSanPham, sp.TenSanPham, dm.TenDanhMuc, th.TenThuongHieu
HAVING (@SoLuongToiThieu IS NULL OR SUM(CONVERT(BIGINT, ct.SoLuongMua)) >= @SoLuongToiThieu)
   AND (@DoanhThuToiThieu IS NULL OR SUM(ct.SoLuongMua * ct.DonGiaLucDat) >= @DoanhThuToiThieu)
ORDER BY DoanhThu DESC, sp.MaSanPham
OPTION (MAXRECURSION 0);
END;
GO
