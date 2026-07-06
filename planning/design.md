# Edda — Design Notes

A small web framework for Saga, sitting on top of [`saga_http`](https://github.com/dylantf/saga_http).
This is a living document — design decisions, open questions, and rationale
captured as we go.

## Goals

- **Minimal-ish.** Closer to Express or Hono than to Phoenix. More than a
  bare router, but not opinionated about databases, ORMs, templating, etc.
- **Composable parts.** Easy to plug pieces together. Few hard requirements
  about how an app is structured.
- **Lean on Saga's strengths.** Effects, handlers, row polymorphism,
  exhaustive pattern matching — the framework should feel like a natural
  use of the language, not a transplant of a JS/Python framework.

## The boundary with `saga_http`

`saga_http`'s entry point is:

```saga
pub fun serve : Config -> (Request -> Response) -> Result ShutdownHandle String
  needs {Process, Actor SupMsg, Monitor, Timer, Server}
```

Edda wraps this with an app root:

```saga
pub fun create_app : App
pub fun use_routes : (Request -> Response needs {RequestParserConfig}) -> App -> App
pub fun use_port : Int -> App -> App
pub fun use_server_events : Handler Http.Server -> App -> App
pub fun start : App -> Result RunningApp String
pub fun wait : RunningApp -> Unit
pub fun serve : App -> Result Unit String
```

`Edda.serve` installs Edda's default request parser options and Saga's
`beam_actor` handler, then blocks until the server shuts down. Apps that want
startup logging or metrics use `start` and do that work in the `Ok` branch
before calling `wait`. Apps that care about server events configure a handler
with `use_server_events`; if unset, Edda falls back to `discard_events`. Edda
does not install stdio or log by default. The lower-level `to_handler` helpers
still exist for code that wants direct `saga_http` lifecycle control.

### Request and Response wrapping

We define our own `Edda.Request` rather than passing `SagaHttp.Request`
through. It should stay lean: raw-ish HTTP facts plus routing facts, not every
parsed convenience a web app might want. Reasons:

- `Edda.Request` carries route params and a `matches : List RouteMatch` trace,
  populated by the router as `:name` segments match. `SagaHttp.Request` has no
  notion of route params or nested route matches.
- It carries `original_path` alongside `path` so that `group` and `mount`
  can strip the matched prefix from `path` while the original remains
  accessible to handlers that need it (logging, correlation).
- It is the place for URL/routing/header/body facts. Parsed query strings,
  cookies, form bodies, auth state, and app-specific context should be helper
  functions or effects unless they become truly universal.

The request shape is now:

```saga
type RequestTarget =
  | OriginTarget String (Maybe String)
  | AbsoluteTarget String
  | AuthorityTarget String
  | AsteriskTarget

record Request {
  method: Method,
  path: String,            # current matcher view
  target: RequestTarget,   # original HTTP request-target shape
  original_url: String,    # request-target rendered as a URL-ish string
  original_path: String,   # original request path
  scheme: Maybe String,    # present for absolute-form targets
  host: Maybe String,      # host header or absolute/authority target host
  hostname: Maybe String,  # host without port
  port: Maybe Int,
  query: Maybe String,     # raw query, if present
  matches: List RouteMatch,
  params: List (String, String),
  headers: List (String, String),
  body: Maybe BitString,
}

record RouteMatch {
  pattern: String,
  path: String,
  params: List (String, String),
}
```

`RequestTarget` mirrors the HTTP request-line forms exposed by `saga_http`:
origin-form for normal browser requests, absolute-form for proxy-style
requests, authority-form for `CONNECT`, and asterisk-form for server-wide
`OPTIONS *`. Edda normalizes the common pieces into `original_url`, `path`,
`query`, `host`, `hostname`, and `port` so route handlers do not need to parse
the target themselves.

`params` is a list rather than a dict so nested matches can preserve duplicate
names and ordering. The `param` helper returns the innermost matching value for
ergonomic route handlers.

Query and cookie parsing should be explicit:

```saga
header        : String -> Request -> Maybe String
header_values : String -> Request -> List String
query_params  : Request -> List (String, String)
query_param   : String -> Request -> Maybe String
query_values  : Request -> Result FormValues UrlEncodedError needs {RequestParserConfig}
query_value   : String -> Request -> Result (Maybe String) UrlEncodedError needs {RequestParserConfig}
cookies       : Request -> List (String, String)
cookie        : String -> Request -> Maybe String
```

Apps can call these inline, apply pure request transforms before routing, or
install parsed values as route-specific effects at the boundary. Avoid an
untyped extension bag unless the language gives us a clean typed story.

The raw helpers keep values raw and preserve duplicate keys/order. Decoded
query/form helpers use `FormValues`, a text-only ordered multi-map with
`form_get`, `form_get_all`, `form_append`, `form_set`, and `form_delete`.

We currently **do not** wrap `Response` — saga_http's `text`, `bytes`,
and `stream` constructors are perfectly usable. Edda can still add small
helper modules for common response shapes (JSON, HTML, redirects, headers)
without inventing a second response type.

### The boundary helpers

```saga
pub fun create_app : App
pub fun use_routes : (Request -> Response needs {RequestParserConfig}) -> App -> App
pub fun use_options : RequestParserOptions -> App -> App
pub fun use_config : Http.Config -> App -> App
pub fun use_port : Int -> App -> App
pub fun use_server_events : Handler Http.Server -> App -> App
pub fun start : App -> Result RunningApp String
pub fun wait : RunningApp -> Unit
pub fun serve : App -> Result Unit String

pub fun from_http  : Http.Request -> Request
pub fun to_handler : (Request -> Response needs {RequestParserConfig, ..e})
                 -> Http.Request -> Response needs {..e}
pub fun to_handler_with : RequestParserOptions
                      -> (Request -> Response needs {RequestParserConfig, ..e})
                      -> Http.Request -> Response needs {..e}
```

The simplest usage is one line:

```saga
create_app
|> use_routes router
|> use_port 8080
|> serve
```

`serve` installs Edda's default request parser options and Saga's BEAM actor
handler. `start` returns once the listener is bound, so startup logs live
naturally in the caller's `Ok` branch before `wait`. Server events are handled
by the configured `use_server_events` handler; if none is configured, Edda uses
`discard_events`. `to_handler_with` is the lower-level parser policy escape
hatch for apps that intentionally work directly with `saga_http`.

## Routes and composition

Saga records cannot carry effect rows, so a route can't be a record of
`{ method, path, handler }`. Function types **can** carry rows, so routes
are functions composed via combinators in the Giraffe/Hono style.

Middleware remains ordinary function composition, not a separate stack type.
Small helpers cover the pure cases:

```saga
app
|> use_request rewrite_request
|> use_response add_common_headers
```

Anything with custom control flow, short-circuiting, request-scoped context, or
typed capabilities should stay as a normal wrapper function or Saga effect
handler at the relevant boundary.

Request-scoped context should be modeled as local effects installed at the app
or sub-app boundary. The session demo now parses the signed session cookie at
the `/session` boundary and exposes it through `SessionContext`, keeping
session state out of `Request` while still making authenticated routes explicit
in their `needs` row.

### The `Skip` effect

A route handler is a function that either produces a response or signals
"I don't match — try the next one." That's an effect:

```saga
effect Skip {
  fun skip : Unit -> a
}
```

A route's type is therefore:

```saga
Request -> Response needs {Skip, ..e}
```

where `..e` is whatever the inner handler needs.

### The core combinators

```saga
type Method = GET | POST | PUT | DELETE | PATCH | OPTIONS | HEAD | CustomMethod String

# Attach a method + path matcher to a handler.
fun route : Method -> String -> (Request -> Response needs {..e})
         -> Request -> Response needs {Skip, ..e}

# Try each route in order; if one skips, fall through to the next.
fun choose : List (Request -> Response needs {Skip, ..e})
          -> Request -> Response needs {..e}
```

`choose` discharges `Skip` by trying the next route in its list when one
skips. If no path matches, it falls back to `not_found` (404). If a path matches
but no route accepts the request method, it returns `405 Method Not Allowed`
with an `Allow` header. Matched paths also get automatic `OPTIONS`, and `HEAD`
can use `GET` routes with the response body stripped.

```saga
let app = choose [
  route GET  "/users"     list_users,
  route POST "/users"     create_user,
  route GET  "/users/:id" show_user,
]
```

### Grouping and mounting

Two flavors of nesting:

**`group`** — inline grouping with shared effects. Sub-routes share the
parent's effect row.

```saga
fun group : String -> List (Request -> Response needs {Skip, ..e})
         -> Request -> Response needs {Skip, ..e}

let app = choose [
  group "/users" [
    route GET  "/"     list_users,
    route POST "/"     create_user,
    route GET  "/:id"  show_user,
  ],
]
```

If the prefix matches but no sub-route matches, `group` skips so the
outer `choose` can keep trying later routes. It is prefix composition,
not namespace ownership.

**`mount`** — attach a sub-app at a prefix. Useful when a sub-app uses a
different handler stack (admin DB pool, mock auth in tests), inherits a shared
root handler stack, or is its own module.

```saga
fun mount : String -> (Request -> Response needs {..e})
         -> Request -> Response needs {Skip, ..e}

fun admin_app : Request -> Response
admin_app req = (choose [...]) req with { admin_db, log, audit }

let app = choose [
  mount "/admin" admin_app,
  mount "/api"   api_app,
]
```

### Path stripping

Both `group` and `mount` strip the matched prefix from `req.path` before
handing the request down. Sub-app authors think in relative paths.
`req.original_path` always carries the unmodified path.

### Path parameters

Stringly-typed. Pattern segments starting with `:` capture into the
ordered params list:

```saga
route GET "/users/:id" show_user

fun show_user : Request -> Response
show_user req = case param "id" req {
  Just id -> text 200 $"showing user {id}"
  Nothing -> text 400 "missing id"
}
```

Params accumulate across nesting:

```saga
group "/users/:id" [
  route GET "/posts" list_user_posts,   # `id` visible in inner handler
]
```

`Request.matches` also accumulates a `RouteMatch` for each successful
`group`, `mount`, and `route`, preserving the matched pattern, consumed path,
and captures from that level.

#### Future exploration

Two angles worth prototyping after v1:

- **Typed combinator DSL** (Servant-ish): `route GET (lit "/users" / int "id") show_user`
  with the handler typed as `Int -> Request -> Response`. Slick but
  Saga lacks HLists, so variadic-args plumbing needs design work. Also
  interacts awkwardly with grouping — each `group` would change the
  inner handler's expected arg list.
- **Path-as-effects**: describe the path as a sequence of effect
  operations (`lit!`, `next_int!`) that can be run with two handlers —
  one to extract the pattern for registration, another to parse a real
  request. Conceptually elegant; needs care so the "register" handler
  doesn't run the full route body.

Users can pattern-match on `req.path` themselves as an escape hatch at
any time.

## Middleware: three shapes

There's no `Middleware` type in Edda. What people call middleware in
other frameworks splits cleanly into three patterns here, each just
function composition or effect handling. The framework provides the
primitives; users compose them.

### 1. Wrap functions

A wrap is a function that takes a handler and returns a wrapped handler.
Uniform pre/post around every request flowing through it.

```saga
fun with_logging : (Request -> Response needs {..e})
                -> Request -> Response needs {Stdio, ..e}
with_logging inner req = {
  println $"--> {method_str req.method} {req.original_path}"
  let resp = inner req
  println $"<-- {resp.status}"
  resp
}
```

Wraps can short-circuit (don't call `inner`), modify the response,
perform any effects they need, and compose with each other:

```saga
with_logging (with_timing app) req
```

Use wraps for cross-cutting concerns that should apply uniformly:
request logging, timing, CORS headers, gzip, panic recovery,
security headers, body-size guards, or a header guard like
`require_api_key`.

### 2. Opt-in effect handlers

Routes declare capabilities they need via `needs`; the boundary
provides handlers. Different routes can need different effects.

```saga
fun account : Request -> Response needs {Auth}
account _ = {
  let user = current_user! ()
  text 200 $"account page for {user}"
}
```

Handlers can short-circuit by not calling `resume`:

```saga
current_user () = case find_header "x-user" req.headers {
  Just "alice" -> resume "Alice"
  Just "bob"   -> resume "Bob"
  _            -> text 401 "unauthorized"   # don't resume → 401 is the result
}
```

Use opt-in effects for capabilities specific routes need: DB access,
email sending, feature flags, structured logging that emits domain
events, auth that varies per route, anything you'd want to swap in tests.

### 3. Ambient context handlers

Same shape as opt-in effects, but the handler is installed *per request*
inside the user's boundary function, so it can close over the request:

```saga
fun handle : Http.Request -> Response
handle hr = {
  let req = from_http hr
  let rid = gen_request_id ()
  app req with {
    request_id   () = resume rid,
    current_user () = case find_header "x-user" req.headers {
      Just "alice" -> resume "Alice"
      Just "bob"   -> resume "Bob"
      _            -> text 401 "unauthorized"
    },
  }
} with console
```

Routes pull values from these handlers:

```saga
fun whoami : Request -> Response needs {ReqCtx}
whoami _ = {
  let rid = request_id! ()
  text 200 $"your request id: {rid}"
}
```

Use ambient context for request-scoped values: current user, request id,
parsed JWT claims, feature flag set, anything that's "the same for this
request, different across requests."

### When to reach for which

| Shape | Lives at | Use when |
| --- | --- | --- |
| Wrap function | `fun outer inner = ... ; outer (inner app) req` | Uniform behaviour for everything under it; cross-cutting; no per-route variation |
| Opt-in effect | `with { ... }` at the boundary | A capability some routes need; swap for tests; varies by environment |
| Ambient context | `with { ... }` inside the boundary, closing over `req` | Request-scoped values pulled by routes that opt in |

The smell test: "should every request get this?" → wrap. "Should the
route declare it needs this?" → opt-in effect. "Does this value depend
on the request itself?" → ambient context.

The three compose freely. A real app might have wraps for
logging/timing/CORS, opt-in effects for DB and auth, and ambient
context for the request ID and current user.

## Capability-based routing

Saga's effect system gives us capability-based routing for free. Each
route's `needs` clause is its capability declaration, enforced at
compile time:

```saga
fun list_users : Request -> Response needs {Db, Log}
fun read_pii   : Request -> Response needs {Db, Log, Auth, PII}
```

The second route can't accidentally skip auth, can't accidentally log
PII outside the PII handler, can't read from anywhere except what its
declared effects allow. The first route physically cannot access `PII`
because it didn't ask for it.

This is honest at the **route** level — pure routes and effectful routes
coexist in the same `choose` list, each declaring only what it actually
uses. The router doesn't force a uniform effect set across the app.

(See [Notes on the compiler interaction](#notes-on-the-compiler-interaction)
below for why this took a few rounds to land.)

## JSON

Lives in `Edda.Json`. Built on `saga_json`'s `ToJson` / `FromJson` traits.
Application records now use explicit hand-written impls; Saga no longer has
user-defined derives through `Generic`.

### Encoding: `json`

```saga
pub fun json : Int -> a -> Response where {a: ToJson}
```

Sets `Content-Type: application/json` and serializes via `Encode.serialize`.

```saga
import SagaJson.Encode as Encode
import SagaJson.Encode (ToJson)

record User { id: Int, name: String }

impl ToJson for User {
  to_json u =
    Encode.object [("id", to_json u.id), ("name", to_json u.name)]
}

fun show : Request -> Response
show _ = json 200 (User { id: 1, name: "Alice" })
```

Lists, `Maybe`, tuples, and the primitive types all have built-in
`ToJson` impls, so `json 200 [u1, u2, u3]` works without ceremony.

### Decoding: `body_json` + `BodyError`

```saga
pub type BodyError =
  | NoBody
  | NotUtf8
  | JsonError J.Error

pub fun body_json : Request -> Result a BodyError where {a: FromJson}
pub fun body_error_response : BodyError -> Response
```

`BodyError` keeps body-level problems (missing, not UTF-8) distinct
from JSON-level ones (malformed, wrong shape) so the 400 message can
say something useful. Saga needs an annotation on the call to pick the
right `FromJson` impl:

```saga
case (body_json req : Result CreateUser BodyError) {
  Err e -> body_error_response e
  Ok input -> json 201 (created_from input)
}
```

`body_error_response` is a reasonable default: it flattens the
`InvalidShape` path into a JSON-pointer-ish string (`/email`, `/address/zip`)
so clients see exactly where their payload went wrong. Apps with a
structured error envelope can write their own mapping.

### Two error-handling shapes

Routes that decode bodies tend to end up in one of two patterns,
demonstrated in `Demo.JsonApi`:

**Inline match.** Keep the failure path in the route body. Best when a
handful of routes parse bodies and each wants its own response shape.

```saga
fun create_user : Request -> Response
create_user req = case (body_json req : Result CreateUser BodyError) {
  Err e -> body_error_response e
  Ok input -> ...
}
```

**Per-app effect.** Declare a `Body` effect, route declares it in
`needs`, the boundary handler maps decode failures to a response once.
Best when many routes share the same body type and the same 400
behavior.

```saga
effect Body { fun decode_create_user : Unit -> CreateUser }

fun create_user : Request -> Response needs {Body}
create_user _ = {
  let input = decode_create_user! ()
  ...  # happy path only
}

# at the boundary
app req = ... with {
  decode_create_user () = case (body_json req : Result CreateUser BodyError) {
    Ok v -> resume v
    Err e -> body_error_response e
  }
}
```

Edda intentionally ships only the primitive (`body_json`) and the
default mapping (`body_error_response`). The effect pattern is just
the [opt-in effect handler](#2-opt-in-effect-handlers) shape applied
to body decoding — there's nothing framework-specific to add.

## Response and body helpers

The core response type should stay `SagaHttp.Http.Response`. `saga_http`
already provides the primitive response body shapes:

```saga
text   : Int -> String -> Response
bytes  : Int -> List (String, String) -> BitString -> Response
stream : Int -> List (String, String) -> (Unit -> Unit needs {Chunked}) -> Response
```

Edda's job is a thin ergonomic layer for web-framework conveniences, not a
replacement response system.

Core response helpers now available:

- `html : Int -> String -> Response`, setting `Content-Type: text/html; charset=utf-8`.
- `empty_response : Int -> Response`, an arbitrary empty response.
- `no_content : Response`, a 204 with an empty body.
- `redirect : Int -> String -> Response`, setting `Location`.
- `bytes : Int -> BitString -> Response`, without setting a default content type.
- `status : Int -> Response -> Response`.
- `with_header : String -> String -> Response -> Response`.
- `with_headers : List (String, String) -> Response -> Response`.
- `replace_header : String -> String -> Response -> Response`.
- `content_type : String -> Response -> Response`.
- `octet_stream : Int -> BitString -> Response`.
- Cookie helpers: `set_cookie`, `set_cookie_with`, `delete_cookie`,
  `delete_cookie_with`, plus `CookieOptions` for `Path`, `Domain`,
  `Expires`, `Max-Age`, `HttpOnly`, `Secure`, and `SameSite`. Names and values
  are percent-encoded, checked variants validate cookie names, and
  `SameSite=None` automatically emits `Secure`.

Core request body helpers now available:

- `body_bytes : Request -> Result BitString RequestBodyError`.
- `body_text : Request -> Result String RequestBodyError`.
- `require_content_type : String -> Request -> Result Unit ContentTypeError`.
- `form_values : Request -> Result FormValues FormError needs {RequestParserConfig}`
  for `application/x-www-form-urlencoded` using ambient parser options.
- `form_values_with : UrlEncodedOptions -> Request -> Result FormValues FormError`
  for explicit URL-encoded max total bytes, field count, field-name bytes, and
  field-value bytes. `query_values_with` and `query_value_with` use the same
  options record for decoded query strings.
- `form_value : String -> Request -> Result (Maybe String) FormError needs {RequestParserConfig}`.
- `multipart_values : Request -> Result MultipartFormValues MultipartError needs {RequestParserConfig}`
  for buffered `multipart/form-data` bodies using ambient parser options.
- `multipart_values_with : MultipartOptions -> Request -> Result MultipartFormValues MultipartError`
  for explicit max total bytes, part count, part bytes, text bytes, and file
  bytes. `default_multipart_options` now uses a protective buffered default:
  10 MiB total/part/file, 1000 parts, and 64 KiB text parts.
- `multipart_value`, `multipart_text`, and `multipart_file` helpers for pulling
  individual values out of `MultipartFormValues`.
- `sanitize_filename : String -> Maybe String` validates client-provided
  filenames as safe basenames without rewriting ordinary characters such as
  spaces.
- Cookie request helpers live in core now as parsers, not stored `Request`
  fields: `cookies : Request -> List (String, String)` and
  `cookie : String -> Request -> Maybe String`.

Still worth adding:

- Richer upload policy for filenames, header parameter edge cases, and large
  streaming uploads.

Shared decode policy now composes through `RequestParserConfig`. `to_handler`
installs default parser options, `to_handler_with` installs custom app-wide
options, and `with_request_parser_options` is still available for sub-apps or
tests. Default helpers (`form_values`, `query_values`, and `multipart_values`)
read the ambient app policy; `*_with` helpers remain pure explicit overrides
for route-local exceptions.

CORS lives in the wrap-function family rather than route matching:

```saga
use_cors : CorsConfig -> (Request -> Response needs {..e}) -> Request -> Response needs {..e}
```

The first version handles preflight `OPTIONS` requests, adds
`Access-Control-*` headers to normal responses, and keeps policy explicit.
`CorsConfig` covers origins, methods, request headers, exposed response
headers, credentials, and max age. If credentials are enabled with wildcard
origins, Edda echoes the request origin instead of emitting `*`.

## Endpoint specs and OpenAPI

`Edda.Spec` is the optional route-contract layer for JSON APIs that want
OpenAPI output. The primary API remains the small function-combinator surface in
`Edda`: `route`, `choose`, `group`, and `mount`.

The reason to keep `Edda.Spec` separate is practical: ordinary Edda routes
should stay lightweight, while spec-owned routes can opt into explicit
schema/encoder/decoder witnesses and OpenAPI metadata. The strict JSON endpoint
adapter is the recommended path for documented JSON APIs; the looser
`RouteBuilder` path remains available as an escape hatch while we finish
modeling non-JSON and multi-status cases.

The typed response promise should stay honest. Plain `responds` is metadata
only; it records a status/content pair but does not prove the handler returns
that shape. Typed helpers such as `responds_success_json_contract` now take an
explicit `JsonContract a` witness, and `performed_by` unifies that same `a`
with the handler's `TypedResponse a`, so that specific path keeps schema and
handler return type coupled.

Schemas are explicit now that Saga no longer has `Generic`, user-defined
derives, fundeps, or `Symbol`. The preferred object path mirrors Kraken's typed
record builders:

```saga
fun user_schema : SchemaFor User
user_schema =
  build Schema User { id: int_schema, name: string_schema }
```

This checks field count and field types against the record constructor. It does
not itself encode values. The normal path is to pair the schema with the type's
hand-written `ToJson` impl:

```saga
fun user_contract : JsonContract User
user_contract = json_contract_for user_schema

route GET "/users/:id"
|> responds_success_json_contract Success user_contract "The user"
|> performed_by show_user
```

Handlers can then use `ok_json user_contract user`, so the OpenAPI schema and
runtime encoder are tied to the same type witness. `json_contract schema
custom_encoder` remains available for route-local or versioned encoders. This
still does not prove the encoder exactly matches the schema, and in this loose
helper style it does not force the handler to use the same contract value it
documented.
`schema_for raw_json_schema` exists as an assertion-style escape hatch for
unusual schemas, but it can lie.

Named contracts are the normal OpenAPI path:

```saga
fun user_contract : JsonContract User
user_contract = named_json_contract_for "User" user_schema
```

Named schemas are emitted once under `components.schemas`, and operation bodies
or responses refer to them with `$ref`. Anonymous contracts still inline their
schema, which keeps one-off response shapes lightweight.

Request bodies use a sibling decoder witness rather than overloading
`JsonContract`. That keeps response-only DTOs from needing `FromJson`:

```saga
fun create_user_contract : JsonDecoderContract CreateUser
create_user_contract = named_json_decoder_contract_for "CreateUser" create_user_schema

route POST "/users"
|> json_body_contract create_user_contract "User fields"
|> responds_success_json_contract Created user_contract "Created user"
|> performed_by create_user
```

Handlers can decode with `body_json_contract create_user_contract req`, so the
documented request schema and runtime decoder are tied to the same request body
type. As with responses, the compiler checks the type witness and the
`FromJson` impl, not semantic equality between decoder behavior and schema
metadata.

The stricter experiment is a JSON-in / JSON-out endpoint adapter:

```saga
fun create_user : Request -> CreateUser -> User
create_user _ input =
  User { id: 3, name: input.name }

endpoint POST "/users"
|> json_input create_user_contract "User fields"
|> returns_json Created user_contract "Created user"
|> handled_by create_user
```

This still produces a normal `RouteSchema`, so `as_route` hands matching,
`choose`, `group`, middleware, and HEAD/OPTIONS behavior back to Edda's router.
The spec layer only owns the adapter between `Request` and the domain handler:
decode with the stored endpoint input, call the handler, then encode with the
stored response contract. Endpoint input can currently be either no body
(`no_body`, passed to the handler as `()`) or one JSON body
(`json_input`). That solves same-contract usage for the happy JSON path
because the handler returns `User`, not `TypedResponse User`, and never chooses
a response contract itself.

Spec-owned JSON endpoints automatically document a plain-text `400` response
for body decode failures because their runtime adapter already maps those
failures through `body_error_response`. If the endpoint declares `BadRequest`
with `responds_with`, that explicit metadata wins.

`returns_error_json` plus `handled_by_result_json` lets domain handlers return
`Result output err` where successful outputs are encoded by the stored success
contract and errors are encoded by the stored error contract. That ties the
documented error schema and runtime error encoder to the same value for the
common one-status JSON error case.

`handled_by_result` remains the escape hatch for domain errors that need custom
or multi-status `Response` mapping. In that looser form, extra response
metadata is declared with `responds_with`, but the compiler does not prove that
the mapper returns one of those documented shapes.

Route-level OpenAPI operation metadata is attached after the route is built:

```saga
endpoint GET "/users"
|> no_body
|> returns_json Success users_contract "All users"
|> handled_by list_users
|> operation_id "listUsers"
|> summary "List users"
|> tag "Users"
```

These helpers modify `RouteSchema`, so they work for both the stricter endpoint
adapter and the looser `route ... |> performed_by ...` builder. They do not
affect runtime dispatch; they only enrich OpenAPI output.

Operation-level header metadata follows the same pattern:

```saga
endpoint GET "/users"
|> no_body
|> returns_json Success users_contract "All users"
|> handled_by list_users
|> requires_header "Authorization" string_schema "Bearer token"
|> optional_header "If-None-Match" string_schema "Cache validator"
|> returns_header "ETag" string_schema "Entity tag"
```

Request headers emit OpenAPI header parameters. Response headers are attached
to documented response statuses with `returns_header`, `response_header`, or
`responds_with_header`. This is documentation only; validation should be an
explicit later wrapper rather than a side effect of declaring metadata.

Current limits before calling this fully stable: it only covers no-body or one
JSON request body and one JSON success response, and it does not yet strongly
model app errors,
alternate typed statuses, redirects, empty responses, streaming, files, or
WebSockets. Keep the looser `RouteBuilder` path for those edge cases while the
stricter endpoint adapter proves itself.

## Open questions

### Router data structure

Currently a linear list matched top-to-bottom (via `choose`). Fine for
small/medium apps. Could upgrade to a trie of path segments for faster
lookup and natural prefix grouping. Defer until measured.

### Route miss semantics

Implemented: `route` now distinguishes "path did not match" from "path matched
but method did not". `choose` keeps trying later routes after a method miss, but
if nothing handles the request it can return protocol-aware fallbacks:

- no path matched: `404 not_found`;
- path matched but method missed: `405 Method Not Allowed`;
- `Allow` lists the matched route methods, adds implicit `HEAD` for `GET`, and
  adds automatic `OPTIONS`;
- `OPTIONS` for a matched path returns `204` with `Allow`;
- `HEAD` can use a `GET` route and strips the response body.

Mounted sub-apps remain opaque `Request -> Response` values, so their internal
method semantics are owned by the mounted app.

### Better request IDs

The demo uses `monotonic_ms ()` which is a large negative number —
correct but ugly. Real apps want UUIDv7, an atomic counter via `Std.Ref`,
or a Hex package via FFI. Not a framework concern, but worth a recipe
in docs.

### Boundary helper defaults

`to_handler` now installs Edda's default request parser options. Apps that need
custom URL-encoded or multipart limits use `to_handler_with`; apps with
unrelated ambient context can still write their own boundary with `from_http`.

### Static files

Static files are now in core:

- `file_response : String -> Response needs {File}` serves a known filesystem
  path with inferred content type. Buffered file responses emit
  `Content-Length`, a weak `ETag`, `Last-Modified`, and
  `Accept-Ranges: bytes`.
- `file_response_with_headers : List (String, String) -> String -> Response needs {File}`
  serves a known filesystem path with inferred content type and extra response
  headers.
- `file_response_as : String -> String -> Response needs {File}` serves a known
  filesystem path with an explicit content type.
- `file_response_as_with_headers : List (String, String) -> String -> String -> Response needs {File}`
  serves a known filesystem path with an explicit content type and extra
  response headers.
- `static_dir : String -> String -> Request -> Response needs {Skip, File}`
  serves files from a root directory under a URL prefix. It decodes `%XX` path
  segments and rejects traversal (`.`, `..`, decoded slashes, backslashes, and
  ASCII control bytes). It accepts `GET` and `HEAD`, stripping the response
  body for `HEAD`. It also handles `If-None-Match`, `If-Modified-Since`, single
  `Range: bytes=...` requests, and `If-Range` against the generated weak ETag
  or `Last-Modified` date. Unsupported multi-range requests are ignored and
  receive the full response body.
- `static_dir_with : StaticOptions -> String -> String -> Request -> Response needs {Skip, File}`
  adds explicit static-directory policy. `StaticOptions` currently supports an
  optional `Cache-Control` value and optional root index file. The default
  policy tries `index.html` and emits no cache header. If `index_file` is
  `Nothing`, directory-root requests return 404.
- Cache policy helpers include `with_static_cache_control`,
  `without_static_cache_control`, `static_no_cache`, `static_no_store`,
  `static_public_cache`, and `static_immutable_cache`.
- `file_stream_response`, `file_stream_response_as`, and their
  `_with_headers` variants stream known filesystem paths without buffering the
  whole successful response body.
- `static_dir_streaming` and `static_dir_streaming_with` provide chunked static
  directory serving while preserving path validation, validators, `HEAD`, and
  single byte range behavior.

MIME detection covers common text, image, font, audio, video, archive, and web
asset extensions, falling back to `application/octet-stream`.

Directory listings remain out of scope.

### Streaming files and large responses

`saga_http` supports chunked responses with a `Chunked` effect inside the stream
producer. Edda exposes this through `stream`, `start_streaming`, file-stream
responses, streaming static directories, gzip compression wrapping streamed
responses, and streaming request-body adapters backed by `BodyReader`.

Still worth a later design pass: server-sent events, long-lived response
streams, richer cancellation semantics, and cleanup hooks after partial writes.

### Multipart forms and uploads

Buffered multipart parsing is now in core through `MultipartFormValues`, whose
values can be `MultipartText` or `MultipartFileValue`. It parses the existing
buffered request body, preserves duplicate field names, preserves per-part
headers, and keeps file bodies as `BitString`.

Smoke-tested from the demo form on June 27, 2026:

```text
caption = a tiny upload
filename = blog-kitten-nursery-operation-kindness.jpg
content_type = image/jpeg
bytes = 52285
```

URL-encoded size limits are now implemented through `UrlEncodedOptions`,
`RequestParserConfig`, `to_handler_with`, `with_request_parser_options`,
`query_values_with`, and `form_values_with`. The default ambient policy caps
total input at 64 KiB, fields at 1024, field names at 1024 bytes, and field
values at 16 KiB.

Multipart size limits are now implemented through `MultipartOptions` and
`multipart_values_with`, with `RequestParserOptions` bundling URL-encoded and
multipart policy for app-wide installation. The default policy caps total
buffered input, each part, and each file at 10 MiB, caps text parts at 64 KiB,
and caps part count at 1000. Apps can set any dimension to `Nothing` when they
intentionally want no Edda-level limit.

`sanitize_filename` is available for upload hygiene. It preserves ordinary
filename characters, including whitespace, but rejects empty names, `.`/`..`,
path separators, and ASCII control bytes. Apps should still choose their own
storage paths and not trust `MultipartFile.filename` as a path.

Header parameter parsing now handles quoted values, semicolons inside quoted
values, escaped quoted-pair bytes such as `\"` and `\\`, and `filename*=`
extended encoding. This is shared by `Content-Type` boundary parsing and
multipart `Content-Disposition` fields. When both `filename*` and `filename`
are present, Edda prefers the decoded extended value and falls back to
`filename` if the extended value is invalid.

Streaming multipart parsing is also implemented for large uploads:

- `stream_multipart` and `stream_multipart_with` parse incrementally from
  `BodyReader`, keep text fields buffered, and stream file chunks into a
  route-provided `MultipartSink`.
- `stream_multipart_to_temp_files` and
  `stream_multipart_to_temp_files_with` write file parts to caller-owned temp
  paths and return metadata.
- `delete_multipart_temp_files` removes temp files after the app is done with
  them. Parser/write failures clean up files created before the error.

Remaining multipart polish: scoped cleanup helpers for callback panics or early
exits, if real app code needs that shape.

### Security helpers

Security policy should stay explicit and composable, mostly as response/request
helpers or wrap functions rather than router magic. Implemented slices:

- signed-cookie helpers and presets;
- checked cookie setters for invalid cookie names;
- security header defaults, opt-out, custom policy, and `use_security_headers`
  wrapping.

Likely useful later slice:

- CSRF helpers for form apps.

Security headers are default-on at `create_app`, with `SecurityHeadersNone` and
`SecurityHeadersCustom` available at the app root. Edda should still avoid
pretending one full security policy fits every app.

Signed cookies now live in `Edda.Crypto` as the first security helper. The
module has two layers:

- low-level primitives from `Std.Crypto`, re-exported for convenience:
  `hmac_sha256`, `base64url_encode`, `base64url_decode`, and `secure_equal`;
- Edda policy helpers: opaque `CookieSecret`, `sign_cookie_value`,
  `verify_cookie_value`, `signed_cookie`, `set_signed_cookie`,
  checked setter variants, and rotating `CookieSecrets` helpers.

Signed cookies provide integrity, not secrecy. The current format is:

```text
s:<base64url(value)>.<base64url(hmac_sha256(secret, "s:" <> base64url(value)))>
```

`default_session_cookie_options` and `secure_session_cookie_options` provide
small presets for session-style cookies. The session demo now uses signed
cookies with a development-only secret. Real apps should load a high-entropy
secret from configuration.

### Content negotiation

Core request negotiation helpers now cover the `Accept`, `Accept-Encoding`,
and `Accept-Language` headers:

```saga
record AcceptRange { media_type: String, quality: Int }
record EncodingRange { encoding: String, quality: Int }
record LanguageRange { tag: String, quality: Int }

accept_ranges              : Request -> List AcceptRange
accepts                    : String -> Request -> Bool
preferred_content_type     : List String -> Request -> Maybe String
accept_encoding_ranges     : Request -> List EncodingRange
accepts_encoding           : String -> Request -> Bool
preferred_content_encoding : List String -> Request -> Maybe String
accept_language_ranges     : Request -> List LanguageRange
accepts_language           : String -> Request -> Bool
preferred_language         : List String -> Request -> Maybe String
```

`quality` is represented as `0..1000` instead of a float. Missing `Accept`
means `*/*`; missing `Accept-Encoding` or `Accept-Language` means any value is
allowed. `q=0` excludes a type, encoding, or language, and specific ranges
override wildcards. Selection picks by q-value, then specificity, then
server-offered order. For encodings, `identity` is acceptable unless explicitly
refused.

Response helpers `vary` and `vary_many` append cache dimensions without
duplicating existing names, and preserve `Vary: *`.

### Test harness

Edda now has a first `Std.Test` harness under `tests/`. These are in-process
tests that construct `Request` records and call the public Edda API directly,
so they cover router semantics and request parsers without spinning up
`saga_http`.

Current coverage:

- `RouterTest`: method/path matching, path params, group fallthrough, and
  accumulated `matches`, plus `405`, `Allow`, automatic `OPTIONS`, and `HEAD`
  behavior.
- `RequestTest`: query/form decoding, URL-encoded parser limits, cookies,
  filename sanitizing, quoted and extended multipart parameters, file parts,
  and multipart size limits.
- `RequestShapeTest`: `from_http` adaptation, original URL fields,
  request-target preservation, HTTP version/peer preservation, and host/port
  decomposition.
- `ResponseTest`: response constructors, status/header mutators, redirects,
  HTML, and binary bodies.
- `CorsTest`: CORS actual requests, preflight handling, disallowed origins,
  exposed headers, and credentialed wildcard origin echoing.
- `SpecTest`: typed `SchemaFor` witnesses render into OpenAPI response schemas.
- `StaticTest`: static directory routing, file headers, index files, cache
  headers, `HEAD`, `If-None-Match`, streaming static files, and single byte
  ranges.
- `MiddlewareTest`: wrap helpers, panic recovery, and compression middleware.
- `E2ETest`: real HTTP coverage for forms, signed sessions, static files,
  streaming, compression, request-body streaming, multipart streaming,
  WebSocket upgrade/echo, and CORS preflights.

Use `saga test` for fast regressions and keep browser/demo checks for behavior
that genuinely needs a running server.

## Notes on the compiler interaction

Several rounds of Saga compiler work happened while building this
prototype. Each unblocked a piece of the design we wanted but couldn't
express. Worth recording because they shaped the shape of things.

1. **Indirect call to effectful function inside `with`** — calling
   `r req with { skip () = ... }` where `r` came from a list. The CPS
   evidence wasn't threaded at the call site. Fixed; this is what made
   `choose` work.
2. **Indirect call to effectful function as bare/tail expression** —
   `inner req` inside a wrap function, where `inner` is row-polymorphic
   and there's no `with` immediately around the call. Crashed with
   badarity (or silently no-op'd if it was the tail expression).
   Fixed; this is what made wrap functions work.
3. **Row widening for list literals** — a `List (T needs {..e})` couldn't
   hold elements with different concrete rows. Fixed; this is what made
   capability-based routing land at the route level instead of being
   forced up to the sub-app level. Followed by a runtime fix for
   partial-application closures whose row was solved narrowly but
   widened at the use site.
4. **Multi-arm handler dispatch on ADT constructors** — a handler with
   several arms keyed on variant patterns (`fail (NotFound m) = ...`,
   `fail (BadRequest m) = ...`) silently installed only the last arm;
   calls with other variants crashed with `case_clause`. Fixed; this is
   what made the typed-`Fail` error pattern in `Demo.ErrorMiddleware`
   readable instead of a single dispatch table.
5. **`catch_panic` over BEAM exceptions** — Saga's `panic` was caught
   cleanly, but native BEAM exceptions (`badarith` from `10 / 0`, etc.)
   weren't surfaced as `Err`, so the panic-recovery wrapper crashed instead
   of producing a 500. Fixed; the panic-recovery wrap is now safe to
   put at the top of any app.
6. **Internal modules of a library dep** — a library's exposed module
   (`SagaJson`) internally imported a non-exposed sibling
   (`SagaJson.Parser`), and consumers couldn't resolve the transitive
   import. Fixed at the build-map level; libraries can have private
   internal modules without exposing them.

What we did right by accident: the design tried hard to express the
"natural" shape (heterogeneous-effect routes in a single list, wraps
that compose, handlers that close over the request) and we kept hitting
real bugs rather than redesigning around them. Each fix made the
framework strictly more expressive; we didn't paint ourselves into a
corner.

What this means for the framework today: **the design works as
intended** with the natural signatures. No artificial annotations, no
warnings, no workarounds. Pure routes are pure. Effectful routes
declare what they use. They mix freely.
