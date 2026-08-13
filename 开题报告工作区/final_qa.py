from pathlib import Path
from zipfile import ZipFile
import hashlib
import json
import sys

from docx import Document


docx_path = Path(sys.argv[1])
reference_path = Path(sys.argv[2])
doc = Document(docx_path)


def all_text(document):
    chunks = [p.text for p in document.paragraphs]
    for table in document.tables:
        for row in table.rows:
            for cell in row.cells:
                chunks.extend(p.text for p in cell.paragraphs)
                for nested in cell.tables:
                    for nested_row in nested.rows:
                        for nested_cell in nested_row.cells:
                            chunks.extend(p.text for p in nested_cell.paragraphs)
    return "\n".join(chunks)


text = all_text(doc)
required = [
    "移动端机器视觉在体操教学中的应用研究",
    "倒立前滚翻",
    "运动生物力学",
    "教育心理学",
    "学校体育",
    "体育教育专业",
    "8周",
    "保持测试",
    "伦理与安全控制",
]
for item in required:
    assert item in text, f"missing required text: {item}"
assert "48" in text, "missing planned sample size"

for item in ["团身前空翻两周", "工业数字相机", "MER2-502", "MASK R-CNN", "落地稳定性测试"]:
    assert item not in text, f"obsolete template text remains: {item}"

assert len(doc.sections) == 1
assert len(doc.tables) == 6
assert text.count("[24]") >= 1

preserve_parts = [
    "word/styles.xml",
    "word/numbering.xml",
    "word/settings.xml",
    "word/theme/theme1.xml",
]


def hashes(path):
    with ZipFile(path) as zf:
        return {
            name: hashlib.sha256(zf.read(name)).hexdigest()
            for name in preserve_parts
            if name in zf.namelist()
        }


reference_hashes = hashes(reference_path)
final_hashes = hashes(docx_path)
preserved = {name: reference_hashes.get(name) == final_hashes.get(name) for name in preserve_parts}

print(json.dumps({
    "sections": len(doc.sections),
    "top_level_tables": len(doc.tables),
    "required_checks": len(required),
    "obsolete_checks": 5,
    "preserve_part_hashes_equal": preserved,
}, ensure_ascii=False, indent=2))
