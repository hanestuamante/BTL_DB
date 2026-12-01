"""Reproduce the T21 review at b8bd759 on dedicated SQL Server databases.

Requires the repository mounted read-only at /repo in the named container.
setup creates databases and does not drop existing ones. Run baseline and
same_customer once on freshly seeded databases. Other modes use rollback.
"""
import argparse
import os
import pathlib
import re
import subprocess
import sys
import time

CONTAINER = os.environ.get('T21_REVIEW_CONTAINER', 'codex-t21-review-20261201')
ROOT = pathlib.Path(__file__).resolve().parents[1]
LOG_DIR = ROOT / 'docs' / 'review-t21-evidence'
LOG_DIR.mkdir(exist_ok=True)

def command(db):
    return ['docker', 'exec', '-i', CONTAINER, 'bash', '-c',
            'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -I -b -l 5 -t 60 -f 65001 -w 220 -r1 -d "$1" "${@:2}"', '--', db]

def run(sql, db='T21Review', timeout=100):
    p = subprocess.run(command(db), input=sql.encode('utf-8'), stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, timeout=timeout)
    output = p.stdout.decode('utf-8', 'replace')
    print(output, flush=True)
    if p.returncode:
        raise RuntimeError(f'sqlcmd exit {p.returncode}')
    return output

def setup():
    for attempt in range(30):
        p = subprocess.run(command('master'), input=b'SELECT 1;\nGO\n', capture_output=True, timeout=10)
        if not p.returncode:
            break
        time.sleep(2)
    else:
        raise RuntimeError('SQL Server not ready: ' + p.stdout.decode('utf-8', 'replace'))
    for db in ('T21Review', 'T21Baseline'):
        run(f'CREATE DATABASE [{db}] COLLATE SQL_Latin1_General_CP1_CI_AS;\nGO\n', 'master')
        files = sorted(p for p in (ROOT / 'sql').glob('*.sql') if p.name[:2].isdigit() and int(p.name[:2]) < 90)
        run('\n'.join(f':r /repo/sql/{p.name}\nGO' for p in files), db)
    run("SELECT @@VERSION; SELECT dbo.fn_ThoiDiemVN() AS ThoiDiemVN; SELECT name,is_read_committed_snapshot_on FROM sys.databases WHERE name=DB_NAME();")

def baseline():
    for p in sorted((ROOT / 'sql').glob('90_*.sql')):
        print(f'BASELINE {p.name}', flush=True)
        output = run(f':r /repo/sql/{p.name}\nGO\n', 'T21Baseline')
        if re.search(r'(?m)^FAIL\b', output):
            raise RuntimeError(f'Baseline failed: {p.name}')

def validation():
    run('''
SET NOCOUNT ON;
BEGIN TRAN;
EXEC dbo.sp_ThemBienThe 1, 'ABCDEFGHIJKLMNOPQRST', N'Review', N'T21', 10, 199000;
DECLARE @id INT;
EXEC dbo.sp_TaoDonHang 6, 5, 2, 1,
 N'[{"MaSanPham":1,"MaBienTheNoiBo":"ABCDEFGHIJKLMNOPQRST-INVALID","SoLuong":1}]',
 @MaDonHang=@id OUTPUT;
SELECT 'LONG_KEY_ACCEPTED' AS Test, c.MaSanPham,c.MaBienTheNoiBo,c.SoLuongMua,b.TonKhoRieng
FROM dbo.CHI_TIET_DON_HANG c JOIN dbo.BIEN_THE_SAN_PHAM b
 ON c.MaSanPham=b.MaSanPham AND c.MaBienTheNoiBo=b.MaBienTheNoiBo WHERE MaDonHang=@id;
ROLLBACK;
GO
DECLARE @BeforeOrders INT=(SELECT COUNT(*) FROM dbo.DON_HANG);
BEGIN TRY
 BEGIN TRAN;
 EXEC dbo.sp_TaoDonHang 6,5,2,1,
 N'[{"MaSanPham":5,"MaBienTheNoiBo":"DEN-1M","SoLuong":1.9}]';
 IF @@TRANCOUNT>0 ROLLBACK;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 SELECT 'FRACTIONAL_QUANTITY' AS Test,ERROR_NUMBER() AS ErrorNumber,ERROR_MESSAGE() AS ErrorMessage;
END CATCH;
SELECT COUNT(*)-@BeforeOrders AS NewOrdersAfterInvalidQuantity FROM dbo.DON_HANG;
GO
''')
    run('''
CREATE OR ALTER TRIGGER dbo.trg_ReviewT21_FailLastWrite ON dbo.NHAT_KY_XU_LY_DON AFTER INSERT AS
BEGIN THROW 50998,N'Review T21: fail final write',1; END;
GO
SET NOCOUNT ON;
INSERT dbo.GIO_HANG VALUES (2,5,'DEN-1M',3);
DECLARE @Orders INT=(SELECT COUNT(*) FROM dbo.DON_HANG),
 @Details INT=(SELECT COUNT(*) FROM dbo.CHI_TIET_DON_HANG),
 @Vouchers INT=(SELECT COUNT(*) FROM dbo.AP_DUNG_KHUYEN_MAI),
 @Logs INT=(SELECT COUNT(*) FROM dbo.NHAT_KY_XU_LY_DON),
 @Stock INT=(SELECT TonKhoRieng FROM dbo.BIEN_THE_SAN_PHAM WHERE MaSanPham=5 AND MaBienTheNoiBo='DEN-1M'),
 @Points INT=dbo.fn_TinhDiemKhaDung(2);
BEGIN TRY
 EXEC dbo.sp_TaoDonHang 2,2,2,1,
 N'[{"MaSanPham":5,"MaBienTheNoiBo":"DEN-1M","SoLuong":1}]','GIAM15K',40;
END TRY
BEGIN CATCH
 SELECT 'ROLLBACK_LAST_WRITE' AS Test,ERROR_NUMBER() AS ErrorNumber,
   (SELECT COUNT(*) FROM dbo.DON_HANG)-@Orders AS OrdersDelta,
   (SELECT COUNT(*) FROM dbo.CHI_TIET_DON_HANG)-@Details AS DetailsDelta,
   (SELECT COUNT(*) FROM dbo.AP_DUNG_KHUYEN_MAI)-@Vouchers AS VouchersDelta,
   (SELECT COUNT(*) FROM dbo.NHAT_KY_XU_LY_DON)-@Logs AS LogsDelta,
   (SELECT TonKhoRieng FROM dbo.BIEN_THE_SAN_PHAM WHERE MaSanPham=5 AND MaBienTheNoiBo='DEN-1M')-@Stock AS StockDelta,
   dbo.fn_TinhDiemKhaDung(2)-@Points AS PointsDelta,
   (SELECT SoLuongDuMua FROM dbo.GIO_HANG WHERE MaKhachHang=2 AND MaSanPham=5 AND MaBienTheNoiBo='DEN-1M') AS CartQuantity;
END CATCH;
DROP TRIGGER dbo.trg_ReviewT21_FailLastWrite;
DELETE dbo.GIO_HANG WHERE MaKhachHang=2 AND MaSanPham=5 AND MaBienTheNoiBo='DEN-1M';
GO
''')

def deadlock():
    run('''
CREATE OR ALTER TRIGGER dbo.trg_ReviewT21_PauseCancel ON dbo.DON_HANG AFTER UPDATE AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON i.MaDonHang=d.MaDonHang
            WHERE i.MaDonHang=8 AND i.TrangThaiDon='DA_HUY' AND d.TrangThaiDon<>'DA_HUY')
 BEGIN
  RAISERROR('B_READY',10,1) WITH NOWAIT;
  WAITFOR DELAY '00:00:10';
 END;
END;
GO
''')
    b_sql = '''
SET NOCOUNT ON; SET DEADLOCK_PRIORITY LOW; SET LOCK_TIMEOUT 20000;
BEGIN TRY
 BEGIN TRAN;
 EXEC dbo.sp_CapNhatTrangThaiDon 8,'DA_HUY','KhachHang';
 IF @@TRANCOUNT>0 ROLLBACK;
 PRINT 'B_NO_DEADLOCK';
END TRY BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 SELECT 'B_RESULT' AS Test,ERROR_NUMBER() AS ErrorNumber,ERROR_MESSAGE() AS ErrorMessage;
END CATCH;
GO
'''
    b = subprocess.Popen(command('T21Review'), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    b.stdin.write(b_sql.encode('utf-8'))
    b.stdin.close()
    # sqlcmd can buffer informational messages until a batch ends; start A while
    # B is in the trigger delay rather than using printed output as a barrier.
    time.sleep(1)
    a_sql = '''
SET NOCOUNT ON; SET LOCK_TIMEOUT 20000;
BEGIN TRY
 BEGIN TRAN;
 EXEC dbo.sp_TaoDonHang 2,2,2,1,
 N'[{"MaSanPham":1,"MaBienTheNoiBo":"DEN-L","SoLuong":1}]';
 IF @@TRANCOUNT>0 ROLLBACK;
 PRINT 'A_COMPLETED';
END TRY BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 SELECT 'A_RESULT' AS Test,ERROR_NUMBER() AS ErrorNumber,ERROR_MESSAGE() AS ErrorMessage;
END CATCH;
GO
'''
    a = subprocess.Popen(command('T21Review'), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    a.stdin.write(a_sql.encode('utf-8'))
    a.stdin.close()
    time.sleep(1)
    run('''SELECT session_id, blocking_session_id, wait_type, status
FROM sys.dm_exec_requests WHERE database_id=DB_ID() AND session_id<>@@SPID;
SELECT request_session_id, resource_type, request_mode, request_status
FROM sys.dm_tran_locks WHERE resource_database_id=DB_ID() AND resource_type='KEY';
GO
''')
    a_output = a.stdout.read().decode('utf-8', 'replace')
    print(a_output, flush=True)
    a.wait(timeout=10)
    b_output = b.stdout.read().decode('utf-8', 'replace')
    print(b_output, flush=True)
    b.wait(timeout=10)
    run('DROP TRIGGER dbo.trg_ReviewT21_PauseCancel;\nGO\n')
    if '1205' not in a_output + b_output:
        raise RuntimeError('Deadlock was not reproduced')

def same_customer():
    a = subprocess.Popen(command('T21Review'), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    a.stdin.write(b':r /repo/sql/91_kiem_thu_dong_thoi_phien_a.sql\nGO\n')
    a.stdin.close()
    time.sleep(3)
    output = run(':r /repo/sql/92_kiem_thu_dong_thoi_phien_b.sql\nGO\n', timeout=50)
    print(a.stdout.read().decode('utf-8', 'replace'), flush=True)
    a.wait(timeout=10)
    if 'FAIL' in output or 'PASS' not in output:
        raise RuntimeError('Same-customer concurrency failed')

def status_rollback():
    run('''
CREATE OR ALTER TRIGGER dbo.trg_ReviewT21_FailLastWrite ON dbo.NHAT_KY_XU_LY_DON AFTER INSERT AS
BEGIN THROW 50998,N'Review T21: fail final write',1; END;
GO
SET NOCOUNT ON;
DECLARE @Stock INT=(SELECT TonKhoRieng FROM dbo.BIEN_THE_SAN_PHAM WHERE MaSanPham=1 AND MaBienTheNoiBo='DEN-L'),
 @Points INT=dbo.fn_TinhDiemKhaDung(2),
 @Logs INT=(SELECT COUNT(*) FROM dbo.NHAT_KY_XU_LY_DON);
BEGIN TRY
 EXEC dbo.sp_CapNhatTrangThaiDon 8,'DA_HUY','KhachHang';
END TRY
BEGIN CATCH
 SELECT 'CANCEL_ROLLBACK_LAST_WRITE' AS Test,ERROR_NUMBER() AS ErrorNumber,
   (SELECT TrangThaiDon FROM dbo.DON_HANG WHERE MaDonHang=8) AS OrderStatus,
   (SELECT TonKhoRieng FROM dbo.BIEN_THE_SAN_PHAM WHERE MaSanPham=1 AND MaBienTheNoiBo='DEN-L')-@Stock AS StockDelta,
   dbo.fn_TinhDiemKhaDung(2)-@Points AS PointsDelta,
   (SELECT COUNT(*) FROM dbo.NHAT_KY_XU_LY_DON)-@Logs AS LogsDelta;
END CATCH;
DROP TRIGGER dbo.trg_ReviewT21_FailLastWrite;
GO
''')

def graph():
    sql = '''SELECT TOP (1) CAST(event_data AS XML).query('/event/data/value/deadlock')
FROM sys.fn_xe_file_target_read_file('/var/opt/mssql/log/system_health*.xel', NULL, NULL, NULL)
WHERE object_name='xml_deadlock_report' ORDER BY timestamp_utc DESC;
GO
'''
    p = subprocess.run(command('T21Review') + ['-y','0','-w','65535'],
                       input=sql.encode(), capture_output=True, timeout=15)
    output = p.stdout.decode('utf-8', 'replace')
    print(output, flush=True)
    if p.returncode:
        raise RuntimeError(p.stderr.decode('utf-8', 'replace'))
    found = re.search(r'<deadlock>.*?</deadlock>', output, re.S)
    if not found:
        raise RuntimeError('No deadlock graph found')
    (LOG_DIR / 'deadlock.xml').write_text(found.group(), encoding='utf-8')

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('mode', choices=('setup','baseline','validation','deadlock','same_customer','status_rollback','graph'))
    args = parser.parse_args()
    class Tee:
        def __init__(self, handle):
            self.handle = handle
        def write(self, value):
            sys.__stdout__.write(value)
            self.handle.write(value)
        def flush(self):
            sys.__stdout__.flush()
            self.handle.flush()
    sys.__stdout__.reconfigure(encoding='utf-8')
    with (LOG_DIR / (args.mode + '.log')).open('w', encoding='utf-8') as log:
        sys.stdout = Tee(log)
        try:
            globals()[args.mode]()
        finally:
            sys.stdout = sys.__stdout__
