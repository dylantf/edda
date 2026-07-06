# Edda Work List

This is the working agenda for implementation slices. Keep durable API design
and rationale in `planning/design.md`; keep this file focused on what is done,
next, deferred, or intentionally punted.

## Recently Finished

- [x] Core router semantics: `route`, `choose`, `group`, `mount`, path params,
  match traces, group fallthrough, 405/Allow, OPTIONS, and HEAD behavior.
- [x] App root builder: `create_app`, `use_routes`, `use_port`, `use_config`,
  `use_options`, `use_server_events`, `start`, `wait`, and `serve`.
- [x] Request parser options effect for URL-encoded and multipart parser limits.
- [x] URL-encoded forms and query decoding with `FormValues`.
- [x] Buffered multipart parser with text/file parts, filename sanitizing,
  quoted parameters, extended filename parameters, and size limits.
- [x] Cookies, cookie options, signed cookies, checked signed-cookie setters,
  rotating cookie secrets, and session-cookie presets.
- [x] CORS wrapper with preflight support, credentials, exposed headers, and
  wildcard-origin handling.
- [x] Static directory/file serving with content type, cache validators,
  `Last-Modified`, `ETag`, `HEAD`, and single byte ranges.
- [x] Content negotiation for `Accept`, `Accept-Encoding`, and
  `Accept-Language`, plus `Vary` response helpers.
- [x] Request URL shape with preserved `RequestTarget`, `original_url`,
  `original_path`, raw `query`, `scheme`, `host`, `hostname`, and `port`.
- [x] Middleware ergonomics: ordinary wrapper functions, `use_request`,
  `use_response`, and contextual-effect examples.
- [x] Security headers default policy and `use_security_headers` wrapper, with
  app-level `use_security_headers_policy` opt-out/customization.
- [x] Panic recovery wrapper: `use_panic_recovery` and
  `default_panic_response`, used by the error demo.
- [x] Edda response streaming helper and demo route backed by
  `SagaHttp.Http.stream`, with raw HTTP E2E coverage for chunked framing.
- [x] Headers-first request parsing and `BodyReader` in `saga_http`, with
  Edda `start_streaming`/`serve_streaming` adapters,
  `streaming_body_bytes`/`streaming_body_text`, and E2E coverage for streamed
  request bodies.
- [x] In-process `Std.Test` harness covering router, requests, responses,
  JSON, CORS, static files, signed cookies, middleware, and specs.
- [x] HTTP E2E test harness using Rata against a real Edda server, covering
  forms, signed sessions, static files, and CORS preflights.
- [x] Docs pass covering guide pages and core reference pages for the current
  router, app, request/response, forms, cookies, static, JSON, and middleware
  APIs.

## Near-Term Slices

- [ ] Pick the next feature slice.

## Deferred / Optional

- [ ] CSRF helpers for form apps. Punted until session/auth/form patterns feel
  settled enough to avoid baking in one policy too early.
- [ ] Session abstraction. Current signed-cookie demo is enough for now; avoid
  turning Edda into a full auth/session framework unless repeated app code
  demands it.
- [ ] `Edda.Spec` redesign. It remains an experimental sidecar after Saga
  removed `Generic`, user-defined derives, fundeps, and `Symbol`.
- [ ] JSON/spec typed response promise. Revisit whether specs should carry JSON
  encoders or another witness so response/spec mismatch stays type-safe.

## Hard Stuff

- [x] Streaming and WebSockets implementation journey. Follow
  `planning/streaming-websockets.md`: response streaming, basic request
  streaming, streaming multipart/temp-file uploads, streaming static files,
  compression, and basic WebSocket routing are implemented.
- [x] Streaming multipart/temp-file story with cleanup semantics.
- [x] Compression middleware, tied to streaming and content negotiation.
- [x] Basic WebSocket routing backed by `saga_http` upgrade support.
- [x] Production-grade file serving policy pass: disabled root indexes return
  404, decoded control bytes are rejected, single range edge cases are covered,
  unsupported multi-ranges are explicitly ignored, and cache-control helpers
  cover common policies.
