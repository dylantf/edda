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
- [x] OpenAPI named schema components for `Edda.Spec`: named JSON contracts
  emit `components.schemas`, and operations use `$ref`.

## Near-Term Slices

- [x] Run the spec demo through the browser once (`/spec/docs`) and make sure
  Scalar presents operation IDs, summaries, tags, request bodies, components,
  and alternate responses clearly. Terminal check confirms `/spec/docs` serves
  the Scalar shell and `/spec/openapi.json` includes components and `$ref`s;
  browser rendering passed a human check.
- [x] Decide whether `endpoint`, `no_body`, and `json_input` are the
  final names or whether the stable API should use shorter names.
- [x] Add operation-level request/response header metadata for common cases
  such as auth headers, ETags, cache headers, and pagination links.
- [x] Improve typed app-error responses. `returns_error_json` plus
  `handled_by_result_json` carries a JSON error contract into both OpenAPI
  metadata and runtime encoding. `handled_by_result` remains the arbitrary
  `Response` escape hatch.
- [x] Decide whether body decode failures should be documented automatically as
  a default `400` response on spec-owned JSON endpoints.
- [x] Regenerate reference docs with `saga docs --output ./docs/reference` once
  the current source comments settle.

## Framework Polish

- [ ] Add or document a tiny request-ID recipe. The current demo uses
  `monotonic_ms ()`, which works but is visually odd.
- [x] Investigate `saga run` / BEAM Ctrl-C shutdown behavior. This belongs in
  Saga's runner, not Edda: launching `erl` without `+B` lets Ctrl-C open the
  BEAM BREAK prompt and can leave the demo VM listening on port 8080. A minimal
  BEAM test confirmed `erl +Bd -noshell ...` exits on one Ctrl-C. Saga's
  `exec_erl` path now passes `+Bd`; stale saga_http notes that say Ctrl-C must
  use SIGTERM can be cleaned up next time that repo is in hand.
- [ ] Decide whether CSRF helpers belong in Edda. Punted until session/auth/form
  patterns feel settled enough to avoid baking in one policy too early.
- [ ] Decide whether a session abstraction belongs in Edda. Current
  signed-cookie helpers and demo are enough for now.
- [ ] Check whether common app-level middleware stacks deserve a cookbook:
  security headers, CORS, compression, static, JSON APIs, and panic recovery.
- [ ] Do a naming pass over public helpers before any release announcement:
  especially response helpers, parser option helpers, static file helpers, and
  `Edda.Spec`.

## Later / Optional

- [ ] `Edda.Spec` non-JSON expansion. The stabilizing JSON path uses explicit
  `SchemaFor a`, `JsonContract a`, and `JsonDecoderContract a` witnesses, plus
  a narrow JSON-in / JSON-out adapter that supports no-body or one JSON request
  body and still emits ordinary `RouteSchema` values for Edda routing.
  Route-level OpenAPI metadata now covers operation IDs, summaries,
  descriptions, and tags.
- [ ] Model alternate typed statuses, redirects, empty responses, streaming
  responses, file responses, and WebSockets in `Edda.Spec` if they prove useful
  for API docs.
- [ ] Consider OpenAPI security schemes once auth/session examples are more
  settled.
- [ ] Consider OpenAPI codegen or structural record conversion helpers later;
  explicit witnesses are the stable direction for now.
- [ ] Revisit whether the looser `RouteBuilder` path should stay public, become
  an escape hatch with clearer naming, or be replaced by spec-owned endpoints.
- [ ] Router trie or compiled route map. The current linear `choose` is fine for
  small/medium apps; defer until measured.
- [ ] CSRF/session package split if Edda stays closer to a micro-framework than
  a batteries-included framework.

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
