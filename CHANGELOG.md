# Changelog

All notable changes to PC Toolbox are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and this project uses [Semantic Versioning](https://semver.org/). The version
matches the `version` field returned by `GET /api/info`.

## 1.3.0 - 2026-12-06

### Added

- Resumable (chunked) uploads: `init`, `chunk`, `status`, `finalize` and `cancel`
  endpoints, so large files survive a dropped connection.
- File search on the PC (`/api/search`) with a search panel in the UI and
  download of a found file (`/api/search/download`).
- Indonesian/English strings for the new panels.

### Verified

- Self test: 20/20 pass.

## 1.2.1 - 2026-12-06

### Changed

- README documents the existing PC control tab (live screen, click, typing,
  hotkeys) and phone-to-PC notifications (`/api/notify`).

## 1.2.0 - 2026-12-06

First public release.

### Added

- **Send**: file sharing phone ↔ PC over Wi-Fi - drag & drop upload with per-file
  progress, download, delete, "open folder in Explorer", QR code for the phone URL.
- **Clipboard**: read the PC clipboard from the phone and send text back to it.
- **Monitor**: live CPU, RAM, GPU, network, uptime, processes and disk usage.
- **Clean**: disk space report, duplicate file finder (size + MD5), and folder
  tidy-up by file type with a safe preview.
- **PIN lock** (optional): protects the API and downloads with a session token.
- **Bilingual UI**: Indonesian and English, switchable in the header.
- **Dark mode** following the system theme.
- **PWA manifest**: add the page to the phone home screen.
- **ZIP downloads**: download all shared files, or only the selected ones, as one ZIP.
- **Offline QR codes**: generated in the browser, no external service.

### Changed

- The HTTP server handles requests in parallel STA worker runspaces, so large
  transfers no longer block the monitor or clipboard tabs.
- File downloads are streamed in chunks instead of being loaded into memory.

### Security

- Optional PIN authentication for all API endpoints except `/api/info`; the
  service is still intended for trusted local networks only (see SECURITY.md).

### Notes

- Versions 1.0.0 and 1.1.0 were internal development milestones and were never
  published.
