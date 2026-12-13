# Privacy

Suisser is a local macOS app. The public source release does not include personal email addresses, verification codes, transfer links, transfer history, download history, cookies, signed URLs, or other personal runtime data.

## Data sent to SwissTransfer

When you upload, the app sends the selected file and the request data required by SwissTransfer’s web flow over HTTPS. The configured sender email may be used for provider verification. SwissTransfer controls its own processing, retention, logs, cookies, email delivery, and terms; consult the provider’s current privacy notice for that processing.

When you download, the app requests transfer metadata and file content from SwissTransfer or its signed HTTPS storage URL. The app supports current `/dl/` and supported legacy `/d/` links. Local history is not uploaded as an analytics database.

## Optional GitHub checks

Update checks are disabled by default. If enabled in Settings, Suisser makes one HTTPS request to the public `giulioschiavo/suisser` GitHub release endpoint at startup and no more than once every 24 hours while the app runs. The request is used to compare the installed version and notify you when a newer release exists. No update is downloaded or installed automatically. As with any HTTPS request, GitHub may receive connection information such as an IP address and may process it under its own terms and privacy policy.

The check does not intentionally send sender email, transfer links, file contents, local history, or GitHub credentials. Disabling the option stops these scheduled checks; a manual check, if selected, still makes a request.

## Data kept on the Mac

- The configured sender email is stored in the app’s local settings data.
- Transfer history is stored locally as a CSV with date/time, selected names, final link, indicative expiry, and status.
- A local email-validation cache may retain the sender email, a provider-issued validation identifier, and confirmation state. The app does not intentionally retain the one-time verification code after use.
- Downloads are stored in the selected folder, defaulting to `~/Downloads/Suisser`. Changing the folder affects future downloads and does not move existing files.
- Clipboard contents, notifications, macOS logs, temporary ZIP files, and partial-download files may exist according to normal macOS behavior.

The optional Chrome integration passes a validated SwissTransfer link to the local app through Chrome native messaging. It is not intended to collect arbitrary browsing history.

## Your choices

You can leave update checks disabled, avoid the optional Chrome extension, use the official SwissTransfer website, delete local settings/history/cache files, and remove downloaded files in Finder. Deleting local data does not delete a remote transfer; manage remote transfers through SwissTransfer where supported.

Do not publish transfer links, email codes, cookies, signed URLs, personal file names, or history files in issues. For security reports, follow [SECURITY.md](SECURITY.md).

This document describes Suisser, not SwissTransfer’s processing. Review the source and release notes before upgrading.
