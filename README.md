# ErlChat — Concurrent TCP Chat Server

> Real-time chat server xây dựng thuần bằng **Erlang/OTP**, không dùng external dependency.  
> Hỗ trợ multiple rooms, nhiều users đồng thời, và tự động xử lý khi client mất kết nối đột ngột.

---

## Cấu trúc project

```
erlchat/
├── src/
│   ├── chat_app.erl            # Application behaviour — entry point
│   ├── chat_sup.erl            # Supervisor — tự restart process khi crash
│   ├── chat_room_manager.erl   # gen_server — quản lý toàn bộ state (rooms, users)
│   ├── chat_server.erl         # gen_server — TCP listener, nhận connection mới
│   ├── chat_client.erl         # Process riêng cho mỗi client TCP
│   └── chat_app.app.src        # OTP application metadata
├── rebar.config
└── Makefile
```

---

## Kiến trúc

```
                ┌────────────────────────────────────────┐
                │          OTP Supervision Tree           │
                │                                         │
                │              chat_sup                   │
                │            (Supervisor)                  │
                │           /            \                │
                │  chat_room_manager   chat_server        │
                │    (gen_server)      (gen_server)       │
                │    Giữ state         Mở port TCP 4000   │
                └────────────────────────────────────────┘
                                    │
                       Mỗi client kết nối vào:
                       spawn(chat_client, start, [Socket])
                                    │
                  ┌─────────────────────────────────────┐
                  │  Process A    Process B    Process C  │
                  │  (Alice)      (Bob)        (Carol)    │
                  └─────────────────────────────────────┘
```

**Lưu ý:** `chat_client` process không nằm trong supervision tree — chúng là plain spawned process, vòng đời gắn với TCP connection. Chỉ `chat_room_manager` và `chat_server` được supervisor giám sát và tự động restart khi crash.

---

## Flow hoạt động

```
User kết nối (telnet)
        │
        ▼
  chat_server nhận qua gen_tcp:accept()
        │
        ▼
  spawn(chat_client, start, [Socket])  ← process mới, độc lập
        │
  User gõ: SET_NAME Alice
        │──── lưu vào state local của process ────▶ {name: "Alice"}
        │
  User gõ: JOIN general
        │──── gen_server:call(chat_room_manager, {join, "general", Pid, "Alice"})
        │
        ▼
  chat_room_manager cập nhật state:
  #{"general" => [{PidA, "Alice"}]}
        │
  User gõ: MSG Hello!
        │──── gen_server:cast(chat_room_manager, {broadcast, "general", "Alice", "Hello!"})
        │
        ▼
  chat_room_manager duyệt qua tất cả Pid trong room
  Gửi tới mỗi process: PidB ! {msg, "[#general] Alice: Hello!\n"}
        │
        ▼
  chat_client của Bob nhận message, forward xuống socket
  Bob thấy trong terminal: [#general] Alice: Hello!
```

---

## Protocol

Giao tiếp qua raw TCP, text-based, mỗi lệnh một dòng kết thúc bằng `\n`:

| Lệnh | Mô tả |
|------|-------|
| `SET_NAME <name>` | Đặt username — **bắt buộc trước khi làm gì khác** |
| `JOIN <room>` | Vào phòng chat |
| `MSG <text>` | Gửi tin nhắn vào phòng đang đứng |
| `LIST` | Xem danh sách tất cả phòng |
| `USERS` | Xem danh sách người trong phòng hiện tại |
| `LEAVE` | Rời phòng hiện tại, vẫn giữ kết nối TCP |
| `QUIT` | Ngắt kết nối hoàn toàn |

---

## Cách chạy

### Yêu cầu

- Erlang/OTP 24+ — cài bằng `apt install erlang` hoặc tải tại [erlang.org](https://erlang.org)
- rebar3 — tải tại [rebar3.org](https://rebar3.org)

### rebar.config

```erlang
{erl_opts, [debug_info]}.

%% Không cần external dependency — TCP và OTP có sẵn trong Erlang
{deps, []}.

{shell, [{apps, [chat_app]}]}.

{relx, [
    {release, {erlchat, "1.0.0"}, [chat_app]},
    {mode, dev}
]}.
```

### Makefile

```makefile
.PHONY: shell build release clean

shell:
	rebar3 shell

build:
	rebar3 compile

release:
	rebar3 release

clean:
	rebar3 clean
```

### Chạy local

```bash
git clone https://github.com/yourname/erlchat && cd erlchat
make shell
```

Output:
```
[App] Starting ErlChat...
[Supervisor] Starting supervision tree...
[RoomManager] Started.
[Server] Listening on port 4000. Connect: telnet localhost 4000
```

### Kết nối thử

```bash
# Terminal 2
telnet localhost 4000

# Terminal 3
telnet localhost 4000
```

```
# Terminal 2 — Alice
SET_NAME Alice
> OK, name set to Alice

JOIN general
> Joined room #general

MSG Hello everyone!
> [#general] Alice: Hello everyone!

# Terminal 3 — Bob
SET_NAME Bob
JOIN general
> Joined room #general
> [System] Alice is in this room

MSG Hi Alice!
> [#general] Bob: Hi Alice!

# Alice thấy ngay trong terminal:
> [#general] Bob: Hi Alice!
```

### Deploy production

```bash
# Build release — binary tự chứa Erlang runtime, không cần cài OTP trên server
rebar3 release

# Chạy dạng daemon
./_build/default/rel/erlchat/bin/erlchat daemon

# Xem log
tail -f ./_build/default/rel/erlchat/log/erlang.log.1

# Dừng
./_build/default/rel/erlchat/bin/erlchat stop
```

---

## Các concept OTP được áp dụng

### Application & Supervisor

```erlang
%% chat_sup.erl
init([]) ->
    SupFlags = #{
        strategy  => one_for_one,  %% crash độc lập, restart độc lập
        intensity => 5,
        period    => 10
    },
    Children = [
        #{id => chat_room_manager, start => {chat_room_manager, start_link, []}},
        #{id => chat_server,       start => {chat_server, start_link, []}}
    ],
    {ok, {SupFlags, Children}}.
```

### gen_server giữ state thread-safe

```erlang
%% Không cần mutex — gen_server xử lý tuần tự từng message
handle_cast({broadcast, Room, Sender, Text}, State) ->
    #{rooms := Rooms} = State,
    Pids = maps:get(Room, Rooms, []),
    Msg  = io_lib:format("[#~s] ~s: ~s~n", [Room, Sender, Text]),
    [Pid ! {msg, Msg} || {Pid, _} <- Pids],
    {noreply, State}.
```

### Message passing — Actor Model

```erlang
%% Không dùng shared memory, không dùng lock
%% Mỗi process giao tiếp qua mailbox

PidB ! {msg, "[#general] Alice: Hello!\n"}   %% gửi, non-blocking

%% Bên nhận (chat_client của Bob):
receive
    {msg, Text} -> gen_tcp:send(Socket, Text)
end
```

### Process monitoring — tự động cleanup

```erlang
%% chat_room_manager theo dõi mỗi client process
erlang:monitor(process, ClientPid),

%% Khi client disconnect hoặc crash → nhận tín hiệu tự động
handle_info({'DOWN', _Ref, process, Pid, _Reason}, State) ->
    NewState = remove_from_all_rooms(Pid, State),
    {noreply, NewState}.
```

### TCP Networking

```erlang
%% Mở port
{ok, LSock} = gen_tcp:listen(4000, [
    {packet, line},    %% tự tách theo ký tự \n
    {active, false},   %% chủ động gọi recv, không bị flooding
    {reuseaddr, true}  %% tái dùng port ngay sau khi restart
]),

%% Accept và xử lý song song
loop(LSock) ->
    {ok, Sock} = gen_tcp:accept(LSock),
    spawn(chat_client, start, [Sock]),
    loop(LSock).       %% tiếp tục chờ connection tiếp theo
```

---
