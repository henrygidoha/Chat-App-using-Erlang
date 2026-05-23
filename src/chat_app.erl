%%%-------------------------------------------------------------------
%%% @doc ErlChat - OTP Application Entry Point
%%% Điểm khởi đầu của ứng dụng OTP. Erlang/OTP yêu cầu một module
%%% implement behaviour 'application' để quản lý vòng đời ứng dụng.
%%%-------------------------------------------------------------------
-module(chat_app).
-behaviour(application).

-export([start/2, stop/1]).

%%--------------------------------------------------------------------
%% @doc Gọi khi ứng dụng khởi động. Khởi chạy supervisor gốc.
%%--------------------------------------------------------------------
start(_StartType, _StartArgs) ->
    io:format("[App] Starting ErlChat...~n"),
    chat_sup:start_link().

%%--------------------------------------------------------------------
%% @doc Gọi khi ứng dụng dừng lại. Cleanup nếu cần.
%%--------------------------------------------------------------------
stop(_State) ->
    io:format("[App] ErlChat stopped.~n"),
    ok.
