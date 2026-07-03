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
- [x] Content negotiation for `Accept` and `Accept-Encoding`.
- [x] Middleware ergonomics: ordinary wrapper functions, `use_request`,
  `use_response`, and contextual-effect examples.
- [x] Security headers default policy and `use_security_headers` wrapper, with
  app-level `use_security_headers_policy` opt-out/customization.
- [x] In-process `Std.Test` harness covering router, requests, responses,
  JSON, CORS, static files, signed cookies, middleware, and specs.

## Near-Term Slices

- [ ] Panic recovery helper: decide whether `with_panic_recovery` should move
  from demo pattern into a small library helper.
- [ ] Request URL shape: decide whether Edda should expose a richer URL/request
  target record instead of `path`, `original_path`, and raw `query`.
- [ ] Language/content negotiation follow-up: parse `Accept-Language` and add
  helpers that set `Vary` consistently.
- [ ] Docs pass: make guide/reference pages match the current API after the
  router, app, middleware, forms, static, and signed-cookie work.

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
- [ ] E2E testing harness. Current tests are in-process; browser/server tests
  may be useful later for demos, uploads, sessions, and static files.

## Hard Stuff

- [ ] Streaming request bodies. Needed for large uploads, backpressure, and
  avoiding fully buffered multipart parsing.
- [ ] Streaming multipart/temp-file story with cleanup semantics.
- [ ] Response streaming polish beyond the raw `saga_http` response shape.
- [ ] Compression middleware, likely tied to streaming and content negotiation.
- [ ] WebSocket or upgrade support, if Edda grows beyond HTTP request/response.
- [ ] Production-grade file serving details: directory listings policy, stronger
  cache controls, additional range behavior, and platform edge cases.
