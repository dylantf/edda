-module('Edda.Upload.bridge').
-export([unique_path/4, write_bytes/2, append_bytes/2, delete_file/1, file_size/1]).

-include_lib("kernel/include/file.hrl").

unique_path(Directory, Prefix, Index, Filename) ->
    Id = erlang:unique_integer([positive, monotonic]),
    Sep = case Directory of
        <<>> -> <<>>;
        _ -> case binary:last(Directory) of
            $/ -> <<>>;
            _ -> <<"/">>
        end
    end,
    iolist_to_binary([
        Directory,
        Sep,
        Prefix,
        <<"-">>,
        integer_to_binary(Id),
        <<"-">>,
        integer_to_binary(Index),
        <<"-">>,
        Filename
    ]).

write_bytes(Path, Bytes) ->
    case file:write_file(Path, Bytes) of
        ok -> {ok, unit};
        {error, Reason} -> {error, map_error(Reason)}
    end.

append_bytes(Path, Bytes) ->
    case file:write_file(Path, Bytes, [append, binary]) of
        ok -> {ok, unit};
        {error, Reason} -> {error, map_error(Reason)}
    end.

delete_file(Path) ->
    case file:delete(Path) of
        ok -> {ok, unit};
        {error, Reason} -> {error, map_error(Reason)}
    end.

file_size(Path) ->
    case file:read_file_info(Path) of
        {ok, Info} -> {ok, Info#file_info.size};
        {error, Reason} -> {error, map_error(Reason)}
    end.

map_error(Reason) when is_atom(Reason) ->
    atom_to_binary(Reason);
map_error(Reason) ->
    iolist_to_binary(io_lib:format("~p", [Reason])).
