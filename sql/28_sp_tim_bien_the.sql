/* =====================================================================
   28_sp_tim_bien_the.sql — T28 (Hoàng Đình Vĩnh Khanh)
   Q1 (yêu cầu BTL2 mục 2.3): tìm biến thể sản phẩm cho màn hình danh sách.
   - Truy vấn 4 bảng: BIEN_THE_SAN_PHAM (bảng của câu 2.1), SAN_PHAM, DANH_MUC, THUONG_HIEU;
     có WHERE theo tham số và ORDER BY theo lựa chọn của người dùng.
   - Lọc danh mục gồm cả danh mục con (CTE đệ quy trên cây DANH_MUC).
   - Tham số để NULL nghĩa là không lọc theo tham số đó.
   - Hợp đồng tham số và tên cột: app/README.md, mục "Hợp đồng Q1 cho Khanh".

   Mã lỗi:
     50601 Giá tối thiểu / tối đa âm          50602 Giá tối thiểu lớn hơn giá tối đa
     50603 Kiểu sắp xếp không hợp lệ          50604 Danh mục không tồn tại
     50605 Thương hiệu không tồn tại          50606 Từ khóa quá 100 ký tự
   ===================================================================== */
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE OR ALTER PROCEDURE dbo.sp_TimBienThe
    @TuKhoa        NVARCHAR(200) = NULL,   -- nhận rộng hơn 100 để báo lỗi 50606 thay vì cắt ngầm
    @MaDanhMuc     INT = NULL,
    @MaThuongHieu  INT = NULL,
    @GiaMin        DECIMAL(14,2) = NULL,
    @GiaMax        DECIMAL(14,2) = NULL,
    @ChiConHang    BIT = NULL,
    @SapXep        VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Loi NVARCHAR(400);

    SET @TuKhoa = NULLIF(LTRIM(RTRIM(@TuKhoa)), N'');
    SET @SapXep = UPPER(ISNULL(NULLIF(LTRIM(RTRIM(@SapXep)), ''), 'TEN'));

    IF LEN(@TuKhoa) > 100
        THROW 50606, N'Từ khóa tìm kiếm tối đa 100 ký tự.', 1;

    IF @GiaMin < 0 OR @GiaMax < 0
        THROW 50601, N'Giá tối thiểu và giá tối đa không được âm.', 1;

    IF @GiaMin > @GiaMax
    BEGIN
        SET @Loi = CONCAT(N'Giá tối thiểu (', FORMAT(@GiaMin, 'N0', 'vi-VN'), N'đ) không được lớn hơn giá tối đa (',
                          FORMAT(@GiaMax, 'N0', 'vi-VN'), N'đ).');
        SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
        THROW 50602, @Loi, 1;
    END;

    IF @SapXep NOT IN ('TEN', 'GIA_TANG', 'GIA_GIAM', 'TON_KHO_GIAM', 'TON_KHO_TANG')
    BEGIN
        SET @Loi = CONCAT(N'Kiểu sắp xếp "', @SapXep,
                          N'" không hợp lệ. Chỉ nhận: TEN, GIA_TANG, GIA_GIAM, TON_KHO_TANG, TON_KHO_GIAM.');
        SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
        THROW 50603, @Loi, 1;
    END;

    IF @MaDanhMuc IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.DANH_MUC WHERE MaDanhMuc = @MaDanhMuc)
    BEGIN
        SET @Loi = CONCAT(N'Danh mục có mã ', @MaDanhMuc, N' không tồn tại.');
        SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
        THROW 50604, @Loi, 1;
    END;

    IF @MaThuongHieu IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.THUONG_HIEU WHERE MaThuongHieu = @MaThuongHieu)
    BEGIN
        SET @Loi = CONCAT(N'Thương hiệu có mã ', @MaThuongHieu, N' không tồn tại.');
        SET @Loi = REPLACE(@Loi, N'%', N'%%');   -- THROW coi % là ký tự định dạng
        THROW 50605, @Loi, 1;
    END;

    WITH DanhMucLoc AS (
        SELECT MaDanhMuc FROM dbo.DANH_MUC WHERE MaDanhMuc = @MaDanhMuc
        UNION ALL
        SELECT con.MaDanhMuc
        FROM dbo.DANH_MUC AS con
        JOIN DanhMucLoc AS cha ON cha.MaDanhMuc = con.MaDanhMucCha
    )
    SELECT bt.MaSanPham, bt.MaBienTheNoiBo, sp.TenSanPham, dm.TenDanhMuc, th.TenThuongHieu,
           bt.MauSac, bt.KichCo, bt.GiaBanRieng, bt.TonKhoRieng
    FROM dbo.BIEN_THE_SAN_PHAM AS bt
    JOIN dbo.SAN_PHAM    AS sp ON sp.MaSanPham = bt.MaSanPham
    JOIN dbo.DANH_MUC    AS dm ON dm.MaDanhMuc = sp.MaDanhMuc
    JOIN dbo.THUONG_HIEU AS th ON th.MaThuongHieu = sp.MaThuongHieu
    -- CHARINDEX thay cho LIKE để ký tự % hoặc _ trong từ khóa được tìm đúng nghĩa đen
    WHERE (@TuKhoa IS NULL OR CHARINDEX(@TuKhoa, sp.TenSanPham) > 0
                           OR CHARINDEX(@TuKhoa, bt.MaBienTheNoiBo) > 0)
      AND (@MaDanhMuc IS NULL OR sp.MaDanhMuc IN (SELECT MaDanhMuc FROM DanhMucLoc))
      AND (@MaThuongHieu IS NULL OR sp.MaThuongHieu = @MaThuongHieu)
      AND (@GiaMin IS NULL OR bt.GiaBanRieng >= @GiaMin)
      AND (@GiaMax IS NULL OR bt.GiaBanRieng <= @GiaMax)
      AND (ISNULL(@ChiConHang, 0) = 0 OR bt.TonKhoRieng > 0)
    ORDER BY
        CASE @SapXep WHEN 'GIA_TANG' THEN bt.GiaBanRieng END ASC,
        CASE @SapXep WHEN 'GIA_GIAM' THEN bt.GiaBanRieng END DESC,
        CASE @SapXep WHEN 'TON_KHO_TANG' THEN bt.TonKhoRieng END ASC,
        CASE @SapXep WHEN 'TON_KHO_GIAM' THEN bt.TonKhoRieng END DESC,
        sp.TenSanPham, bt.MaSanPham, bt.MaBienTheNoiBo
    OPTION (MAXRECURSION 0);
END;
GO
PRINT N'28: Đã tạo sp_TimBienThe (Q1).';
GO
