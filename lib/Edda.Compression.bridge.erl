-module('Edda.Compression.bridge').
-export([gzip/1, gzip_open/0, gzip_open/1, gzip_chunk/2, gzip_finish/1]).

gzip(Bytes) ->
    zlib:gzip(Bytes).

gzip_open() ->
    open_stream().

gzip_open(unit) ->
    open_stream().

open_stream() ->
    Z = zlib:open(),
    ok = zlib:deflateInit(Z, default, deflated, 31, 8, default),
    Z.

gzip_chunk(Z, Bytes) ->
    iolist_to_binary(zlib:deflate(Z, Bytes, sync)).

gzip_finish(Z) ->
    try
        iolist_to_binary(zlib:deflate(Z, <<>>, finish))
    after
        zlib:deflateEnd(Z),
        zlib:close(Z)
    end.
