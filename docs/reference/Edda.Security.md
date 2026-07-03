---
title: Edda.Security
---

# Edda.Security

Security header helpers are small, opt-in wrappers plus an app-root default
policy.

`create_app` applies `SecurityHeadersDefaults` automatically. Use
`use_security_headers_policy SecurityHeadersNone` to opt out, or
`SecurityHeadersCustom config` to provide an explicit policy.

```saga
create_app
|> use_security_headers_policy SecurityHeadersNone
```

For subtree wrapping, use `use_security_headers` with a
`SecurityHeadersConfig`.

The default policy emits:

- `X-Content-Type-Options: nosniff`
- `X-Frame-Options: SAMEORIGIN`
- `Referrer-Policy: strict-origin-when-cross-origin`

HSTS is disabled by default because it is an HTTPS deployment policy. Custom
configs can enable `Strict-Transport-Security`.
