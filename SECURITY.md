# Security Policy

## Supported versions

PC Toolbox is a single-branch project; the latest commit on `main` is supported.

## Reporting a vulnerability

Please **do not** open a public issue for security problems.

Use GitHub's private vulnerability reporting: go to the repository's **Security** tab and
click **Report a vulnerability**. Include:

- a description of the problem and its impact,
- steps to reproduce,
- affected file/endpoint,
- a suggested fix if you have one.

You can expect an initial response within a few days. Credit will be given in the fix
unless you prefer to stay anonymous.

## Scope and threat model

PC Toolbox is meant for a **trusted local network**:

- By default it listens on all interfaces on the chosen port with **no authentication**.
  Anyone who can reach the port can upload/download/delete files, read and write the PC
  clipboard, read system stats, and run the disk tidy-up action on folders you point it at.
- Setting a PIN (`"pin"` in `config/settings.json` or `-Pin`) protects all `/api/*`
  endpoints except `/api/info` and file downloads with a session token obtained from
  `/api/auth`. The static UI itself stays public by design. The PIN is stored in plain
  text in `config/settings.json`; use a long random PIN if the network is not trusted.
- It must never be exposed directly to the internet. Put it behind a trusted VPN if you
  need remote access.
- Uploaded files land in `files/`. Filenames are sanitized and existing files are not
  overwritten.

Reports about missing authentication on a public network are considered known design
limitations; reports about path traversal, command injection, or similar are in scope and
very welcome.
