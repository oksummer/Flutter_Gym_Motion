## [ERR-20260429-001] powershell_unicode_script_strings

**Logged**: 2026-04-29T00:00:00Z
**Priority**: medium
**Status**: resolved
**Area**: tools

### Summary
PowerShell script with non-ASCII string literals was parsed as mojibake and broke quoted strings in this workspace.

### Error
```text
Unexpected token ... The hash literal was incomplete.
```

### Context
- Command attempted: `powershell -ExecutionPolicy Bypass -File tools\build_template_package.ps1 ...`
- The script contained Chinese literals in arrays and hash maps.

### Suggested Fix
Keep PowerShell automation scripts ASCII-only in this workspace, or explicitly save/run them with a verified UTF-8 workflow before relying on non-ASCII literals.

### Metadata
- Reproducible: yes
- Related Files: tools/build_template_package.ps1

### Resolution
- **Resolved**: 2026-04-29T00:00:00Z
- **Notes**: Replaced script literals with ASCII text and kept Chinese knowledge text in Dart-side JSON generation.

---

## [ERR-20260429-002] compress_archive_custom_extension

**Logged**: 2026-04-29T00:00:00Z
**Priority**: low
**Status**: resolved
**Area**: tools

### Summary
PowerShell `Compress-Archive` refuses custom archive extensions such as `.gmtp`.

### Error
```text
.gmtp is not a supported archive file format. .zip is the only supported archive file format.
```

### Context
- Command attempted: template package build script.
- Package design intentionally uses `.gmtp` as a zip-compatible custom extension.

### Suggested Fix
Create a temporary `.zip` file and rename/move it to the custom extension after compression.

### Metadata
- Reproducible: yes
- Related Files: tools/build_template_package.ps1

### Resolution
- **Resolved**: 2026-04-29T00:00:00Z
- **Notes**: Script now writes `$OutputPath.zip` and moves it to `$OutputPath`.

---
