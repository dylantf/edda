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

Status: basic adapter done; convenience helpers still open.

Once `saga_http` can hand a body reader to user code, Edda can provide small
helpers without bloating `Request`.

- Kept the normal Edda `Request` shape lean. Streaming requests set
  `body: Nothing` and expose the body through `BodyReader`.
- Added `from_streaming_http`, `to_streaming_handler`,
  `to_streaming_handler_with`, `start_streaming`, and `serve_streaming`.
- Re-exported `BodyReader` through Edda's request surface.
- Added an E2E test that starts a streaming Edda app, sends a raw POST, and
  reads the body with `read_body_all!`.
- Still open: decide whether Edda should add convenience helpers like
  streaming `body_bytes` / `body_text` wrappers that buffer through the reader.

This should preserve the current simple route style for apps that only need
buffered bodies.

## 5. Streaming Multipart and Temp Files

After request-body streaming exists, revisit multipart uploads.

- Parse multipart incrementally rather than splitting the full body.
- Keep small text fields in memory.
- Stream file parts to temporary files or caller-provided sinks.
- Add cleanup semantics for success, typed failure, panic, and disconnect.
- Preserve the existing buffered multipart API as a convenience wrapper.

This likely needs a small temp-file abstraction in Saga or the stdlib.

## 6. Streaming Static Files and Downloads

Static files currently read the whole file before responding.

- Add file-to-response streaming for large downloads.
- Preserve current cache validators, content type, `HEAD`, and range behavior.
- Decide whether single-range responses stay buffered initially or stream file
  slices.
- Add E2E tests for large files without asserting the whole payload in memory.

This is response streaming plus file I/O ergonomics.

## 7. Compression Middleware

Compression should wait until request/response streaming semantics are clear.

- Use content negotiation helpers to decide supported encodings.
- Wrap streamed responses by compressing chunks.
- Add `Vary: Accept-Encoding`.
- Avoid compressing already-compressed content types and tiny responses.

This belongs in Edda as middleware, backed by stdlib or bridge compression
primitives.

## 8. WebSockets

Do this after streaming because it needs the same headers-first connection
split.

- In `saga_http`, detect valid WebSocket upgrade requests before normal body
  handling.
- Validate method, `Connection`, `Upgrade`, `Sec-WebSocket-Key`, and
  `Sec-WebSocket-Version`.
- Send `101 Switching Protocols` with `Sec-WebSocket-Accept`.
- Transfer control of the socket to a WebSocket frame loop instead of
  `send_response`.
- Implement frame parsing and encoding: masking, payload lengths, opcodes,
  close, ping/pong, and fragmentation.
- Add limits for frame size, message size, idle timeout, and close handshake.
- Expose a small Edda route helper after the protocol loop exists, for example
  `websocket "/chat" handler`.

WebSocket protocol mechanics should stay below Edda. Edda should only own
routing, request metadata, and ergonomic handler composition.
