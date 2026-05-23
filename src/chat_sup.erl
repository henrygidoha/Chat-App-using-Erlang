%%%-------------------------------------------------------------------
%%% @doc ErlChat - Root Supervisor
%%%
%%% Supervisor quản lý 2 workers:
%%%   1. chat_room_manager  - quản lý danh sách phòng và người dùng
%%%   2. chat_server        - TCP listener, chấp nhận kết nối mới
%%%
%%% Strategy: one_for_one - nếu 1 worker chết, chỉ restart worker đó.
%%%-------------------------------------------------------------------
-module(chat_sup).
-behaviour(supervisor).

-export([start_link/0, init/1]).

start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    io:format("[Supervisor] Starting supervision tree...~n"),

    %% Cấu hình supervisor:
    %% intensity: tối đa 5 lần restart
    %% period: trong vòng 10 giây
    SupFlags = #{
        strategy  => one_for_one,
        intensity => 5,
        period    => 10
    },

    %% Danh sách child specs
    Children = [
        #{
            id       => chat_room_manager,
            start    => {chat_room_manager, start_link, []},
            restart  => permanent,   %% luôn restart nếu crash
            shutdown => 5000,
            type     => worker
        },
        #{
            id       => chat_server,
            start    => {chat_server, start_link, []},
            restart  => permanent,
            shutdown => 5000,
            type     => worker
        }
    ],

    {ok, {SupFlags, Children}}.
