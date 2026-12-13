# Security

Please do not post private transfer URLs, verification codes, cookies, sender settings, signed download URLs, or history files in public issues. Contact the repository owner privately through the available contact on the [GitHub profile](https://github.com/giulioschiavo). No dedicated security response service or SLA is offered.

## Scope and release notes

Suisser is an independent client for a third-party service. This document is a focused release-scope review, not a penetration test, comprehensive audit, security certification, or guarantee that the provider or every supported environment is secure.

- The public package is intended to exclude runtime settings, validation caches, histories, personal downloads, and private transfer data.
- Sender email is user-configured and is not intended to contain a maintainer’s personal address.
- Browser input is restricted to HTTPS SwissTransfer `/d/` and `/dl/` UUID links before native messaging is invoked.
- The bundled Chrome extension and its native host are optional. Review the extension and remove it from Chrome when no longer wanted.
- Storage and download destinations are required to use HTTPS; downloads validate transfer paths, expected sizes, isolated destinations, and partial-file cleanup.
- Existing files are not overwritten by downloads, and changing the default download folder does not move existing files.
- History is written only after the app receives and validates a final transfer link.
- The Universal app contains `arm64` and `x86_64` slices and has a macOS 13 minimum. Upload/download behavior was exercised on Apple Silicon; the Intel slice was compiled, signed, and inspected but not run on a physical Intel Mac.
- Optional GitHub update checks are off by default, run only at startup and at most every 24 hours when enabled, notify only when a newer release is found, and never install automatically.

## Reporting

Before reporting a problem, remove private URLs, email addresses, codes, cookies, tokens, file names, and local paths from logs. Include the app version/build, macOS version, CPU architecture, whether update checks or the Chrome extension were enabled, and a minimal reproducible description.

Do not attempt to bypass SwissTransfer authentication, quotas, malware scanning, rate limits, geographic restrictions, or other provider controls. Report provider-side behavior through the provider’s supported channels when appropriate.
