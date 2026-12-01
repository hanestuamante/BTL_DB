# Review T21 — giao dịch tạo đơn của Đại

Ngày xác minh: **01/12/2026**. Mã nguồn: `main`, commit `b8bd759`.
Phạm vi: `sp_TaoDonHang`, luồng hủy của `sp_CapNhatTrangThaiDon` và các hàm/trigger liên quan, theo [issue #1](https://github.com/hanestuamante/BTL_DB/issues/1).

Trước khi gửi PR đã đối chiếu với `origin/main` tại `dcba606`: thân T21 và thứ tự khóa của luồng hủy vẫn như bản đã thử. Các thay đổi T22 mới nằm ở bước khách xác nhận đã nhận hàng. Số **175/175** dưới đây là kết quả tại `b8bd759`; bộ kiểm thử trên main đã được nhóm bổ sung sau mốc đó.

**Kết luận: chưa duyệt T21. Đã chạy SQL và xác nhận 2 lỗi: P1 về thứ tự khóa, P2 về mã biến thể quá dài.** Bộ kiểm thử cũ đạt **175/175**, nhưng chưa bao phủ hai tình huống này.

## Môi trường và kết quả chạy thật

SQL Server **2022 RTM-CU28, 16.0.4325.4**, Developer Edition, Ubuntu 22.04.5, Docker. Hai database `T21Baseline` và `T21Review` được tạo mới, nạp toàn bộ script trước nhóm 90 từ cùng commit. Collation `SQL_Latin1_General_CP1_CI_AS`, READ COMMITTED, `READ_COMMITTED_SNAPSHOT = OFF`.

| Bộ kiểm thử / tình huống | Kết quả | Minh chứng |
|---|---|---|
| `90_kiem_thu_cau_truc_rang_buoc.sql` | **50/50 PASS** | [baseline.log](review-t21-evidence/baseline.log) |
| `90_kiem_thu_dan_xuat_nghiep_vu.sql` | **18/18 PASS** | [baseline.log](review-t21-evidence/baseline.log) |
| `90_kiem_thu_don_hang_diem.sql` | **65/65 PASS** | [baseline.log](review-t21-evidence/baseline.log) |
| `90_kiem_thu_thong_ke_thanh_toan.sql` | **42/42 PASS** | [baseline.log](review-t21-evidence/baseline.log) |
| Hai phiên cũ `91` + `92` | **PASS**: B chờ 17 giây, bị từ chối 50119; KH1 từ 1.073 còn 73 điểm | [same_customer.log](review-t21-evidence/same_customer.log) |
| Ép lỗi ở lần ghi nhật ký cuối của T21, có voucher và dùng 40 điểm | **PASS rollback**: đơn, chi tiết, voucher, nhật ký, tồn và điểm đều có delta 0; giỏ giữ nguyên 3 sản phẩm | [validation.log](review-t21-evidence/validation.log) |
| Ép lỗi ở lần ghi nhật ký cuối khi hủy đơn 8 | **PASS rollback**: trạng thái vẫn `CHO_LAY_HANG`, tồn/điểm/nhật ký có delta 0 | [status_rollback.log](review-t21-evidence/status_rollback.log) |
| Đặt và hủy đơn đồng thời | **Tái hiện lỗi 1205** | [deadlock.log](review-t21-evidence/deadlock.log), [đồ thị XML](review-t21-evidence/deadlock.xml) |
| Đầu vào mã biến thể dài hơn 20 ký tự | **Tái hiện đặt nhầm mã sau khi bị cắt**, tồn từ 10 xuống 9 | [validation.log](review-t21-evidence/validation.log) |

Chi tiết dựng database và phiên bản: [setup.log](review-t21-evidence/setup.log). [Kiểm tra cuối](review-t21-evidence/final_state.log) xác nhận không còn trigger/biến thể tạm, đơn 8 vẫn `CHO_LAY_HANG`, KH2 vẫn 49 điểm; KH1 còn 73 sau ca 91/92. Kết quả trong bảng là lần chạy mới này, không lấy lại kết quả 23/11 trong issue cũ.

## 1. [P1] Đọc điểm sau khi khóa biến thể gây deadlock với hủy đơn

Vị trí: `sql/23_quy_trinh_don_hang.sql`, dòng **229–235, 291** và **492–500**; cursor trong `sql/20_function_view_diem.sql`, dòng **195–225**.

T21 giữ khóa U của biến thể rồi gọi `fn_TinhDiemKhaDung`, hàm đọc `DON_HANG` của khách. Luồng hủy lại cập nhật đơn trước khi xin khóa để hoàn tồn biến thể. Ngay cả khi đơn mới dùng 0 điểm, hàm tính điểm vẫn được gọi.

Đã gọi trực tiếp cả hai procedure trên dữ liệu mẫu: A đặt thêm `(1, DEN-L)` cho KH2, B hủy đơn 8 cũng chứa biến thể này. Một trigger kiểm thử tạm dừng 10 giây sau UPDATE trạng thái để tạo đúng thứ tự xen kẽ; trigger được gỡ sau ca thử. Không sửa thân hai procedure.

**Kết quả thực tế:**

- Phiên A, SPID 54: giữ khóa **U** trên `PK_BIEN_THE_SAN_PHAM`, chờ khóa **S** của `PK_DON_HANG`; DMV ghi `LCK_M_S`.
- Phiên B, SPID 53: giữ khóa **X** trên `PK_DON_HANG`, chờ khóa **U** của `PK_BIEN_THE_SAN_PHAM`.
- SQL Server chọn B làm nạn nhân, báo **1205**. A chạy tiếp được sau khi B rollback.
- Đồ thị XML ghi đúng stack: B ở lệnh `UPDATE b` hoàn tồn trong `sp_CapNhatTrangThaiDon`; A ở `FETCH NEXT` của `fn_TinhDiemKhaDung`, được gọi bởi `sp_TaoDonHang`.

Đây là vòng chờ giữa hai thao tác hợp lệ, gây thất bại một giao dịch. [Microsoft mô tả lỗi này và khuyến nghị thống nhất thứ tự truy cập tài nguyên.](https://learn.microsoft.com/en-us/sql/relational-databases/sql-server-deadlocks-guide?view=sql-server-ver16)

Nhận định trong issue #1 rằng không có thủ tục giữ biến thể rồi mới đọc đơn đã bỏ sót truy vấn bên trong hàm tính điểm. Ca `91` + `92` vẫn PASS vì chỉ thử hai lần đặt của cùng khách, chưa bao phủ đặt song song với hủy.

**Hướng sửa cho Đại:** đưa việc đọc điểm lên trước khi giữ khóa biến thể, rà lại thứ tự truy cập của cả T21/T22. Nếu dùng dòng `KHACH_HANG` làm khóa chung để tuần tự hóa thay đổi điểm của một khách, T22 cũng cần lấy khóa này trước khóa cập nhật đơn. Thêm ca đặt/hủy đồng thời vào bộ kiểm thử. Chỉ mục phục vụ cursor có thể giảm chờ giữa các khách, nhưng không thay thế việc sửa thứ tự khóa.

## 2. [P2] Mã biến thể quá dài bị cắt thành một mã hợp lệ khác

Vị trí: `sql/23_quy_trinh_don_hang.sql`, dòng **141–150**, đặc biệt `MaBienTheNoiBo VARCHAR(20)` trong `OPENJSON ... WITH` ở dòng **145**.

Mã được chuyển ngay thành `VARCHAR(20)`; bước sau chỉ kiểm tra NULL/rỗng. Đã tạo biến thể có mã đủ 20 ký tự `ABCDEFGHIJKLMNOPQRST`, tồn 10, rồi gọi T21 với mã đầu vào **`ABCDEFGHIJKLMNOPQRST-INVALID`**.

**Kết quả thực tế:** procedure tạo đơn thành công với mã **`ABCDEFGHIJKLMNOPQRST`**, số lượng 1, tồn của mã đó còn **9**. Mã đầu vào đầy đủ không tồn tại nhưng vẫn đặt được hàng. FK ghép chỉ nhìn thấy mã đã bị cắt nên không chặn. Giao dịch minh họa được rollback sau khi ghi nhận kết quả.

Kết quả phù hợp với kiểu đầu ra do [`OPENJSON ... WITH`](https://learn.microsoft.com/en-us/sql/t-sql/functions/openjson-transact-sql?view=sql-server-ver16) quy định và việc [chuyển chuỗi sang kiểu ký tự ngắn hơn làm cắt dữ liệu](https://learn.microsoft.com/en-us/sql/t-sql/data-types/char-and-varchar-transact-sql?view=sql-server-ver16).

**Hướng sửa cho Đại:** đọc mã gốc vào `NVARCHAR(MAX)`, chuẩn hóa rồi kiểm tra chiều dài tối đa 20 và định dạng ASCII `A–Z`, `0–9`, `-`, sau đó mới chuyển sang `VARCHAR(20)`. Trả lỗi nghiệp vụ trước khi ghi đơn. Thêm ca mã quá dài và hai mã khác nhau có chung 20 ký tự đầu; kết quả mong muốn là từ chối đầu vào, không gộp nhầm hoặc đặt nhầm biến thể.

## Đối chiếu 5 mục bàn giao

| Mục | Kết luận sau xác minh |
|---|---|
| Rollback | **Đạt** cả T21 và hủy đơn: đã ép lỗi tại lần ghi cuối, dữ liệu được khôi phục đầy đủ. |
| Thứ tự khóa | **Chưa đạt**, đã tái hiện P1 và có đồ thị vòng chờ. |
| Địa chỉ ghép | **Đạt** qua kiểm thử: DC4 đặt được với chuỗi dài 325 ký tự; ca địa chỉ sai khách bị từ chối. Điều kiện đọc và FK đều dùng cặp địa chỉ/khách; CHECK SĐT nguồn và đích khớp. |
| Khóa ghép biến thể | JOIN đọc/trừ/hoàn tồn và xóa giỏ dùng đủ hai thành phần; kiểm thử khóa ghép PASS. **Còn P2 ở bước kiểm tra mã đầu vào.** |
| Tổng thanh toán | Các ca điểm/voucher và đối chiếu tổng tiền **PASS**. Công thức chặn V ≤ H, U ≤ FLOOR(c(H−V)/v), 0 ≤ c ≤ 1 và F ≥ 0, cộng chốt 50121; chưa thấy lỗi trong phạm vi đã thử. |

## Chạy lại minh chứng

Script: [scripts/xac_minh_review_t21.py](../scripts/xac_minh_review_t21.py). Script chạy `sqlcmd` trong container `codex-t21-review-20261201`, repo được mount chỉ đọc ở `/repo`; có thể đổi tên container qua biến `T21_REVIEW_CONTAINER`. Không cần đưa mật khẩu vào source hay lệnh gọi script.

Các chế độ: `setup`, `baseline`, `validation`, `deadlock`, `graph`, `status_rollback`, `same_customer`. `setup` tạo hai database mới và không xóa database đã tồn tại. Chạy `baseline` và `same_customer` một lần trên dữ liệu vừa nạp; ca `same_customer` commit một đơn theo đúng file 91. Chế độ `deadlock` là ca tái hiện lỗi tại commit đang review, kiểm tra có lỗi 1205; sau khi sửa cần đổi kỳ vọng thành hai giao dịch hoàn thành.

Ví dụ chạy lại ca đặt/hủy trên container đã có dữ liệu thử:

```powershell
docker start codex-t21-review-20261201
python scripts/xac_minh_review_t21.py deadlock
python scripts/xac_minh_review_t21.py graph
```

Sau khi Đại xử lý hai điểm trên, chạy lại bộ kiểm thử cũ và các ca mới với kỳ vọng đã sửa trước khi đổi T21 sang hoàn tất.

## Kết quả xử lý (Đại, 01/12/2026)

Cả hai lỗi đã tái hiện lại được trên container của Đại trước khi sửa. Riêng P1 còn rộng hơn mô tả: hai **khách khác nhau** (KH1 đặt `(1, DEN-L)` trong lúc hủy đơn 8 của KH2) cũng deadlock, vì cursor trong `fn_TinhDiemKhaDung` quét `DON_HANG` và vấp vào dòng đơn đang bị khóa. Vì vậy chỉ khóa dòng `KHACH_HANG` trong T22 là chưa đủ.

| Lỗi | Cách sửa | Kiểm thử |
|---|---|---|
| P1 — thứ tự khóa | Hai thủ tục dùng chung thứ tự `KHACH_HANG` → `BIEN_THE_SAN_PHAM` → `DON_HANG`. `sp_TaoDonHang` tính điểm khả dụng ngay sau khi khóa khách, trước khi khóa biến thể. `sp_CapNhatTrangThaiDon` khóa khách của đơn, khi hủy thì khóa trước các biến thể sẽ hoàn tồn, sau cùng mới khóa đơn. | Cặp mới `93_…` + `94_…` (khách khác nhau): phiên đặt chờ 12 giây rồi đặt được, không 1205; cùng cặp chạy trên code cũ ra 1205. Ca của Hưng (cùng KH2) cũng hết 1205. |
| P2 — mã bị cắt | `sp_TaoDonHang` đọc mã biến thể nguyên văn (`NVARCHAR(MAX)`), kiểm tra ≤ 20 ký tự và chỉ gồm `A–Z`, `0–9`, `-` (lỗi mới **50122**) rồi mới đổi sang `VARCHAR(20)`. Cùng lớp lỗi đã sửa thêm: mã voucher dài hoặc có dấu (`GIĀM15K` từng bị đổi thành `GIAM15K`), số lượng thập phân (trước báo lỗi chuyển kiểu 245, nay 50108), tham số của `sp_ThemBienThe` / `sp_SuaBienThe` / `sp_XoaBienThe` (`DĒN-M` từng bị đổi thành `DEN-M`, mã 31 ký tự từng bị cắt còn 30) và của `sp_CapNhatTrangThaiDon`. | Ca C13–C17, G21, G22 trong `90_kiem_thu_don_hang_diem.sql`. |

Chạy lại từ DB rỗng: 50 + 50 + 18 + 74 + 42 = **234/234 PASS**; cặp 91/92 vẫn đạt (B chờ 16 giây, bị từ chối 50119, KH1 còn 73 điểm).
