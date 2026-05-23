%%%-------------------------------------------------------------------
%%% @doc ErlChat - TCP Server
%%%
%%% Module này lắng nghe trên một TCP port và spawn một process mới
%%% cho mỗi client kết nối. Đây là pattern "acceptor loop" kinh điển.
%%%
%%% Flow:
%%%   gen_tcp:listen(Port) → tạo listening socket
%%%   spawn acceptor loop  → vòng lặp chờ kết nối mới
%%%   gen_tcp:accept()     → chấp nhận client
%%%   chat_client:start()  → spawn process xử lý client đó
%%%   → lặp lại
%%%-------------------------------------------------------------------
-module(chat_server).
-behaviour(gen_server).

-define(PORT, 4000).

-export([start_link/0]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2,
         terminate/2, code_change/3]).

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

init([]) ->
    %% Tạo listening socket với các options:
    %%   binary       - nhận data dạng binary
    %%   {packet,line}- tự động split theo từng dòng (\n)
    %%   {active,false} - chúng ta tự gọi recv, không nhận message tự động
    %%   {reuseaddr,true} - có thể bind lại port ngay sau khi restart
    {ok, LSock} = gen_tcp:listen(?PORT, [
        binary,
        {packet, line},
        {active, false},
        {reuseaddr, true},
        {backlog, 128}   %% tối đa 128 connection đang chờ accept
    ]),

    io:format("[Server] Listening on port ~p. Connect: telnet localhost ~p~n",
              [?PORT, ?PORT]),

    %% Spawn acceptor loop riêng vì gen_tcp:accept/1 là blocking call
    %% Nếu để trong handle_info thì sẽ block toàn bộ gen_server
    _AcceptorPid = spawn_link(fun() -> accept_loop(LSock) end),

    {ok, #{lsock => LSock, clients => 0}}.

%%--------------------------------------------------------------------
%% Acceptor Loop - chạy trong process riêng, không block gen_server
%%--------------------------------------------------------------------

accept_loop(LSock) ->
    case gen_tcp:accept(LSock) of
        {ok, Sock} ->
            %% Spawn process mới cho client này
            _ClientPid = chat_client:start(Sock),
            accept_loop(LSock);     %% tiếp tục chờ client tiếp theo

        {error, closed} ->
            io:format("[Server] Listening socket closed.~n");

        {error, Reason} ->
            io:format("[Server] Accept error: ~p~n", [Reason]),
            accept_loop(LSock)      %% retry
    end.

%%--------------------------------------------------------------------
%% gen_server Callbacks
%%--------------------------------------------------------------------

handle_call(_Req, _From, State) ->
    {reply, ok, State}.

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, #{lsock := LSock}) ->
    gen_tcp:close(LSock),
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.
