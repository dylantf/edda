---
title: Edda.Middleware
---

Small wrapper-style middleware helpers.

Edda does not define a `Middleware` type. These helpers cover the common
pure request/response transforms and panic recovery; more advanced behavior
is usually an ordinary wrapper function or an effect handler.

## Types

### GzipStream

```saga
opaque type GzipStream
```

### RequestLog

```saga
record RequestLog {
  method: Method,
  path: String,
  status: Int,
  peer: (String, Int),
  handler_duration_ms: Int
}
```

A completed Edda handler invocation suitable for structured request logging.

`path` is the original request path and deliberately excludes the query
string. Headers and bodies are also omitted to avoid accidentally logging
credentials, cookies, or personal data. `handler_duration_ms` measures only
time spent producing the response; it does not include request upload or
response transmission time.

### CompressionOptions

```saga
record CompressionOptions {
  min_size: Int
}
```

Options for response compression middleware.

## Functions

### use_request_logging

```saga
fun use_request_logging : (RequestLog -> Unit needs {..e}) -> (Request -> Response needs {..e}) -> Request -> Response needs {..e}
```

Emit one structured event after the inner request handler returns.

The sink may use application-owned effects, so Edda does not prescribe a
logging backend. Place this wrapper outside `use_panic_recovery` when
recovered `500` responses should be logged.

### use_request

```saga
fun use_request : (Request -> Request) -> (Request -> Response needs {..e}) -> Request -> Response needs {..e}
```

Transform the request before passing it to a handler.

### use_response

```saga
fun use_response : (Response -> Response) -> (Request -> Response needs {..e}) -> Request -> Response needs {..e}
```

Transform the response produced by a handler.

### default_compression_options

```saga
fun default_compression_options : CompressionOptions
```

Default compression policy.

Buffered responses smaller than 1024 bytes are left alone. Streamed
responses do not have a known size up front, so eligible streams are
compressed whenever the client accepts gzip.

### use_compression

```saga
fun use_compression : (Request -> Response needs {..e}) -> Request -> Response needs {..e}
```

Compress eligible responses with gzip when the request accepts it.

### use_compression_with

```saga
fun use_compression_with : CompressionOptions -> (Request -> Response needs {..e}) -> Request -> Response needs {..e}
```

Compress eligible responses with explicit compression options.

### default_panic_response

```saga
fun default_panic_response : String -> Response
```

Default panic response for `use_panic_recovery`.

This includes the panic message, which is useful during development. Apps
can pass their own recovery function to hide details in production.

### use_panic_recovery

```saga
fun use_panic_recovery : (String -> Response) -> (Request -> Response needs {..e}) -> Request -> Response needs {..e}
```

Catch panics from the inner handler and turn them into responses.

This is opt-in. Place timing/logging wrappers outside this one if they
should observe recovered 500 responses.

