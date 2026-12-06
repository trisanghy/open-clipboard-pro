# Open-source notices and release review / Thông báo mã nguồn mở

Repository: trisanghy/open-clipboard-pro; branch: `main`. Reviewed 2026-12-06.

**First-party licensing:** MIT present (inherited Keep Screen On contributor notice retained). Do not overwrite existing copyright notices or infer a license for unidentified material.

## Findings from current source documentation and manifests
README identifies Swift/AppKit/SwiftUI on macOS and C++/Win32 on Windows without Electron or .NET. No clipboard-lab/Package.swift found. Audit native linked libraries, bundled images/sounds/fonts and Windows runtime components; Apple/Microsoft system APIs are not an open-source grant. Keep original inherited copyright notice and verify additional contributors.

## Distribution obligations
Preserve exact upstream copyright, license and NOTICE files. Record versions, source URLs, resolved transitive dependencies and actual shipped binaries/assets; provide corresponding source and replacement/relinking rights where required by copyleft terms. Verify model, font, artwork and media rights separately. A build tool does not automatically become a shipped dependency. Existing published binaries are not certified by this document.

**Status: initial inventory; full artifact-level review and any missing license texts remain pending.**
