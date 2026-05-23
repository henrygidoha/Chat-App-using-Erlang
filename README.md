# 🐰 ErlChat — Chat Server bằng Erlang/OTP

> Một chat server concurrent đơn giản, được xây dựng thuần bằng Erlang/OTP.  
> Dự án demo các khái niệm backend cơ bản: concurrency, fault-tolerance, TCP networking, state management.

---

## 📁 Cấu trúc project

```
erlchat/
├── src/
│   ├── chat_app.erl           # OTP Application behaviour
│   ├── chat_sup.erl           # Supervisor - quản lý worker processes
│   ├── chat_room_manager.erl  # gen_server - state & business logic
│   ├── chat_server.erl        # TCP listener - nhận kết nối mới
│   ├── chat_client.erl        # Client handler - xử lý từng user
│   └── chat_app.app.src       # OTP app metadata
├── rebar.config               # Build tool config
└── Makefile
```

---

## ⚙️ Cách hoạt động

### Kiến trúc tổng quan

```
                    ┌─────────────────────────────────────┐
                    │          OTP Supervision Tree        │
                    │                                      │
                    │           chat_sup                   │
                    │          (Supervisor)                 │
                    │         /           \                │
                    │  chat_room_manager  chat_server      │
                    │   (gen_server)      (gen_server)     │
                    └─────────────────────────────────────┘
                                              │
                                    accept_loop (spawned)
                                              │
                         ┌────────────────────────────────┐
                         │  Client A    Client B  Client C │
                         │  (process)  (process) (process) │
                         └────────────────────────────────┘
```

### Flow khi một user kết nối

```
User (telnet) ──TCP connect──▶ chat_server
                                    │ gen_tcp:accept()
                                    ▼
                              chat_client:start(Sock)
                                    │ spawn process
                                    ▼
                         [Client Process chạy loop]
                                    │
                User gõ: SET_NAME Alice
                                    │ dispatch/2 pattern match
                User gõ: JOIN general
                                    │ chat_room_manager:join/3
                                    ▼
                         [RoomManager cập nhật State]
                         State: #{"general" => [{PidA, "Alice"}]}
                                    │
                User gõ: MSG Hello!
                                    │ chat_room_manager:broadcast/4
                                    ▼
                    [RoomManager gửi {msg, ...} tới mọi client khác]
                    Client B nhận {msg, "[#general] Alice: Hello!\n"}
```

### Tại sao Erlang phù hợp cho chat app?

| Vấn đề | Giải pháp của Erlang |
|--------|---------------------|
| 1000 users cùng lúc | Mỗi user = 1 lightweight process (~2KB RAM) |
| User disconnect đột ngột | `erlang:monitor/2` + `'DOWN'` message tự động |
| Race condition khi update state | gen_server xử lý tuần tự, 1 message tại 1 thời điểm |
| Server crash không ảnh hưởng user | Supervisor tự restart worker bị lỗi |
| Hot reload code | OTP hỗ trợ `code:load_file/1` không cần restart |

---

## 🔌 Protocol

Protocol text-based đơn giản (mỗi lệnh một dòng, kết thúc bằng `\n`):

| Lệnh | Mô tả | Ví dụ |
|------|-------|-------|
| `SET_NAME <name>` | Đặt username | `SET_NAME Alice` |
| `JOIN <room>` | Vào phòng chat | `JOIN general` |
| `MSG <text>` | Gửi tin nhắn | `MSG Hello everyone!` |
| `LIST` | Liệt kê phòng đang có | `LIST` |
| `USERS` | Liệt kê người trong phòng | `USERS` |
| `LEAVE` | Rời phòng hiện tại | `LEAVE` |
| `QUIT` | Ngắt kết nối | `QUIT` |

---

## 🚀 Cách chạy

### Yêu cầu
- Erlang/OTP 24+ (`apt install erlang` hoặc [erlang.org](https://erlang.org))
- rebar3 ([rebar3.org](https://rebar3.org))

### Chạy development

```bash
# Build và vào interactive shell
make shell

# Hoặc thủ công
rebar3 shell
```

Bạn sẽ thấy:
```
[App] Starting ErlChat...
[Supervisor] Starting supervision tree...
[RoomManager] Started.
[Server] Listening on port 4000. Connect: telnet localhost 4000
```

### Kết nối thử (mở terminal mới)

```bash
# Terminal 1 - User Alice
telnet localhost 4000

# Terminal 2 - User Bob
telnet localhost 4000
```

### Demo session

```
# Alice:
SET_NAME Alice
JOIN general
MSG Hello Bob!

# Bob:
SET_NAME Bob
JOIN general
# Bob thấy: "[#general] Alice: Hello Bob!"
MSG Hi Alice! This is Erlang! 🎉
```

### Build production release

```bash
# Tạo release (binary có thể chạy độc lập)
rebar3 release

# Chạy
./_build/default/rel/erlchat/bin/erlchat start

# Dừng
./_build/default/rel/erlchat/bin/erlchat stop
```

---

## 🧠 Concepts Được Demo Trong Project

### 1. OTP Behaviours
- **`application`** — vòng đời app (start/stop)
- **`supervisor`** — giám sát và restart processes tự động
- **`gen_server`** — server process với state management an toàn

### 2. Concurrency Model
```erlang
%% Erlang không dùng thread hay mutex
%% Mỗi process có mailbox riêng, giao tiếp qua message passing

PidA ! {msg, "Hello"}   %% gửi message tới PidA (non-blocking)

receive                   %% PidA nhận và xử lý
    {msg, Text} -> ...
end
```

### 3. Pattern Matching
```erlang
%% Thay vì if/else, dùng pattern matching
dispatch("JOIN " ++ Room, State) -> ...;   %% khớp "JOIN general"
dispatch("MSG " ++ Text, State)  -> ...;   %% khớp "MSG hello"
dispatch(Unknown, State)         -> ...;   %% fallthrough
```

### 4. Process Monitoring
```erlang
%% Theo dõi lifecycle của client process
erlang:monitor(process, ClientPid),

%% Khi client crash hoặc disconnect:
handle_info({'DOWN', _Ref, process, Pid, _Reason}, State) ->
    %% tự động cleanup, xóa khỏi room
```

### 5. Fault Tolerance
```erlang
%% Nếu chat_room_manager crash → supervisor restart nó ngay lập tức
%% Các client không bị ảnh hưởng, server không down
SupFlags = #{strategy => one_for_one, intensity => 5, period => 10}
```

### 6. TCP Networking
```erlang
%% Server lắng nghe
{ok, LSock} = gen_tcp:listen(4000, [{packet, line}, {active, false}]),

%% Accept client
{ok, Sock} = gen_tcp:accept(LSock),

%% Non-blocking receive dùng active mode
inet:setopts(Sock, [{active, once}]),
receive
    {tcp, Sock, Data} -> handle(Data)
end
```

---

## 📝 Ghi vào CV (Backend Intern)

### Mô tả project ngắn gọn:

> **ErlChat** — Concurrent TCP Chat Server | Erlang/OTP  
> Xây dựng chat server real-time hỗ trợ multiple rooms và users, sử dụng Erlang/OTP.

### Bullet points cho CV:

- Thiết kế **kiến trúc phân tán** với OTP supervision tree (Application → Supervisor → Workers)
- Implement **concurrent client handling**: mỗi TCP connection chạy trong Erlang lightweight process (~2KB RAM), có thể scale tới hàng nghìn connections
- Sử dụng **gen_server behaviour** để quản lý shared state (rooms, users) thread-safe, không cần mutex hay lock
- Xây dựng **TCP server** với acceptor loop pattern, hỗ trợ graceful disconnect và auto-cleanup qua process monitoring
- Áp dụng **fault-tolerance**: supervisor tự động restart crashed workers, đảm bảo service availability
- Thiết kế **text-based protocol** đơn giản cho client-server communication qua raw TCP

### Tags kỹ năng:
`Erlang` `OTP` `TCP/IP` `Concurrency` `Actor Model` `Distributed Systems` `Fault Tolerance` `gen_server` `Supervisor`

---

## 🔮 Hướng mở rộng (nếu muốn nâng cấp)

| Feature | Cách implement |
|---------|---------------|
| WebSocket | Thêm `cowboy` library thay TCP raw |
| Persistent messages | Tích hợp `mnesia` (built-in DB của Erlang) |
| Authentication | Thêm bước verify token trong `chat_client` |
| Rate limiting | Dùng ETS table đếm message/giây per user |
| Distributed nodes | `net_adm:ping(Node)` để cluster nhiều server |
| REST API | Thêm `cowboy` HTTP handler |

---

*Built with ❤️ and Erlang/OTP — "Let it crash" philosophy*
