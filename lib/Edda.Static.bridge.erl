-module('Edda.Static.bridge').
-export([read_chunk/3, etag/1]).

read_chunk(Path, Offset, Length) ->
    case file:open(Path, [read, binary, raw]) of
        {ok, Io} ->
            Result = case file:pread(Io, Offset, Length) of
                {ok, Bytes} -> {ok, Bytes};
                eof -> {ok, <<>>};
                {error, Reason} -> {error, map_error(Reason)}
            end,
            file:close(Io),
            Result;
        {error, Reason} ->
            {error, map_error(Reason)}
    end.

etag(Path) ->
    case file:open(Path, [read, binary, raw]) of
        {ok, Io} ->
            Result = etag_loop(Io, 0, 5381),
            file:close(Io),
            Result;
        {error, Reason} ->
            {error, map_error(Reason)}
    end.

etag_loop(Io, Size, Acc) ->
    case file:read(Io, 65536) of
        {ok, Bytes} ->
            etag_loop(Io, Size + byte_size(Bytes), checksum(Bytes, Acc));
        eof ->
            {ok, iolist_to_binary([
                <<"W/\"">>,
                integer_to_binary(Size),
                <<"-">>,
                integer_to_binary(Acc),
                <<"\"">>
            ])};
        {error, Reason} ->
            {error, map_error(Reason)}
    end.

checksum(Bytes, Acc) ->
    checksum(Bytes, 0, byte_size(Bytes), Acc).

checksum(_Bytes, Index, Size, Acc) when Index >= Size ->
    Acc;
checksum(Bytes, Index, Size, Acc) ->
    Byte = binary:at(Bytes, Index),
    checksum(Bytes, Index + 1, Size, ((Acc * 33) + Byte) rem 2147483647).

map_error(Reason) when is_atom(Reason) ->
    atom_to_binary(Reason);
map_error(Reason) ->
    iolist_to_binary(io_lib:format("~p", [Reason])).
