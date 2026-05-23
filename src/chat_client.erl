%%%-------------------------------------------------------------------
%%% @doc ErlChat - Client Handler
%%%
%%% Mỗi client TCP kết nối sẽ có một process riêng chạy module này.
%%% Process dùng pattern "receive loop" để xử lý events:
%%%   - {tcp, Sock, Data}    : nhận data từ client
%%%   - {tcp_closed, Sock}   : client đóng kết nối
%%%   - {tcp_error, Sock, _} : lỗi mạng
%%%   - {msg, Text}          : tin nhắn từ room (do chat_room_manager gửi)
%%%
%%% Protocol (text-based, mỗi lệnh một dòng):
%%%   SET_NAME <tên>   - đặt username
%%%   JOIN <phòng>     - vào phòng chat
%%%   MSG <nội dung>   - gửi tin nhắn vào phòng hiện tại
%%%   LIST             - liệt kê các phòng
%%%   USERS            - liệt kê người trong phòng hiện tại
%%%   LEAVE            - rời phòng
%%%   QUIT             - ngắt kết nối
%%%-------------------------------------------------------------------
-module(chat_client).
-export([start/1]).

%% Record để lưu state của từng client
-record(state, {
    socket,
    username = undefined,   %% chưa đặt tên
    room     = undefined    %% chưa vào phòng nào
}).

%%====================================================================
%% Entry Point
%%====================================================================

%% Được gọi bởi chat_server sau khi accept() thành công
start(Socket) ->
    Pid = spawn(fun() -> init(Socket) end),
    %% Chuyển quyền sở hữu socket sang process mới
    %% Quan trọng: chỉ controlling process mới nhận được tcp messages
    gen_tcp:controlling_process(Socket, Pid),
    Pid.

init(Socket) ->
    send(Socket, "╔══════════════════════════════════╗\r\n"),
    send(Socket, "║     Welcome to ErlChat! 🐰        ║\r\n"),
    send(Socket, "╚══════════════════════════════════╝\r\n"),
    send(Socket, "Commands:\r\n"),
    send(Socket, "  SET_NAME <name>  - Set your username\r\n"),
    send(Socket, "  JOIN <room>      - Join a chat room\r\n"),
    send(Socket, "  MSG <text>       - Send message\r\n"),
    send(Socket, "  LIST             - List all rooms\r\n"),
    send(Socket, "  USERS            - List users in current room\r\n"),
    send(Socket, "  LEAVE            - Leave current room\r\n"),
    send(Socket, "  QUIT             - Disconnect\r\n"),
    send(Socket, "─────────────────────────────────────\r\n"),
    loop(#state{socket = Socket}).

%%====================================================================
%% Main Receive Loop
%%====================================================================

loop(#state{socket = Sock} = State) ->
    %% {active, once}: nhận đúng 1 message TCP rồi chuyển về passive
    %% → tránh bị flood bởi client gửi quá nhanh
    inet:setopts(Sock, [{active, once}]),

    receive
        %% Client gửi data (1 dòng text)
        {tcp, Sock, Data} ->
            Line = string:trim(binary_to_list(Data)),
            NewState = dispatch(Line, State),
            loop(NewState);

        %% Client đóng kết nối bình thường
        {tcp_closed, Sock} ->
            io:format("[Client] ~s disconnected.~n", [get_name(State)]),
            cleanup(State);

        %% Lỗi mạng
        {tcp_error, Sock, Reason} ->
            io:format("[Client] Error for ~s: ~p~n", [get_name(State), Reason]),
            cleanup(State);

        %% Tin nhắn từ room manager gửi tới process này
        {msg, Msg} ->
            send(Sock, Msg),
            loop(State)
    end.

%%====================================================================
%% Command Dispatcher - Pattern Matching
%%====================================================================

%% ── Chưa có username ──────────────────────────────────────────────

dispatch("SET_NAME " ++ Rest, #state{username = undefined} = State) ->
    Name = string:trim(Rest),
    case validate_name(Name) of
        ok ->
            send(State#state.socket,
                 format("✓ Username set to: ~s~n", [Name])),
            State#state{username = Name};
        {error, Msg} ->
            send(State#state.socket, format("✗ ~s~n", [Msg])),
            State
    end;

dispatch(_, #state{username = undefined} = State) ->
    send(State#state.socket,
         "Please set your name first: SET_NAME <name>\r\n"),
    State;

%% ── Đã có username ────────────────────────────────────────────────

dispatch("SET_NAME " ++ _, State) ->
    send(State#state.socket, "✗ You already have a username.\r\n"),
    State;

dispatch("JOIN " ++ Rest, State) ->
    Room = string:trim(Rest),
    if
        Room =:= "" ->
            send(State#state.socket, "✗ Usage: JOIN <room>\r\n"),
            State;
        true ->
            %% Rời phòng cũ nếu đang ở trong phòng
            case State#state.room of
                undefined -> ok;
                _OldRoom  -> chat_room_manager:leave(self())
            end,
            chat_room_manager:join(Room, self(), State#state.username),
            send(State#state.socket,
                 format("✓ Joined #~s. Say hello!~n", [Room])),
            State#state{room = Room}
    end;

dispatch("MSG " ++ _, #state{room = undefined} = State) ->
    send(State#state.socket, "✗ You are not in a room. Use JOIN <room>\r\n"),
    State;

dispatch("MSG " ++ Rest, State) ->
    Msg = string:trim(Rest),
    if
        Msg =:= "" ->
            send(State#state.socket, "✗ Message cannot be empty.\r\n");
        true ->
            chat_room_manager:broadcast(
                State#state.room,
                self(),
                State#state.username,
                Msg
            )
    end,
    State;

dispatch("LIST", State) ->
    Rooms = chat_room_manager:list_rooms(),
    case Rooms of
        [] ->
            send(State#state.socket, "No rooms yet. Create one with JOIN!\r\n");
        _ ->
            RoomList = string:join(["#" ++ R || R <- Rooms], ", "),
            send(State#state.socket, format("Rooms: ~s~n", [RoomList]))
    end,
    State;

dispatch("USERS", #state{room = undefined} = State) ->
    send(State#state.socket, "✗ You are not in any room.\r\n"),
    State;

dispatch("USERS", State) ->
    Users = chat_room_manager:list_users(State#state.room),
    UserList = string:join(Users, ", "),
    send(State#state.socket,
         format("Users in #~s: ~s~n", [State#state.room, UserList])),
    State;

dispatch("LEAVE", #state{room = undefined} = State) ->
    send(State#state.socket, "✗ You are not in any room.\r\n"),
    State;

dispatch("LEAVE", State) ->
    chat_room_manager:leave(self()),
    send(State#state.socket,
         format("✓ You left #~s.~n", [State#state.room])),
    State#state{room = undefined};

dispatch("QUIT", State) ->
    send(State#state.socket, "Goodbye! 👋\r\n"),
    cleanup(State),
    exit(normal);

dispatch("", State) ->
    State; %% ignore empty lines

dispatch(Unknown, State) ->
    send(State#state.socket,
         format("✗ Unknown command: '~s'. Type HELP for commands.~n", [Unknown])),
    State.

%%====================================================================
%% Internal Helpers
%%====================================================================

cleanup(#state{room = Room} = State) when Room =/= undefined ->
    chat_room_manager:leave(self()),
    gen_tcp:close(State#state.socket);
cleanup(State) ->
    gen_tcp:close(State#state.socket).

send(Socket, Msg) ->
    gen_tcp:send(Socket, unicode:characters_to_binary(Msg, utf8)).

format(Fmt, Args) ->
    lists:flatten(io_lib:format(Fmt, Args)).

get_name(#state{username = undefined}) -> "anonymous";
get_name(#state{username = Name})      -> Name.

validate_name("") ->
    {error, "Name cannot be empty"};
validate_name(Name) when length(Name) > 20 ->
    {error, "Name too long (max 20 chars)"};
validate_name(_) ->
    ok.
