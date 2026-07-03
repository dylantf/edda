---
title: Edda.Middleware
---

Small wrapper-style middleware helpers.

Edda does not define a `Middleware` type. These helpers cover the common
pure request/response transforms and panic recovery; more advanced behavior
is usually an ordinary wrapper function or an effect handler.

## Functions

### use_request

```saga
fun use_request : Request -> Request -> Request -> Response needs {..e} -> Request -> Response needs {..e}
```

Transform the request before passing it to a handler.

### use_response

```saga
fun use_response : Response -> Response -> Request -> Response needs {..e} -> Request -> Response needs {..e}
```

Transform the response produced by a handler.

### default_panic_response

```saga
fun default_panic_response : String -> Response
```

Default panic response for `use_panic_recovery`.

This includes the panic message, which is useful during development. Apps
can pass their own recovery function to hide details in production.

### use_panic_recovery

```saga
fun use_panic_recovery : String -> Response -> Request -> Response needs {..e} -> Request -> Response needs {..e}
```

Catch panics from the inner handler and turn them into responses.

This is opt-in. Place timing/logging wrappers outside this one if they
should observe recovered 500 responses.

