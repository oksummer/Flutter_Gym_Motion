from __future__ import annotations

import json
import hashlib
import sys
import zipfile
from pathlib import Path

from docx import Document
from docx.oxml.ns import qn


def twips(value):
    return None if value is None else int(value)


def para_data(p):
    return {
        "style": p.style.name if p.style else None,
        "text": p.text,
        "alignment": None if p.alignment is None else int(p.alignment),
        "left_indent": twips(p.paragraph_format.left_indent),
        "right_indent": twips(p.paragraph_format.right_indent),
        "first_line_indent": twips(p.paragraph_format.first_line_indent),
        "space_before": twips(p.paragraph_format.space_before),
        "space_after": twips(p.paragraph_format.space_after),
        "line_spacing": str(p.paragraph_format.line_spacing),
        "runs": [
            {
                "text": r.text,
                "font": r.font.name,
                "size_pt": None if r.font.size is None else r.font.size.pt,
                "bold": r.bold,
                "italic": r.italic,
                "east_asia": (
                    r._element.rPr.rFonts.get(qn("w:eastAsia"))
                    if r._element.rPr is not None
                    and r._element.rPr.rFonts is not None
                    else None
                ),
            }
            for r in p.runs
        ],
    }


def table_data(table):
    return {
        "rows": len(table.rows),
        "cols": len(table.columns),
        "style": table.style.name if table.style else None,
        "cells": [
            [
                {
                    "text": cell.text,
                    "paragraphs": [para_data(p) for p in cell.paragraphs],
                }
                for cell in row.cells
            ]
            for row in table.rows
        ],
    }


def main():
    src = Path(sys.argv[1])
    out = Path(sys.argv[2])
    doc = Document(src)
    data = {
        "source": str(src.resolve()),
        "sha256": hashlib.sha256(src.read_bytes()).hexdigest(),
        "paragraphs": [para_data(p) for p in doc.paragraphs],
        "tables": [table_data(t) for t in doc.tables],
        "sections": [],
        "styles": [],
        "package_parts": [],
    }
    with zipfile.ZipFile(src) as package:
        for info in sorted(package.infolist(), key=lambda item: item.filename):
            payload = package.read(info.filename)
            data["package_parts"].append(
                {
                    "path": info.filename,
                    "size": info.file_size,
                    "sha256": hashlib.sha256(payload).hexdigest(),
                }
            )
    for i, section in enumerate(doc.sections):
        data["sections"].append(
            {
                "index": i,
                "page_width": twips(section.page_width),
                "page_height": twips(section.page_height),
                "top_margin": twips(section.top_margin),
                "bottom_margin": twips(section.bottom_margin),
                "left_margin": twips(section.left_margin),
                "right_margin": twips(section.right_margin),
                "header_distance": twips(section.header_distance),
                "footer_distance": twips(section.footer_distance),
                "header": [para_data(p) for p in section.header.paragraphs],
                "footer": [para_data(p) for p in section.footer.paragraphs],
                "header_tables": [table_data(t) for t in section.header.tables],
                "footer_tables": [table_data(t) for t in section.footer.tables],
            }
        )
    for style in doc.styles:
        if style.type == 1:
            data["styles"].append(
                {
                    "name": style.name,
                    "font": style.font.name,
                    "size_pt": None if style.font.size is None else style.font.size.pt,
                    "bold": style.font.bold,
                    "italic": style.font.italic,
                    "alignment": None
                    if style.paragraph_format.alignment is None
                    else int(style.paragraph_format.alignment),
                }
            )
    out.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
