"""Đối chiếu nguồn draw.io và SVG T07 với DDL; kiểm tra ký hiệu T06.

Khưu Huỳnh Gia Hưng (hungkhuu404), L04, nhóm 07.
Chạy từ repo: python scripts/kiem_tra_hinh_btl2.py
Chỉ dùng thư viện chuẩn; không cần SQL Server hay kết nối mạng.
"""

from collections import Counter
from html import unescape
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
HINH = ROOT / "docs" / "hinh"
NS = {"s": "http://www.w3.org/2000/svg"}


def split_sql(text):
    """Tách dấu phẩy ngoài ngoặc và chuỗi SQL (kể cả dấu nháy kép '')."""
    parts, start, depth, quoted, i = [], 0, 0, False, 0
    while i < len(text):
        ch = text[i]
        if ch == "'":
            if quoted and i + 1 < len(text) and text[i + 1] == "'":
                i += 2
                continue
            quoted = not quoted
        elif not quoted:
            depth += (ch == "(") - (ch == ")")
            if ch == "," and depth == 0:
                parts.append(text[start:i].strip())
                start = i + 1
        i += 1
    return parts + [text[start:].strip()]


def names(text):
    return tuple(x.strip().strip("[]") for x in text.split(","))


def read_ddl():
    tables, fks = {}, []
    paths = [ROOT / "sql/11_ddl_nguoi_dung.sql",
             ROOT / "sql/12_ddl_san_pham.sql", *sorted((ROOT / "sql").glob("13_*.sql"))]
    for path in paths:
        sql = path.read_text(encoding="utf-8-sig")
        sql = re.sub(r"/\*.*?\*/|--[^\n]*", "", sql, flags=re.S)
        for match in re.finditer(r"CREATE\s+TABLE\s+dbo\.(\w+)\s*\((.*?)\)\s*;", sql, re.S | re.I):
            table = match[1]
            assert table not in tables, f"DDL lặp bảng {table}"
            columns, pk, unique = [], (), []
            for item in split_sql(match[2]):
                if item.upper().startswith("CONSTRAINT "):
                    if found := re.search(r"PRIMARY\s+KEY\s*\(([^)]+)\)", item, re.I):
                        pk = names(found[1])
                    if found := re.search(r"UNIQUE\s*\(([^)]+)\)", item, re.I):
                        unique.append(names(found[1]))
                    if found := re.search(
                        r"CONSTRAINT\s+(\w+)\s+FOREIGN\s+KEY\s*\(([^)]+)\)\s*"
                        r"REFERENCES\s+dbo\.(\w+)\s*\(([^)]+)\)", item, re.I
                    ):
                        fks.append((found[1], table, names(found[2]), found[3], names(found[4])))
                else:
                    found = re.match(r"(\w+)\s+(\w+(?:\([\d,\s]+\)|\(MAX\))?)\s+", item, re.I)
                    assert found, f"Không đọc được cột: {table}: {item}"
                    columns.append((found[1], re.sub(r"\s+", "", found[2].upper()),
                                    not bool(re.search(r"\bNOT\s+NULL\b", item, re.I))))
            assert columns and pk, f"Thiếu cột hoặc PK: {table}"
            tables[table] = {"columns": columns, "pk": pk, "unique": unique}
    for fk, source, cols, target, refs in fks:
        assert set(cols) <= {c[0] for c in tables[source]["columns"]}, fk
        assert refs in [tables[target]["pk"], *tables[target]["unique"]], fk
    return tables, fks


def plain(value):
    return unescape(re.sub(r"<[^>]+>", "", value)).strip()


def check_t07(tables, fks):
    cells = ET.parse(HINH / "luoc-do-quan-he-btl2.drawio").findall(".//mxCell")
    heads = [c for c in cells if c.get("kind") == "table"]
    assert Counter(c.get("value") for c in heads) == Counter(tables.keys()), "Danh sách bảng draw.io lệch DDL"
    id_to_table = {c.get("id"): c.get("value") for c in heads}
    svg = ET.parse(HINH / "luoc-do-quan-he-btl2.svg")
    groups = svg.findall('.//s:g[@data-kind="table"]', NS)
    assert Counter(g.get("data-table") for g in groups) == Counter(tables.keys()), "Danh sách bảng SVG lệch DDL"
    svg_tables = {g.get("data-table"): g for g in groups}
    for table, spec in tables.items():
        table_id = next(k for k, v in id_to_table.items() if v == table)
        rows = [c for c in cells if c.get("parent") == table_id and c.get("kind") == "column"]
        fk_cols = {c for _, src, cs, _, _ in fks if src == table for c in cs}
        expected = []
        for col, datatype, nullable in spec["columns"]:
            roles = "/".join(x for x, yes in [("PK", col in spec["pk"]), ("FK", col in fk_cols)] if yes) or "–"
            expected.append(f"{col} | {datatype} {'NULL' if nullable else 'NOT NULL'} | {roles}")
        assert [plain(c.get("value", "")) for c in rows] == expected, f"Cột/kiểu/NULL/PK/FK draw.io: {table}"
        for row, (col, _, _) in zip(rows, spec["columns"]):
            font = int(re.search(r"(?:^|;)fontStyle=(\d+)", row.get("style"))[1])
            assert bool(font & 4) == (col in spec["pk"]), f"Gạch chân PK: {table}.{col}"
            assert bool(font & 2) == (col in fk_cols), f"In nghiêng FK: {table}.{col}"
        sg = svg_tables[table]
        assert sg.find('s:text[@data-kind="title"]', NS).text == table
        svg_rows = sg.findall('s:text[@data-kind="column"]', NS)
        assert ["".join(r.itertext()) for r in svg_rows] == expected, f"Cột SVG: {table}"
        for row, (col, _, _) in zip(svg_rows, spec["columns"]):
            assert (row.get("text-decoration") == "underline") == (col in spec["pk"])
            assert (row.get("font-style") == "italic") == (col in fk_cols)
    expected_fks = Counter(fks)
    arrows = [c for c in cells if c.get("kind") == "foreign-key"]
    actual = []
    for arrow in arrows:
        label = plain(arrow.get("value", ""))
        found = re.fullmatch(r"(F\d{2}) · (\w+)\n(\w+)\(([^)]+)\) → (\w+)\(([^)]+)\)", label)
        assert found, f"Nhãn FK không đọc được: {label}"
        actual.append((found[2], found[3], names(found[4]), found[5], names(found[6])))
        assert id_to_table[arrow.get("source")] == found[3]
        assert id_to_table[arrow.get("target")] == found[5]
        assert "endArrow=block" in arrow.get("style"), f"Thiếu mũi tên: {found[2]}"
    assert Counter(actual) == expected_fks, "FK draw.io lệch DDL (kể cả thứ tự cột)"
    svg_arrows = svg.findall('.//s:path[@data-kind="foreign-key"]', NS)
    svg_fks = []
    for arrow in svg_arrows:
        assert arrow.get("marker-end") == "url(#fk-arrow)"
        svg_fks.append((arrow.get("data-constraint"), arrow.get("data-source"),
                        names(arrow.get("data-columns")), arrow.get("data-target"),
                        names(arrow.get("data-references"))))
    assert Counter(svg_fks) == expected_fks, "FK SVG lệch DDL"
    by_id = {c.get("id"): c for c in cells}
    for i, (name, source, cols, target, refs) in enumerate(fks, 1):
        label_id = f"F{i:02d}-map"
        mapping = f"{source}({', '.join(cols)}) → {target}({', '.join(refs)})"
        assert by_id[label_id].get("value") == mapping, f"Chú giải draw.io: {name}"
        visible = svg.find(f'.//s:g[@id="{label_id}"]/s:text', NS)
        assert visible.text == mapping, f"Chú giải SVG: {name}"
    print(f"T07 PASS: {len(tables)} bảng, {sum(len(t['columns']) for t in tables.values())} cột, "
          f"{len(tables)} PK, {len(fks)} FK; draw.io và SVG khớp DDL.")
    composite = [f for f in fks if len(f[2]) > 1]
    variants = [f for f in composite if f[3] == "BIEN_THE_SAN_PHAM"]
    assert len(tables) == 22 and len(fks) == 26 and len(variants) == 2
    assert {f[1] for f in variants} == {"GIO_HANG", "CHI_TIET_DON_HANG"}
    assert all(f[2] == f[4] == ("MaSanPham", "MaBienTheNoiBo") for f in variants)
    print(f"Có {len(composite)} FK ghép, trong đó đúng 2 FK hai cột trỏ BIEN_THE_SAN_PHAM.")
    for name, source, cols, target, refs in composite:
        print(f"  {name}: {source}({', '.join(cols)}) -> {target}({', '.join(refs)})")


def check_t06(tables):
    cells = ET.parse(HINH / "eerd-btl2.drawio").findall(".//mxCell")
    entities = [c for c in cells if c.get("kind") == "entity"]
    expected = set(tables) - {"SDT_LIEN_LAC", "HINH_ANH_SAN_PHAM", "TEP_DANH_GIA",
                              "GIO_HANG", "AP_DUNG_KHUYEN_MAI"}
    assert Counter(c.get("value") for c in entities) == Counter(expected)
    by_id = {c.get("id"): c for c in cells}
    for name in ["BIEN_THE_SAN_PHAM", "CHI_TIET_DON_HANG", "DIEM_DANH_DANG_NHAP"]:
        assert "double=1" in by_id[name].get("style"), f"Khung đôi: {name}"
        assert by_id[name + "_inner"].get("parent") == name, f"Thiếu khung trong: {name}"
    assert by_id["BIEN_THE_SAN_PHAM_MaBienTheNoiBo"].get("key") == "partial"
    assert by_id["SAN_PHAM_TongSoLuongDaBan"].get("derived") == "1"
    assert "dashed=1" in by_id["SAN_PHAM_TongSoLuongDaBan"].get("style")
    assert by_id["specialization"].get("value") == "o"
    assert by_id["specialization"].get("constraint") == "total,overlapping"
    assert len([c for c in cells if c.get("kind") == "specialization-total"]) == 2
    assert {c.get("target") for c in cells if c.get("kind") == "specialization-child"} == {"KHACH_HANG", "NHAN_VIEN"}
    recursive = [c for c in cells if c.get("relation") == "cha-con"]
    assert len(recursive) == 2 and {c.get("role") for c in recursive} == {"cha", "con"}
    assert all(c.get("source") == "DANH_MUC" for c in recursive)
    assert len([c for c in cells if c.get("multivalued") == "1"]) == 3
    for relation in ["co-bien-the", "bao-gom", "diem-danh"]:
        assert "shape=rhombus" in by_id[relation].get("style")
        assert by_id[relation + "_inner"].get("parent") == relation
    svg = ET.parse(HINH / "eerd-btl2.svg")
    assert Counter(g.get("data-entity") for g in svg.findall('.//s:g[@data-kind="entity"]', NS)) == Counter(expected)
    assert "chưa duyệt" not in " ".join(svg.getroot().itertext()), "Hình còn ghi chưa duyệt"
    derived = svg.find('.//s:g[@id="SAN_PHAM_TongSoLuongDaBan"]/s:ellipse', NS)
    assert derived.get("stroke-dasharray"), "SVG thiếu elip dẫn xuất nét đứt"
    print("T06 PASS: 17 thực thể; 3 thực thể yếu; total/overlapping; 3 thuộc tính đa trị; "
          "TongSoLuongDaBan dẫn xuất; quan hệ danh mục cha đệ quy.")


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    ddl_tables, ddl_fks = read_ddl()
    check_t07(ddl_tables, ddl_fks)
    check_t06(ddl_tables)
