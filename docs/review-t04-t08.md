# Review T04–T08 — thiết kế người dùng – sản phẩm của Hưng

Người rà: Võ Quốc Đại. Ngày: **01/12/2026**. Mã nguồn: `main`, commit `bb376bf`.
Phạm vi: `docs/csdl-nguoi-dung-san-pham.md` (T04, T05, T08), hình `docs/hinh/eerd-btl2.*` (T06), `docs/hinh/luoc-do-quan-he-btl2.*` (T07). Đối chiếu với DDL `sql/11`, `sql/12`, `sql/15` và file điều chỉnh BTL1 (mục 5, 6, 7).

**Kết luận: duyệt T04, T06, T07, T08. T05 duyệt thiết kế, nhưng cơ chế thứ 4 (không chuyển vai trò sang người khác) có lỗ hổng P1 ở `trg_NhanVien_KiemTraVaiTro`. Nhờ Hưng sửa P1 rồi bổ sung tài liệu P2. P3, P4 là góp ý nhỏ.**

## Môi trường

SQL Server 2022 CU28 (16.0.4325.4), Docker trên Mac. Database `RV` tạo mới với collation `SQL_Latin1_General_CP1_CI_AS`, nạp `sql/[0-8]*.sql` từ `bb376bf`. Mọi ca thử dưới đây chạy trong `BEGIN TRAN … ROLLBACK`, không để lại dữ liệu.

## Những điểm đã kiểm và đúng

| Nội dung trong tài liệu | Cách kiểm | Kết quả |
|---|---|---|
| T04: biến thể là thực thể yếu, PK `(MaSanPham, MaBienTheNoiBo)`, FK ghép ở `GIO_HANG` và `CHI_TIET_DON_HANG` | so DDL file 12, 13 với mục 5 file điều chỉnh BTL1 | khớp |
| T06: hình chữ nhật đôi, hình thoi đôi, total/overlapping, đa trị, dẫn xuất, đệ quy | `python scripts/kiem_tra_hinh_btl2.py` | PASS, 17 thực thể, 3 thực thể yếu |
| T07: 22 bảng, 124 cột, 26 FK | cùng script | PASS, draw.io và SVG khớp DDL |
| T08: "6 cột cho phép NULL" | `sys.columns` trên 10 bảng | 6 |
| T08: "45 ràng buộc có tên" | `sys.objects` loại PK, UQ, F, C, D trên 10 bảng | 45 |
| T05: không xóa được vai trò cuối | xóa `NHAN_VIEN` của người dùng 9 | bị chặn 50224 |
| RB9: vòng danh mục | đặt cha của danh mục gốc là con của nó | bị chặn 50240 |
| `UQ_DANH_MUC_TenTrongCha` chặn cả hai danh mục gốc cùng tên | chèn danh mục gốc trùng tên | bị chặn 2627 (SQL Server coi các NULL là trùng nhau trong UNIQUE) |
| Kiểm thử cấu trúc của Hưng | `90_kiem_thu_cau_truc_rang_buoc.sql` | 50/50 PASS |
| T05 tuân theo file điều chỉnh BTL1: "không dùng trigger AFTER INSERT trên NGUOI_DUNG để kiểm tra ngay lớp con" | đọc `trg_NguoiDung_KiemTra` | trigger chỉ kiểm cờ của thủ tục, không kiểm lớp con; đúng yêu cầu |

## 1. [P1] Đổi chéo trong một câu UPDATE lọt qua lỗi 50226

Vị trí: `sql/15_rang_buoc_lien_bang.sql`, dòng 175–185 (`trg_NhanVien_KiemTraVaiTro`).

Trigger phát hiện "đổi chủ vai trò" bằng cách tìm `MaNguoiDung` có trong `inserted` mà không có trong `deleted`. Khi một câu lệnh đổi chéo hai dòng, tập `MaNguoiDung` trước và sau vẫn như nhau, nên trigger không thấy gì.

```sql
-- NV01 thuộc người dùng 4 (2 dòng nhật ký), NV02 thuộc người dùng 5 (8 dòng nhật ký)
UPDATE dbo.NHAN_VIEN SET MaNguoiDung = CASE MaNguoiDung WHEN 4 THEN 5 ELSE 4 END
WHERE MaNguoiDung IN (4, 5);
-- Kết quả: không lỗi. Người dùng 4 giữ NV02, người dùng 5 giữ NV01.

UPDATE dbo.NHAN_VIEN SET MaNhanVien = CASE MaNhanVien WHEN 'NV01' THEN 'NV02' ELSE 'NV01' END
WHERE MaNhanVien IN ('NV01', 'NV02');
-- Kết quả: không lỗi. FK_NHAT_KY_NHAN_VIEN cũng không chặn, vì sau câu lệnh cả NV01 và NV02 vẫn tồn tại.
```

Cả hai câu đều chuyển 10 dòng nhật ký sang người khác, đúng tình huống mà mục 3, cơ chế 4 của tài liệu nói là phải chặn. Người dùng 4 vừa là khách hàng vừa là nhân viên. Với dữ liệu mẫu hiện tại NV02 chưa xử lý đơn nào của khách 4, nên RB16 chưa bị vi phạm. Nhưng chỉ cần NV02 đã xử lý một đơn của khách 4 là RB16 sai ngược về quá khứ.

Đề xuất: ghép dòng trước và sau theo khóa còn lại, thay vì so tập `MaNguoiDung`.

```sql
IF UPDATE(MaNguoiDung) OR UPDATE(MaNhanVien)
BEGIN
    IF UPDATE(MaNguoiDung) AND UPDATE(MaNhanVien)
        THROW 50226, N'Không được sửa cùng lúc MaNguoiDung và MaNhanVien.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.MaNhanVien = i.MaNhanVien
               WHERE d.MaNguoiDung <> i.MaNguoiDung)
       OR EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.MaNguoiDung = i.MaNguoiDung
                  JOIN dbo.NHAT_KY_XU_LY_DON n ON n.MaNhanVien = d.MaNhanVien
                  WHERE d.MaNhanVien <> i.MaNhanVien)
        THROW 50226, N'…', 1;
END;
```

Đã thử bản sửa này trên DB `RV` (đặt trong khối `IF EXISTS (SELECT 1 FROM inserted)`, giữ nguyên phần kiểm 50224 phía sau):

| Ca | Trigger hiện tại | Bản sửa |
|---|---|---|
| Đổi chéo `MaNguoiDung` 4 ↔ 5 | cho phép | chặn 50226 |
| Đổi chéo `NV01` ↔ `NV02` | cho phép | chặn 50226 |
| Chuyển `NV05` sang người dùng 1 | chặn 50226 | chặn 50226 |
| Đổi mã `NV05` thành `NV99` (chưa có nhật ký) | cho phép | cho phép |
| Sửa lương | cho phép | cho phép |

Đổi mã của một nhân viên chưa có nhật ký vẫn được phép, như hiện nay. Nên thêm hai ca kiểm thử đổi chéo vào `90_kiem_thu_cau_truc_rang_buoc.sql`.

`trg_KhachHang_KiemTraVaiTro` không bị lỗi này: `KHACH_HANG` chỉ có một cột, đổi chéo không làm thay đổi gì.

## 2. [P2] Tài liệu chưa nói "mỗi sản phẩm có ít nhất một biến thể"

File điều chỉnh BTL1, mục 6, yêu cầu bảo vệ ràng buộc "sản phẩm phải có ít nhất một biến thể" trong thủ tục. `docs/csdl-nguoi-dung-san-pham.md` mục 2 (T04) và bảng RB ở mục 5 chưa nhắc tới.

Hiện trạng đã kiểm:

- Xóa: `sp_XoaBienThe` chặn xóa biến thể cuối cùng (lỗi 50033, ca G18 của Đại).
- Tạo: không có thủ tục tạo sản phẩm. Ứng dụng cũng không tạo sản phẩm. Sản phẩm chỉ đến từ dữ liệu mẫu, và cả 12 sản phẩm mẫu đều có biến thể. Chèn thẳng `SAN_PHAM` không kèm biến thể vẫn thành công.

Đề xuất: thêm một ý vào mục 2 và một dòng vào bảng ở mục 5, nói rõ phạm vi. Tạo sản phẩm nằm ngoài phạm vi thủ tục của bài, sản phẩm chỉ được nạp qua dữ liệu mẫu; ràng buộc được giữ khi xóa bằng `sp_XoaBienThe` (50033). Mục 4 nên ghi thêm lý do `FK_BIEN_THE_SAN_PHAM` không CASCADE, trong khi `HINH_ANH_SAN_PHAM` có: biến thể được giỏ hàng và đơn hàng tham chiếu, nên không được xóa theo sản phẩm.

## 3. [P3] `MaNhanVien` nhận chuỗi rỗng

`EXEC dbo.sp_TaoNguoiDung … @MaNhanVien = ''` tạo được nhân viên có mã rỗng. Đề xuất thêm `CK_NHAN_VIEN_MaNhanVien CHECK (MaNhanVien <> '')`, hoặc một mẫu cụ thể như `'NV[0-9][0-9]%'`, và ghi vào data dictionary.

## 4. [P4] Ghi chú về `CK_BIEN_THE_MaDinhDang`

Data dictionary ghi CHECK này "cùng quy tắc với lỗi 50004". Đúng về quy tắc, nhưng CHECK chạy **sau** khi giá trị đã chuyển sang `VARCHAR`. Chèn thẳng `N'XĀM-XL'` sẽ được lưu thành `XAM-XL` mà không báo lỗi. Thủ tục của Đại (file 22, 23) đã chặn trường hợp này từ 01/12, vì đọc đầu vào dạng `NVARCHAR` và kiểm trước khi chuyển. Chỉ cần thêm một câu vào cột "Lý do", không cần sửa DDL.

## Việc tiếp theo

| Ai | Việc |
|---|---|
| Hưng | Sửa P1 trong `trg_NhanVien_KiemTraVaiTro`, thêm ca kiểm thử đổi chéo; cập nhật tài liệu theo P2. P3, P4 tùy Hưng. |
| Khanh | Rà T04–T08 (mốc M1 cần cả Đại và Khanh). |

## Kết quả xử lý (Đại, 02/12/2026)

Đại sửa luôn cả bốn điểm. Nhờ Hưng xem lại phần sửa trong file của Hưng.

| Điểm | Sửa |
|---|---|
| P1 | `trg_NhanVien_KiemTraVaiTro` (`sql/15`) ghép dòng trước và sau theo khóa không bị sửa, như đề xuất ở trên. Thông báo 50226 nói rõ hơn, gồm cả đổi chéo mã. Thêm ca V17 (đổi chéo `MaNguoiDung`), V18 (đổi chéo `MaNhanVien`), V19 (sửa cùng lúc hai cột) phải lỗi 50226, và V20 (đổi mã nhân viên chưa có nhật ký) phải chạy được. |
| P2 | `docs/csdl-nguoi-dung-san-pham.md` mục 2 thêm ràng buộc "ít nhất một biến thể" và lý do FK biến thể không CASCADE; bảng ở mục 5 thêm một dòng (50033). |
| P3 | Thêm `CK_NHAN_VIEN_MaNhanVien CHECK (MaNhanVien <> '')` (`sql/11`). Ca V21: mã rỗng bị lỗi 547. Ca K5 và data dictionary tăng từ 45 lên 46 ràng buộc có tên. |
| P4 | Thêm câu giải thích vào cột "Lý do" của `MaBienTheNoiBo`. |

Chạy lại từ DB rỗng (SQL Server 2022 CU28, Docker trên Mac):

| Bộ kiểm thử | Kết quả |
|---|---|
| Cấu trúc – ràng buộc (Hưng) | 55/55 |
| CRUD – Q1 (Khanh) | 50/50 |
| Dẫn xuất – nghiệp vụ (Hưng) | 18/18 |
| Đơn hàng – điểm (Đại) | 75/75 |
| Thống kê – thanh toán (Bằng) | 42/42 |
| **Tổng** | **240/240 PASS** |

Bộ của Đại có 75 ca từ khi gộp PR #9. Con số 74 ghi trước đây lấy từ một lần chạy cũ hơn, nên các tài liệu đã được sửa thành 75.
