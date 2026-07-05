# Streaming and WebSockets Implementation Journey

This plan keeps protocol mechanics in `saga_http` and framework ergonomics in
Edda. Streaming comes first; WebSockets wait until the lower-level connection
and body lifecycle is ready.

## 1. Expose Response Streaming in Edda

Status: done.

`saga_http` already has `ResponseBody.Streamed` and `Http.stream`.

- Added an Edda response helper, `stream`, that forwards to
  `SagaHttp.Http.stream`.
- `Chunked` is re-exported from Edda so routes can import the streaming
  response helper and `write_chunk!` capability from the same public surface.
- Added a demo route that writes multiple chunks with visible markers.
- Added an E2E test that verifies `Transfer-Encoding: chunked`, no
  `Content-Length`, and the expected chunked body bytes.

This did not require `saga_http` changes.

## 2. Split Request Parsing Into Headers First

Status: done.

Request streaming requires `saga_http` to stop fully buffering the body before
calling the handler.

- Introduced an internal parsed-head type containing method, target, version,
  headers, peer, body framing, and any already-read body bytes.
- Kept current `parse_request` as the buffered compatibility path.
- Added a lower-level parse function that reads through headers and validates
  framing without consuming the full body.
- Preserved existing limits and failures: header caps, bad framing,
  `Expect: 100-continue`, unsupported versions, and malformed targets.

This is the main prerequisite for both request streaming and HTTP upgrades.

## 3. Add a Request Body Reader Capability

Status: done.

Model request body consumption as an explicit capability instead of embedding
feature-heavy state in Edda's `Request`.

- Added a `BodyReader` effect in `saga_http`.
- Provides `read_body_chunk!`, `read_body_all!`, and `discard_body!`.
- Supports both `Content-Length` and `Transfer-Encoding: chunked` behind the
  same reader surface.
- Enforces `max_body_size`, `read_timeout_ms`, and `total_body_timeout_ms`
  while reading.
- Handles leftovers deliberately so keep-alive and pipelining policy
  remain correct.

The buffered `Request.body : Maybe BitString` path remains available through
the existing `parse_request` flow.

## 4. Add Edda Request Streaming Helpers

Status: done for the basic buffered-helper layer.

Once `saga_http` can hand a body reader to user code, Edda can provide small
helpers without bloating `Request`.

- Kept the normal Edda `Request` shape lean. Streaming requests set
  `body: Nothing` and expose the body through `BodyReader`.
- Added `from_streaming_http`, `to_streaming_handler`,
  `to_streaming_handler_with`, `start_streaming`, and `serve_streaming`.
- Re-exported `BodyReader` through Edda's request surface.
- Added `streaming_body_bytes` and `streaming_body_text` as explicit helpers
  for handlers that want to buffer the remaining streamed request body.
- Added an E2E test that starts a streaming Edda app, sends a raw POST, and
  reads the body with `streaming_body_text`.

This should preserve the current simple route style for apps that only need
buffered bodies.

## 5. Streaming Multipart and Temp Files

Status: in progress.

After request-body streaming exists, revisit multipart uploads. Keep this split
into narrow steps so parser semantics, public API shape, temp-file lifecycle,
and compatibility wrappers do not collapse into one large change.

### 5.1 Streaming Parser, No Temp Files

Status: basic implementation done and covered end-to-end.

- Reads from `BodyReader` and parses multipart boundaries incrementally.
- Does not buffer file parts into `MultipartFormValues`.
- Keeps text parts buffered with existing multipart limits.
- Exposes file parts as chunks through a local `MultipartSink` effect and
  caller-provided sink handler.
- Preserves quoted parameter and extended filename behavior from the buffered
  parser.
- Adds `stream_multipart` / `stream_multipart_with` as the first public API
  surface for this path.
- Covered by an in-process parser test and a raw HTTP E2E upload through
  `start_streaming`.

### 5.2 Public Edda API Shape

Status: usable, still intentionally local to Edda.

- Current route-level API is `stream_multipart req initial on_text on_file`.
- Pass each file part's field name, raw client filename, sanitized filename
  when safe, headers, and content type.
- Avoid returning a `MultipartFormValues`-style object for streaming files,
  because that implies buffering.
- Callbacks are effect-polymorphic, so route code can allocate resources or
  update local state while parts are discovered.
- Current `on_file` returns a `Handler MultipartSink`. Keep this bespoke
  until a more general stdlib sink shape is clearly needed.

### 5.3 Temp-File Convenience Layer

Status: cleanup pass done.

- Added `stream_multipart_to_temp_files` and
  `stream_multipart_to_temp_files_with`.
- Files are written through an Edda-local Erlang bridge as raw bytes, not UTF-8
  strings.
- Returned values include text entries plus temp-file metadata: field name,
  client filename, sanitized filename when safe, content type, path, headers,
  and final byte size.
- Added `delete_multipart_temp_files`; temp files are caller-owned after a
  successful parse.
- The temp-file helper now deletes files created during parser/write failures
  before returning the error.
- Covered by an in-process parser test and a raw HTTP E2E upload through
  `start_streaming`.
- Still open: scoped cleanup helpers for user callback panics or early exits,
  if that API proves useful. Disconnect cleanup belongs lower in the streaming
  runtime once request cancellation semantics exist.

### 5.4 Buffered Compatibility Wrapper

Status: decided for now.

- Preserve the existing `multipart_values req` API and behavior.
- Keep the current buffered implementation separate for now. It is stable,
  tested, and does not require `BodyReader`.
- Revisit reimplementing the buffered parser on top of the streaming parser
  only if duplicate parser behavior starts to drift.
- Keep existing size-limit errors stable unless we deliberately redesign them.

## 6. Streaming Static Files and Downloads

Status: first pass done.

Static files have both buffered and opt-in streaming surfaces.

- Added `file_stream_response`, `file_stream_response_with_headers`,
  `file_stream_response_as`, and `file_stream_response_as_with_headers`.
- Added `static_dir_streaming` and `static_dir_streaming_with` as chunked
  siblings of the existing buffered directory helpers.
- Streaming static responses use file metadata plus chunked reads through an
  Edda-local Erlang bridge, avoiding full-body reads for successful responses.
- Preserves path validation, inferred content types, `Last-Modified`, weak
  ETags, `If-None-Match`, `If-Modified-Since`, `If-Range`, `HEAD`, and single
  byte ranges. Streamed ETags use the same size/checksum format as buffered
  responses, computed incrementally in the static bridge.
- Single ranges stream as `206 Partial Content` with `Content-Range` and
  chunked transfer encoding.
- Covered by in-process tests and raw HTTP E2E tests for full-file and range
  responses.

This is response streaming plus file I/O ergonomics.

## 7. Compression Middleware

Status: first pass plus HTTP coverage done.

- Added `use_compression` and `use_compression_with`.
- Supports gzip through an Edda-local Erlang zlib bridge.
- Uses `Accept-Encoding` negotiation helpers and emits
  `Vary: Accept-Encoding` for eligible responses.
- Compresses buffered text-ish responses above `CompressionOptions.min_size`.
- Wraps streamed responses by installing a gzip `Chunked` handler around the
  original producer.
- Removes stale `ETag` and `Content-Length` headers from compressed responses.
- Avoids already-encoded responses, non-200 responses, binary-looking content
  types, and buffered responses below the size threshold.
- Covered by middleware tests for buffered gzip, negotiation skip, binary
  content skip, and executing a compressed streamed producer.
- Covered by a raw HTTP E2E test that verifies gzip response headers and body
  bytes over the socket.

Still open: brotli/zstd support and richer content-type policy.

## 8. WebSockets

Status: basic protocol and Edda adapter implemented.

- `saga_http` detects valid WebSocket upgrade requests before normal body
  handling.
- Upgrade validation covers method, `Connection`, `Upgrade`,
  `Sec-WebSocket-Key`, and `Sec-WebSocket-Version`.
- Successful upgrades send `101 Switching Protocols` with
  `Sec-WebSocket-Accept`.
- The socket is transferred to a WebSocket frame loop instead of
  `send_response`.
- Frame parsing and encoding covers masking, payload lengths, core opcodes,
  close, ping/pong, and fragmented messages.
- Runtime options expose limits for frame size, message size, idle timeout, and
  close handshake behavior.
- Edda exposes `websocket "/chat" handler` and `websocket_with options ...`.
- Edda's adapter owns route matching and request metadata; `saga_http` owns the
  WebSocket protocol.
- Edda has a demo `/ws/echo` route and an E2E test that performs a raw HTTP
  upgrade and decodes the echoed WebSocket frame.

Remaining polish:

- Add higher-level examples only when real app code demands them.

WebSocket protocol mechanics should stay below Edda. Edda should only own
routing, request metadata, and ergonomic handler composition.
