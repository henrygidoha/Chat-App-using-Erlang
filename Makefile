.PHONY: all compile run shell clean test

## Build project
compile:
	rebar3 compile

## Chạy trong interactive shell (có thể gõ Erlang commands)
shell: compile
	rebar3 shell

## Chạy detached (background)
run: compile
	erl -pa _build/default/lib/chat_app/ebin \
	    -eval "application:start(chat_app)" \
	    -noshell -detached

## Xem logs khi chạy detached
logs:
	tail -f erlchat.log

## Clean build artifacts
clean:
	rebar3 clean
	rm -rf _build

## Build production release
release:
	rebar3 release

## Connect tới running node
connect:
	erl -name debug@127.0.0.1 -remsh erlchat@127.0.0.1

## Test kết nối
test-connect:
	telnet localhost 4000
