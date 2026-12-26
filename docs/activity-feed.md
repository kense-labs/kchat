# Server-side Activity feeds

KChat fetches ActivityBar feeds in the kfik gateway. Desktop clients call the
authenticated endpoint `/kchat/v1/activity/feed?source=github|x` and never
connect to the upstream feed during a normal signed-in session.

Configure the sources in the gateway environment.

```sh
KCHAT_ACTIVITY_GITHUB_URL=https://github.com/kense-labs/kchat/commits/main.atom
KCHAT_ACTIVITY_X_URL=https://example.net/kchat-x-feed.xml
```

Only the `github` and `x` source names are accepted. The proxy rejects private
network access, caps each response at 512 KiB, parses at most eight entries,
uses a 4.5 second upstream timeout, and caches successful results in Redis for
five minutes. A stale copy is retained for one hour when the upstream is
temporarily unavailable.

Use an official X API endpoint or a feed proxy that you operate and are
authorized to access. The gateway does not bypass login controls or anti-bot
systems.
