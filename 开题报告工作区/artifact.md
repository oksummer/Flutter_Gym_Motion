# 开题报告模板执行契约

## Reference

- Retained reference: `C:\Users\zcxcq\Documents\Program Project\Flutter Gym Motion\开题报告工作区\template_source.docx`
- Original legacy file: `C:\Users\zcxcq\Desktop\张传祥-开题报告.doc`
- SHA-256: `190cae38b7704aa7559444758ddea994c01066e059163930801a8d6c2c060756`
- Reference pages: 19; sections: 1.
- Evidence: `template_inspection.json`, `template_style_evidence.json`, `template-render/page-1.png` through `page-19.png`.
- The retained reference remains read-only; final output must use a different path.

## Page system

- A4 portrait: 8.27 × 11.69 in (11906 × 16838 EMU units reported by python-docx).
- Margins: left/right 1.25 in; top/bottom 1.00 in.
- One continuous section; no different first page, odd/even page treatment, header, or visible footer.
- Body content is enclosed in institutional single-cell bordered tables. Page breaks flow naturally within those cells.

## Typography and paragraph roles

- Cover: centered institutional title block, black Chinese display type; research title is bold and centered; administrative fields use aligned underlines.
- Explanation page: widely spaced centered heading, then two indented explanatory paragraphs.
- Main body: black Song-style Chinese body text with Times New Roman for Latin characters and numerals; justified; approximately 12 pt; 1.5-line rhythm; first-line indentation around two Chinese characters.
- Section labels and numbered subheads: left aligned, bold, same family, slightly stronger hierarchy than body text.
- Reference list: compact hanging/left-aligned entries, smaller rhythm than main prose.
- Schedule and approval forms: centered labels, explicit table borders, vertically centered cells.

## Lists and tables

- Preserve all six top-level tables and their border geometry.
- Tables 0–2 are one-cell bordered content containers for purpose/significance, research review, and methods/results/references.
- Table 3 is the 3-column schedule form; preserve title/header rows and use the last row for the four planned stages.
- Table 4 is the one-cell measures/budget container; replace obsolete industrial-camera content with mobile-teaching instruments and a modest budget table.
- Table 5 is the institutional review/signature form and is preserve-only.
- Lists in body cells may use numbered paragraph text because the retained template itself uses that institutional pattern; do not introduce a second visual system.

## Components and content flow

1. Cover page with institution, form name, research title, executor, supervisor, team, college, and form date.
2. Institutional instructions page.
3. Purpose and significance.
4. Domestic/overseas research status and trends.
5. Research methods, expected results, references.
6. Stage schedule.
7. Main measures, instruments, and budget.
8. Review, attendee, conclusion, department, and college signature form.

## Slot map

- `word/document.xml`, cover paragraphs 4–5: preserve exact research title; no rewrite.
- `word/document.xml`, cover paragraphs 11–14: preserve student/supervisor/team/college values unless explicitly instructed; these are administrative fields, not research prose.
- `word/document.xml`, cover paragraph 19: editable form date; update to current proposal date.
- `word/document.xml`, table 0 cell (0,0): full rewrite with sports-led purpose/significance.
- `word/document.xml`, table 1 cell (0,0): full rewrite with gymnastics teaching, biomechanics, educational psychology, school PE, and mobile vision research review.
- `word/document.xml`, table 2 cell (0,0): full rewrite with research design, participants, intervention, measurement, validation, statistics, ethics, expected results, and references.
- `word/document.xml`, table 3 row 2 cells: rewrite schedule content and dates while retaining the three-column form.
- `word/document.xml`, table 4 cell (0,0): full rewrite with experiment scale, instruments, safety resources, software, and budget.
- `word/document.xml`, table 5: preserve-only.
- Existing obsolete research images and nested tables inside tables 0–4 may be removed; no research image is required for the revised proposal.

## Package preservation

- Full path/size/SHA-256 inventory is recorded in `template_inspection.json` under `package_parts`.
- Preserve-only: `[Content_Types].xml`, package relationships, theme, styles, numbering, settings, font table, web settings, headers/footers (if any), document properties, and institutional review-table structure.
- Editable: `word/document.xml`; obsolete unreferenced media may remain in the package but must not render.
- Relationship deletion is not required; avoid altering unrelated package parts.

## Fidelity and quality gates

- Cover, instructions, borders, margins, page size, and institutional review form remain recognizably identical to the reference.
- No obsolete content about multi-somersault landing, industrial cameras, or competition-video grouping may remain visible.
- No claim that the mobile program measures ground reaction force, joint torque, injury risk, or clinically valid 3D kinetics.
- Final content must foreground gymnastics pedagogy and sports science; software is limited to assistive acquisition, phase alignment, feedback, and record keeping.
- Render the final DOCX through Microsoft Word to PDF, rasterize every page, and inspect every final page at 100% for clipping, overflow, broken borders, blank pages, and glyph substitution.
