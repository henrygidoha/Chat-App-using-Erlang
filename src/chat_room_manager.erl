%%%-------------------------------------------------------------------
%%% @doc ErlChat - Room Manager (gen_server)
%%%
%%% Đây là "trái tim" của hệ thống. Module này implement gen_server
%%% để quản lý toàn bộ state của ứng dụng một cách thread-safe.
%%%
%%% State structure:
%%%   #{RoomName => [{Pid, Username}]}
%%%   Ví dụ: #{"general" => [{<0.100.0>, "Alice"}, {<0.101.0>, "Bob"}]}
%%%
%%% Tại sao dùng gen_server?
%%%   - Tất cả thay đổi state đi qua 1 process duy nhất → không race condition
%%%   - Erlang message passing đảm bảo thứ tự xử lý
%%%   - OTP cung cấp fault-tolerance tự động
%%%-------------------------------------------------------------------
-module(chat_room_manager).
-behaviour(gen_server).

%% Public API
-export([start_link/0,
         join/3,
         leave/1,
         broadcast/4,
         list_rooms/0,
         list_users/1]).

%% gen_server callbacks (bắt buộc phải export)
-export([init/1,
         handle_call/3,
         handle_cast/2,
         handle_info/2,
         terminate/2,
         code_change/3]).

%%====================================================================
%% Public API - được gọi từ chat_client
%%====================================================================

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

%% Synchronous call - cần chờ phản hồi
join(Room, Pid, Username) ->
    gen_server:call(?MODULE, {join, Room, Pid, Username}).

list_rooms() ->
    gen_server:call(?MODULE, list_rooms).

list_users(Room) ->
    gen_server:call(?MODULE, {list_users, Room}).

%% Asynchronous cast - fire and forget
leave(Pid) ->
    gen_server:cast(?MODULE, {leave, Pid}).

broadcast(Room, FromPid, Username, Message) ->
    gen_server:cast(?MODULE, {broadcast, Room, FromPid, Username, Message}).

%%====================================================================
%% gen_server Callbacks
%%====================================================================

init([]) ->
    io:format("[RoomManager] Started.~n"),
    {ok, #{}}. %% State ban đầu: map rỗng

%%--------------------------------------------------------------------
%% handle_call - xử lý synchronous messages
%%--------------------------------------------------------------------

handle_call({join, Room, Pid, Username}, _From, State) ->
    Members = maps:get(Room, State, []),

    %% Thông báo cho các thành viên hiện tại
    Msg = format("*** ~s đã vào #~s~n", [Username, Room]),
    notify_all(Members, Msg),

    %% Monitor process của client → biết khi nào client disconnect
    erlang:monitor(process, Pid),

    NewState = State#{Room => [{Pid, Username} | Members]},
    io:format("[RoomManager] ~s joined #~s (~p members)~n",
              [Username, Room, length(Members) + 1]),
    {reply, ok, NewState};

handle_call(list_rooms, _From, State) ->
    Rooms = maps:keys(State),
    {reply, Rooms, State};

handle_call({list_users, Room}, _From, State) ->
    Members = maps:get(Room, State, []),
    Users   = [U || {_Pid, U} <- Members],
    {reply, Users, State};

handle_call(_Request, _From, State) ->
    {reply, {error, unknown_request}, State}.

%%--------------------------------------------------------------------
%% handle_cast - xử lý asynchronous messages
%%--------------------------------------------------------------------

handle_cast({leave, Pid}, State) ->
    {noreply, do_remove_client(Pid, State)};

handle_cast({broadcast, Room, FromPid, Username, Message}, State) ->
    Members = maps:get(Room, State, []),
    Msg = format("[#~s] ~s: ~s~n", [Room, Username, Message]),

    %% Gửi tới tất cả trừ người gửi (FromPid)
    [P ! {msg, Msg} || {P, _U} <- Members, P =/= FromPid],
    {noreply, State};

handle_cast(_Msg, State) ->
    {noreply, State}.

%%--------------------------------------------------------------------
%% handle_info - xử lý các message không phải call/cast
%%--------------------------------------------------------------------

%% Nhận được khi một client process bị DOWN (disconnect đột ngột)
handle_info({'DOWN', _Ref, process, Pid, Reason}, State) ->
    io:format("[RoomManager] Client ~p disconnected: ~p~n", [Pid, Reason]),
    {noreply, do_remove_client(Pid, State)};

handle_info(_Info, State) ->
    {noreply, State}.

terminate(Reason, _State) ->
    io:format("[RoomManager] Terminating: ~p~n", [Reason]),
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

%%====================================================================
%% Internal Functions
%%====================================================================

%% Xóa client khỏi tất cả phòng, thông báo cho những người còn lại
do_remove_client(Pid, State) ->
    maps:map(fun(Room, Members) ->
        case lists:keytake(Pid, 1, Members) of
            {value, {Pid, Username}, Remaining} ->
                Msg = format("*** ~s đã rời #~s~n", [Username, Room]),
                notify_all(Remaining, Msg),
                Remaining;
            false ->
                Members
        end
    end, State).

%% Gửi message tới tất cả members trong danh sách
notify_all(Members, Msg) ->
    [Pid ! {msg, Msg} || {Pid, _U} <- Members].

%% Helper format string → iolist → string
format(Fmt, Args) ->
    lists:flatten(io_lib:format(Fmt, Args)).
